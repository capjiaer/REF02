"""Contextual mantles and two exits from each walkable height.

All calculations below use +Z as approach / departure, Y up. The root in
the library always starts at zero. Contact points are measured in metres
from the near vertical plane, not relative to a particular training lane.
"""
from functools import lru_cache
from math import sqrt
import numpy as np

from body import ROOT
from pose import Pose,V,Q,X,Y,Z,SIDES,step,rot,sat,solve
from contacts import COURT,floor_fit,envelope,place_hands,tail_clear,smooth_twist,yaw_pose,fit_palms,move_wrist
from stock import universal
from athletic import Track,sole
from capture import capture
from locomotion import upright
from leap import jump
import acclaim
import ledge

ROOF=COURT['roof']
EDGE=COURT['edge']
TURN=46
BACK=68
LOWER=63
MANTLE=66
PLANT_TICKS=12
PUSH=21
BRACE=TURN+BACK


def course(name):
    return COURT['roof' if name.startswith('mantle') else 'high']


def drop_ticks(name):
    h=course(name)['height']
    # One acceleration, one take-off speed. The platform supplies the height.
    return round(60*(1.04+sqrt(1.04**2+2*9.81*h))/9.81)


TICKS={'wall':ledge.CLIMB,'mantle':MANTLE+PLANT_TICKS}
TICKS.update(ledge_brace=80,ledge_recover=BACK)
for stem in ('wall','mantle'):
    TICKS[stem+'_down']=TURN+BACK+LOWER
    TICKS[stem+'_drop']=PUSH+drop_ticks(stem)


def mantle(r,surface):
    """UAL2 ClimbUp_1m fitted to a 1.20 m surface and a one-hand plant."""
    from performance import dragon
    h,entry,exit=ROOF['height'],ROOF['entry'],ROOF['exit']
    stand=upright(r,0.)
    poses=[]
    forward=[]
    for j in range(MANTLE+1):
        u=j/MANTLE
        f=20.*sat((j-6)/49.)
        p=universal(r,'climbup_1m',f)
        p.hip.z=p.hip.z*.92574/r.hip_height-entry
        p.hip.y+=.207*step(0.,4.,f)
        if j<10:
            start=upright(r,0.)
            start.hip.z-=entry
            p=start.mix(p,step(0.,10.,j))
        if j>42:
            end=upright(r,0.)
            end.hip+=V((0.,h,exit))
            p=end.mix(p,1.-step(42.,MANTLE,j))
        # Plant the inside foot, then progressively transfer to both feet.
        correction=.004-sole(p)
        if f>3.:
            correction=max(correction,(h+.012-(p.pos('foot_r').y-.084*r.s))*step(3.,5.,f)*(1.-step(14.,17.,f)))
        if f>9.:
            correction=max(correction,h+.009-sole(p))
        p.hip.y+=max(0.,correction)*(1.-step(56,MANTLE,j))
        if r.body.winged:
            dragon(p,'mantle',u)
        xyz=surface.skin(p)
        low=(xyz[:,1]<h+.007)&~surface.arms if j<30 else np.zeros(len(xyz),bool)
        limit=np.max(xyz[low,2])+.03 if np.any(low) else 0.
        forward.append(p.hip.z-max(0.,limit))
        poses.append(p)
    ledge.approach(poses,np.asarray(forward))
    for j,p in enumerate(poses):
        u=j/MANTLE
        # Reach over the lip before loading it. Interpolating the wrist
        # straight from the last walking swing to the hold cuts the corner
        # with the fingertips, even when both endpoints clear the slab.
        plant=step(5.,12.,j)
        wrist=V((.253*r.s,h+.049+.108*(1.-plant),.087-.224*(1.-plant)))
        blend=step(0.,7.,j)*(1.-step(27.,39.,j))
        place_hands(p,{'l':wrist},blend,V((0.,.08,-1.)))
        # A leading support leg is already on the surface at this point.
        rise=(h+.009*(1.-step(51.,MANTLE,j)))*step(3,28,j)
        z=-entry+(entry-.375)*step(0.,20.,j)+(exit+.375)*step(28.,57.,j)
        p.travel=V((0.,rise,z+entry))
        p.hip-=V((0.,rise,z))
        if r.body.winged:
            dragon(p,'mantle',u)
            tail_clear(p,step(20,33,j)*(1.-step(42,62,j)),16.)
    smooth_twist(poses)
    # Slow only the loaded knee transfer. Both roots and all extensions
    # follow the same time warp, so the support mark stays in world space.
    poses[0].hip=stand.hip.copy()
    result=[]
    for j in range(MANTLE+PLANT_TICKS+1):
        frame=j-PLANT_TICKS*step(0.,37.,j)
        i=min(MANTLE-1,int(frame))
        a,b=poses[i:i+2]
        w=frame-i
        p=a.mix(b,w)
        p.travel=a.travel.lerp(b.travel,w)
        for k in r.parent:
            if k.startswith(('wing_','tail_')):
                p.q[k]=a.delta(k).slerp(b.delta(k),w)
        result.append(p)
    # Fit the final resampled rotations. A finger can pass the lip half
    # a sample earlier than the pre-warped joint centres suggest.
    clear_reach(result[:31],surface,entry,h)
    fit_top(result,surface,entry,h)
    fit_palms(result,surface,'l',(11,17,38,44),h)
    return result


