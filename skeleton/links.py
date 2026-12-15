"""Optical starts, braking steps, reversals and short side steps.

All samples refer to the original files under assets/accad, indexed from
zero. Locomotion links never own displacement. The two dedicated lateral
steps own their recorded path and can be blocked by the environment.
"""
from functools import lru_cache
import numpy as np
from body import ROOT
from pose import V,X,Y,Z,SIDES,rot,step,solve
from capture import capture
from athletic import Track,sole
from locomotion import upright,gait
from contacts import floor_fit,smooth_twist,yaw_pose

#                        recording                  first last ticks   outgoing gait phase
LINKS={
    'walk_start':('Male2_B1_StandToWalk',              109,170,15,.535),
    'run_start': ('Male2_C1_StandToRun',                57, 78,15,.610),
    'walk_stop': ('Male2_B2_WalkToStand',              281,346,16,0.),
    'run_stop':  ('Male2_C2_RunToStand',                28, 53,19,0.),
    'walk_turn': ('Female1_B15_WalkTurnAround180',     151,195,25,.075),
    'run_turn':  ('Female1_C17_RunTurnAround',          44, 98,31,.550),
    'walk_left_turn': ('Male2_B9_WalkTurnLeft90',       66,103,30,.270),
    'walk_right_turn':('Male2_B12_WalkTurnRight90',     58, 95,30,.810),
    'run_left_turn':  ('Male2_C11_RunTurnLeft90',       10, 44,25,.250),
    'run_right_turn': ('Male2_C14_RunTurnRight90',      11, 47,25,.770),
    'walk_to_run':    ('Male2_C5_WalkToRun',            40, 53,18,.300),
    'run_to_walk':    ('Male2_C4_RunToWalk',             6, 25,21,.220),
    'step_left': ('Male2_C24_QuickSidestepLeft',         1, 34,38,0.),
    'step_right':('Male2_C25_QuickSidestepRight',        4, 38,38,0.),
}
EXTRAS={
    'walk_crouch':('Male2_B24_WalkToCrouch',65,91,25),
    'crouch_walk_rise':('Male2_B25_CrouchToWalk',36,63,25),
    'run_crouch':('Male2_C26_RunToCrouch',10,32,29),
    'crouch_run_rise':('Male2_C27_CrouchToRun',29,51,29),
    'backstep':('Male2_B5_WalkBackwards',76,89,26),
}
for name in ('walk_stop','run_stop'):
    LINKS[name+'_mirror']=LINKS[name]

# Match both feet, knees, elbows and wrists in hip space. The two candidate
# entries differ by half a step. Selection at runtime follows the live gait.
GEARS={'walk_to_run':('walk','run',.02),'run_to_walk':('run','walk',.31)}
for name in tuple(GEARS):
    incoming,outgoing,phase=GEARS[name]
    GEARS[name+'_mirror']=(incoming,outgoing,(phase+.5)%1.)
    *row,phase=LINKS[name]
    LINKS[name+'_mirror']=(*row,(phase+.5)%1.)

LEVELS={'walk_crouch':('walk','crouch_walk',.90,.73),
        'crouch_walk_rise':('crouch_walk','walk',.68,.07),
        'run_crouch':('run','crouch_walk',.78,.45),
        'crouch_run_rise':('crouch_walk','run',.70,.71)}
for name in tuple(LEVELS):
    before,after,start,end=LEVELS[name]
    EXTRAS[name+'_mirror']=EXTRAS[name]
    LEVELS[name+'_mirror']=(before,after,(start+.5)%1.,(end+.5)%1.)


def angle(name):
    if name.endswith('_left_turn'):
        return 90.
    if name.endswith('_right_turn'):
        return -90.
    return 180. if name.endswith('_turn') else 0.


@lru_cache(maxsize=24)
def source(file):
    return capture(ROOT/'assets/accad'/(file+'.bvh'),True)


@lru_cache(maxsize=24)
def tracker(take):
    file,a,b,*_=take
    axis=(1.,0.,0.)
    if file=='Female1_C17_RunTurnAround':
        axis=None
        b=62
    elif file.startswith(('Male2_C1_','Male2_C2_')):
        axis=None
        if file.startswith('Male2_C2_'):
            a,b=0,29
    elif file.startswith(('Male2_C4_','Male2_C5_')):
        axis=None
        a,b=0,len(source(file)['Hips'])-1
    return Track(source(file),a,b,axis=axis)


def corner_curve(name):
    """Relative speed and turn fraction measured along the BVH ground path."""
    take=LINKS[name]
    _,a,b,ticks,_=take
    track=tracker(take)
    f=np.linspace(a,b,ticks+1)
    samples=track.points['Hips'][:,(0,2)]
    speed=samples[np.rint(f+4.).astype(int)]-samples[np.rint(f-4.).astype(int)]
    pace=np.linalg.norm(speed,axis=1)
    velocity=pace/np.linspace(pace[0],pace[-1],ticks+1)
    heading=np.unwrap(np.arctan2(speed[:,0],speed[:,1]))
    turn=np.clip((heading-heading[0])/(heading[-1]-heading[0]),0.,1.)
    return np.round(np.column_stack([turn,np.clip(velocity,.28,1.06)]),5).tolist()