def clear_reach(poses,surface,entry,h):
    """Keep the free hand outside the lip until its fingers clear the top.

    Move a wrist instead of lifting the entire character to rescue a fingertip.
    Use the recorded elbow as the pole vector and preserve the finger rotations.
    """
    wrists={side:surface.arms & np.char.endswith(surface.joint,'_'+side) for _,side in SIDES}
    shifts={side:[] for _,side in SIDES}
    for i,p in enumerate(poses):
        v=surface.skin(p)+np.asarray(p.travel)
        for side,mask in wrists.items():
            # The planted palm must stay on top. Leave small vertical
            # corrections to fit_top once this hand is above the lip.
            near=v[mask & (v[:,1]<h+.018) & (v[:,2]<entry+.10),2]
            if side=='l' and i>=9:
                shifts[side].append(0.)
                continue
            shifts[side].append(max(0.,near.max()+.030-entry) if near.size else 0.)
    for side,trace in shifts.items():
        u,e,w='upperarm_'+side,'lowerarm_'+side,'hand_'+side
        for i,(p,shift) in enumerate(zip(poses,envelope(trace,.018,3))):
            shift*=step(0,3,i)
            if shift<.0001:
                continue
            a,b,c=p.pos(u),p.pos(e),p.pos(w)
            mid,end,_=solve(a,c-Z*shift,(b-a).length,(c-b).length,b-a)
            p.q[u]=(b-a).rotation_difference(mid-a) @ p.delta(u)
            p.q[e]=(c-b).rotation_difference(end-mid) @ p.delta(e)


def fit_top(poses,surface,entry,h):
    lift=[]
    for p in poses:
        v=surface.skin(p)+np.asarray(p.travel)
        support=v[:,2]>=entry-.013
        lift.append(max(0.,.002-v[:,1].min(),h+.008-v[support,1].min() if support.any() else 0.))
    for i,(p,d) in enumerate(zip(poses,envelope(lift,.019,4))):
        p.hip.y+=d*step(0,4,i)*(1.-step(len(poses)-9,len(poses)-1,i))


def leap_off(r,name,surface):
    """Start from Quaternius GetOffWall_2m and join CMU 16_03 before impact."""
    from performance import dragon
    h=course(name)['height']
    ticks=drop_ticks(name)
    seconds=ticks/60.
    poses=[]
    launch=upright(r,0.)
    errors=[]
    for i in range(PUSH+ticks+1):
        u=sat((i-PUSH)/ticks)
        k=i/(PUSH+ticks)
        f=min(19.,max(0.,12.5+(i-PUSH)*.48))
        p=universal(r,'getoffwall_2m',f)
        p.hip.z=launch.hip.z
        p.hip.x*=.72
        p.hip.y-=sole(p)
        # Remove only the source's vertical displacement. The body keeps
        # its loaded knees, extension and asymmetric arm recovery.
        takeoff=jump(r,0,sat(i/PUSH))
        p=takeoff.mix(p,step(PUSH-6.,PUSH+8.,i))
        p.hip.y-=sole(p)*step(6.,14.,i)*(1.-step(PUSH+1.,PUSH+12.,i))
        p=p.mix(jump(r,1,u),step(.26,.85,u))
        height=-h*u+.5*9.81*seconds**2*u*(1.-u)
        approach=step(0.,PUSH,i)
        z=.19*approach+seconds*2.89*u
        if r.body.winged:
            # The clearance solver expects world height. A drop path is
            # relative to its platform and ends at -h, not at ground zero.
            p.travel=V((0.,height+h,z))
            if i<=PUSH:
                dragon(p,'jump_start',i/PUSH)
            else:
                dragon(p,'jump_air',u)
            tail_clear(p,step(8,25,i)*(1.-step(.72,.99,u)),3.+43.*step(.24,.70,u))
        p.travel=V((0.,height,z))
        xyz=surface.skin(p)+np.asarray(p.travel)
        near=xyz[:,2]<=EDGE['entry']+.02
        errors.append(max(0.,.004-xyz[near,1].min() if near.any() else 0.))
        poses.append(p)
    for p,dy in zip(poses,envelope(errors,.021,4)):
        p.hip.y+=dy
    poses[0].hip=launch.hip.copy()
    smooth_twist(poses)
    return poses


def sequence(r,name,surface):
    if name=='wall':
        return fitted_climb(r,surface)
    if name=='mantle':
        return mantle(r,surface)
    if name=='ledge_brace':
        return brace(r,surface)
    if name=='ledge_recover':
        return recover(r,surface)
    if name.endswith('_drop'):
        return leap_off(r,name,surface)
    return fitted_lower(r,name,surface)


@lru_cache(maxsize=1)
def fitted_climb(r,surface):
    return ledge.sequence(r,surface)


@lru_cache(maxsize=2)
def fitted_lower(r,name,surface):
    return lower(r,name,surface)

@lru_cache(maxsize=1)
def pivot_take():
    # The short pivot from ACCAD Female1 B15 covers two support transfers.
    return Track(capture(ROOT/'assets/accad/Female1_B15_WalkTurnAround180.bvh'),
                 151,195,axis=(1.,0.,0.))


@lru_cache(maxsize=1)
def release_take():
    return Track(acclaim.capture(ROOT/'assets/cmu/01_08.amc'),2220,2384,axis=(0.,0.,1.))


def pivot(r,surface):
    from math import atan2
    from performance import dragon
    tr=pivot_take()
    start=upright(r,0.)
    end=yaw_pose(upright(r,0.),rot(y=180.))
    poses=[]
    for j in range(TURN+1):
        t=j/TURN
        p,z=tr.pose(r,151.+44.*t)
        p.hip.x-=.94*t*tr.point('Hips',195.).x
        p.hip.z=.20*(z-.135)
        p=start.mix(p,step(0.,.23,t)).mix(end,step(.72,1.,t))
        # Constrain the pivot foot to the supporting strip of the narrow wall.
        for s,n in SIDES:
            k='foot_'+n
            foot=p.pos(k)
            target=foot.copy()
            target.z=max(-.165,min(.165,target.z))
            if abs(target.z-foot.z)>.0001:
                pole=p.pos('calf_'+n)-p.pos('thigh_'+n)
                p.leg(n,target,p.delta(k),p.delta('ball_'+n),pole)
        p.hip.y-=sole(p)*step(0.,.15,t)*(1.-step(.86,1.,t))
        p.travel=V()
        if r.body.winged:
            dragon(p,'pivot',t)
            direction=p.delta('pelvis') @ Z
            heading=Q(Y,atan2(direction.x,direction.z))
            for k in r.parent:
                if k.startswith('tail_'):
                    p.q[k]=heading @ p.delta(k)
        poses.append(p)
    floor_fit(poses,surface,pad=.002)
    return poses