def loaded_mix(a,b,t):
    """Retain the ankle path while crouched knees change bend and direction.

    Rotations alone can lengthen a leg in the middle of a cross-fade. Moving
    the pelvis up to compensate makes both feet hover before a press-up.
    """
    p=a.mix(b,t)
    if t<=0. or t>=1.:
        return p
    for side,n in SIDES:
        u,l,w='thigh_'+n,'calf_'+n,'foot_'+n
        start,knee,ankle=p.pos(u),p.pos(l),p.pos(w)
        target=a.pos(w).lerp(b.pos(w),t)
        pole=a.pos(l).lerp(b.pos(l),t)-start
        hinge=pole.cross(target-start)
        if hinge.x<0.:
            hinge=-hinge
        axis=X.lerp(hinge.normalized(),step(.02,.14,hinge.length)).normalized()
        mid,end,_=solve(start,target,p.r.seg[u],p.r.seg[l],(target-start).cross(axis))
        p.q[u]=(knee-start).rotation_difference(mid-start) @ p.delta(u)
        p.q[l]=(ankle-knee).rotation_difference(end-mid) @ p.delta(l)
    return p


def sequence(r,name,surface):
    from performance import dragon,sample
    take=LINKS[name]
    file,a,b,ticks,phase=take
    tr=tracker(take)
    start=name.endswith('_start')
    stop='_stop' in name
    turn=name.endswith('_turn')
    step_side=name.startswith('step_')
    mirror=name.endswith('_mirror')
    gear='run' if name.startswith('run_') else 'walk'
    neutral=sample(r,'idle',0.)
    shift=name in GEARS
    if shift:
        incoming,gear,at=GEARS[name]
        entry=sample(r,incoming,at)
    target=sample(r,gear,phase) if start or turn or shift else neutral
    origin,z0=tr.pose(r,a,mirror)
    end=tr.pose(r,b,mirror)[0]
    poses=[]
    for j in range(ticks+1):
        t=j/ticks
        p,z=tr.pose(r,a+(b-a)*t,mirror)
        if turn:
            # The scene rotates the root around Y with exactly this curve.
            # Leave the actor's asymmetrical head lead and braking twist.
            p.hip.x-=origin.hip.x+(end.hip.x-origin.hip.x)*t
            p.hip.z=0.
            yaw_pose(p,rot(y=-angle(name)*step(0.,1.,t)))
        elif step_side:
            x=p.hip.x-origin.hip.x
            p.hip.x=0.
            p.hip.z=(z-z0)*.38
        else:
            p.hip.x-=origin.hip.x
            p.hip.x*=.53
        p.hip.y-=sole(p)
        if shift:
            p=loaded_mix(entry,p,step(0.,.32,t))
        elif start or step_side:
            p=neutral.mix(p,step(0.,.24,t))
        out=step(.72 if step_side else .64 if shift else .52,1.,t)
        p=loaded_mix(p,target,out) if shift else p.mix(target,out)
        if r.body.winged:
            dragon(p,gear if not step_side else 'idle',t)
            for k in r.parent:
                if k.startswith(('wing_','tail_')):
                    if start:
                        p.q[k]=neutral.delta(k).slerp(p.delta(k),step(.0,.50,t))
                    if shift:
                        p.q[k]=entry.delta(k).slerp(p.delta(k),step(0.,.50,t))
                    p.q[k]=p.delta(k).slerp(target.delta(k),out)
        if step_side:
            p.travel=X*x
        poses.append(p)
    smooth_twist(poses,27.)
    # Endpoints must match the connected gait. Keep the short flight of
    # the receiving sprint, including its foot above the ground.
    floor_fit(poses,surface)
    if start or step_side:
        first=poses[0]
        first.hip=neutral.hip.copy()
    elif shift:
        poses[0].hip=entry.hip.copy()
    poses[-1].hip=target.hip.copy()
    return poses


def extra(r,name,surface):
    """Walk through a change of height. Keep controls responsive during the clip."""
    from performance import sample
    file,a,b,ticks=EXTRAS[name]
    retreat=name=='backstep'
    up=name.removesuffix('_mirror') in ('crouch_walk_rise','crouch_run_rise')
    mirror=name.endswith('_mirror')
    gear='run' if 'run' in name else 'walk'
    raw=source(file)
    tr=Track(raw,0,len(raw['Hips'])-1) if gear=='run' else Track(raw,20,85 if not up else 103,backwards=retreat)
    before,after,begin,finish=LEVELS.get(name,('idle','idle',0.,0.))
    start=sample(r,before,begin)
    end=sample(r,after,finish)
    x0=tr.pose(r,a,mirror)[0].hip.x
    out=[]
    for i in range(ticks+1):
        t=i/ticks
        p,z=tr.pose(r,a+(b-a)*t,mirror)
        p.hip.x=(p.hip.x-x0)*.5
        p.hip.y-=sole(p)
        p.hip.z=-.035 if retreat else -.035-.10*(1.-t if up else t)
        leave=step(0.,.25,t)
        enter=step(.68,1.,t)
        p=loaded_mix(loaded_mix(start,p,leave),end,enter)
        if r.body.winged:
            for k in r.parent:
                if k.startswith(('wing_','tail_')):
                    p.q[k]=start.delta(k).slerp(end.delta(k),step(0.,1.,t))
        out.append(p)
    smooth_twist(out,27.)
    floor_fit(out,surface)
    out[0].hip=start.hip.copy()
    out[-1].hip=end.hip.copy()
    return out