def lower(r,name,surface):
    """Turn, back over the lip under hand support, then release and absorb.

    Contact geometry comes from the loaded portion of the ledge climb in
    reverse. The descent, hand release and landing use CMU 01_08 in forward
    time. That actor used a bar. Here palm targets lie on the actual ledge.
    """
    from performance import dragon
    h=course(name)['height']
    high=fitted_climb(r,surface)
    poses=pivot(r,surface)
    flip=rot(y=180.)
    offset=EDGE['entry']
    # Work facing the wall (+Z inward, y=0 ground). Turn to the outgoing
    # controller frame once, after solving the contact constraints.
    def emit(p,z,rise,u):
        p.hip-=V((0.,rise,z))
        p.travel=Y*rise
        if r.body.winged:
            dragon(p,'lower',u)
        yaw_pose(p,flip)
        p.travel=V((0.,rise-h,offset-z))
        poses.append(p)
    for j in range(1,BACK+1):
        u=j/BACK
        f=ledge.CLIMB+(38.-ledge.CLIMB)*u
        i=int(f)
        base=high[i].mix(high[i+1],f-i)
        travel=high[i].travel.lerp(high[i+1].travel,f-i)
        z=travel.z-ledge.APPROACH
        rise=max(0.,h+travel.y-ledge.HEIGHT)
        base.hip+=V((0.,h+travel.y-ledge.HEIGHT,z))
        emit(base.mix(base,0.),z,rise,u)
    # End of the assisted climb, before the hands let go.
    start=base
    # Reuse the measured wrist anchor of this profile. A constant offset
    # would bury a larger thumb, making the clearance pass push the entire
    # body off the wall exactly on the first hanging frame.
    anchors={n:start.pos('hand_'+n) for _,n in SIDES}
    start_z=z
    start_height=rise
    tr=release_take()
    a,b=2249,2375
    floor=tr.pose(r,2335.)[0].hip.y
    top=tr.pose(r,a)[0].hip.y
    recovery=upright(r,0.)
    recovery.hip.z-=EDGE['stand_off']
    for j in range(1,LOWER+1):
        t=j/LOWER
        f=a+(b-a)*t
        p,_=tr.pose(r,f)
        p.hip.x-=tr.point('Hips',a).x
        p.hip.z=-.367-.16*step(.22,.78,t)
        # Preserve the measured relative speed curve and final compression.
        u=sat((top-p.hip.y)/(top-floor))
        height=p.hip.y+(start.hip.y-top)*(1.-u)
        p.hip.y=max(height,p.hip.y-sole(p))
        p=start.mix(p,step(0.,.35,t))
        p=p.mix(recovery,step(.68,1.,t))
        z=start_z+(-EDGE['stand_off']-start_z)*step(.10,.72,t)
        rise=start_height*(1.-step(.0,.63,t))
        hold=1.-step(.37,.73,t)
        place_hands(p,anchors,hold,V((0.,-.21,-1.)))
        emit(p,z,rise,1.+t)
    smooth_twist(poses)
    # Move only away from the wall as the knees open underneath the hands.
    separation=[]
    for i,p in enumerate(poses[TURN+BACK:]):
        xyz=surface.skin(p)+np.asarray(p.travel)
        inside=xyz[:,1]<.008
        if i<24:
            # Palms are purposely closer than the clearance used for the
            # knees and toes. Reject actual crossings, not a loaded hand.
            for vertices in surface.hands.values():
                inside[vertices]=xyz[vertices,1]<.001

        separation.append(max(0.,offset+.018-xyz[inside,2].min()) if inside.any() else 0.)
    for p,shift in zip(poses[TURN+BACK:],envelope(separation,.016)):
        p.hip.z+=shift
    landing=poses[TURN+BACK:]
    floor_fit(landing,surface,reference=[-h]*len(landing))
    return poses


def copy_pose(p):
    out=Pose(p.r)
    out.hip=p.hip.copy()
    out.q={k:v.copy() for k,v in p.q.items()}
    return out


def recover(r,surface):
    """The loaded part in the original climbing direction, from the brace."""
    descent=fitted_lower(r,'wall_down',surface)
    result=[]
    for pose in reversed(descent[TURN:BRACE+1]):
        p=copy_pose(pose)
        p.travel=pose.travel-descent[BRACE].travel
        result.append(p)
    return result


def brace(r,surface):
    """Retain the shifts of CMU 01_08 while both palms stay fixed.

    The source hangs on a playground bar. Use the changes around its
    baseline, applied to the load-bearing wall posture shared by both lips.
    """
    base=fitted_lower(r,'wall_down',surface)[BRACE]
    take=release_take()
    a,b=1910,2070
    first,last=take.pose(r,a)[0],take.pose(r,b)[0]
    flip=rot(y=180.)
    frames=TICKS['ledge_brace']
    result=[]
    for j in range(frames+1):
        t=j/frames
        f=a+(b-a)*t
        source=take.pose(r,f)[0]
        p=copy_pose(base)
        weight=step(0.,.13,t)*(1.-step(.87,1.,t))
        delta=take.point('Hips',f)-take.point('Hips',a).lerp(take.point('Hips',b),t)
        p.hip+=flip @ delta*(.6*weight*r.s)
        for k in p.q:
            family=k.split('_')[0]
            if family not in ('pelvis','spine','neck','head','thigh','calf','foot','ball'):
                continue
            baseline=first.delta(k).slerp(last.delta(k),t)
            change=source.delta(k) @ baseline.inverted()
            p.q[k]=flip @ Q().slerp(change,.54*weight) @ flip.inverted() @ base.delta(k)
        for _,n in SIDES:
            move_wrist(p,n,base.pos('hand_'+n))
            assert (p.pos('hand_'+n)-base.pos('hand_'+n)).length<.001
        result.append(p)
    return result
