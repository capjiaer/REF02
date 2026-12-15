"""Retarget the independent hhtools flat-ground flips from the PARC source skeleton.

Input is the animation-only, data-only GLB conversion by codepawl. See
assets/parkour for licenses. Heading is normalized, never time-reversed.
"""
import json
from functools import lru_cache
from math import atan2, degrees
import numpy as np
from body import ROOT
from pose import Pose, Q, V, X, Y, Z, SIDES, align, rot, step, sat
import athletic
from stock import Source

# File, first sample, last sample, source to character yaw, last ground push, contact.
FLIPS = {
    'frontflip': ('front-flip-148', 241, 342, 90, 260, 298),
    'backflip': ('back-flip-146', 202, 324, -90, 243, 281),
    'sideflip': ('side-flip-144', 269, 359, 0, 291, 329),
    'sideflip_left': ('side-flip-144', 269, 359, 0, 291, 329),
    'run_frontflip': ('front-flip-148', 211, 342, 90, 260, 298),
    'run_sideflip': ('side-flip-144', 235, 359, 0, 291, 329),
    'run_sideflip_left': ('side-flip-144', 235, 359, 0, 291, 329),
}
HZ=60
SKILLS=tuple(FLIPS)+(athletic.BRAKE,)
STYLE=json.loads((ROOT/'skeleton/flip_style.json').read_bytes())


def timing(name):
    if name==athletic.BRAKE:
        return athletic.END,athletic.PUSH,athletic.LAND
    _,a,b,_,push,land=FLIPS[name]
    return b-a,push-a,land-a


def duration(name):
    extra=STYLE[name.removesuffix('_left')]['extra_air_frames']
    return (timing(name)[0]+extra)/HZ


def flight_distance(u):
    """Constant extra horizontal velocity except for short easing at toe-off and contact."""
    w=.12
    u=sat(u)
    if u<w:
        return .5*u*u/(w*(1.-w))
    if u>1.-w:
        return 1.-.5*(1.-u)**2/(w*(1.-w))
    return (u-.5*w)/(1.-w)


def frame(r,name,t):
    length,push,land=timing(name)
    style=STYLE[name.removesuffix('_left')]
    extra=style['extra_air_frames']
    clock=(length+extra)*t
    u=sat((clock-push)/(land+extra-push))
    # Time dilation affects only the aerial interval. The source take and its
    # support frames keep their order, velocity and spacing around both contacts.
    at=clock-extra*step(0.,1.,u)
    if name==athletic.BRAKE:
        p=athletic.running_backflip(r,at)
    else:
        p=source_frame(r,name,at/length)
    axis=0 if 'sideflip' in name else 2
    sign=-1 if 'backflip' in name or name.endswith('sideflip') else 1
    p.travel[axis]+=sign*style['extra_distance_m']*flight_distance(u)
    return p


@lru_cache(maxsize=6)
def recording(filename):
    source=Source(ROOT/'assets/parkour'/(filename+'_sk.glb'))
    assert 'meshes' not in source.doc and len(source.names)==15
    return source.take(HZ)


def angular(qs,i):
    k=int(i)
    return qs[k].slerp(qs[k+1],i-k)


def spatial(vs,i):
    k=int(i)
    return vs[k].lerp(vs[k+1],i-k)


def source_frame(r,name,t,take=None,exit_yaw=0.):
    filename,first,last,yaw,push,land=take if take else FLIPS[name]
    points,rotations=recording(filename)
    pose=Pose(r)
    mirror=name.endswith('_left')
    heading=rot(y=yaw)
    def point(k,at):
        v=heading @ spatial(points[k],at)
        if mirror:
            v.x=-v.x
        return v
    i=first+(last-first)*t
    def rotation(k):
        q=heading @ angular(rotations[k],i)
        return Q((q.w,q.x,-q.y,-q.z)) if mirror else q
    size=r.hip_height/.944
    begin=point('pelvis',first)
    end=point('pelvis',last)
    current=point('pelvis',i)
    base=(current-begin)*size
    side='sideflip' in name
    depth=0 if side else 2
    lateral=2-depth
    # Only the controller owns displacement in the direction of travel.
    # Small lateral corrections stay on the hip and return to zero after recovery.
    pose.hip=V((0.,current.y*size,0.))
    pose.hip[lateral]=base[lateral]-(end[lateral]-begin[lateral])*t*size
    pelvis,chest,head=[rotation(k) for k in ('pelvis','torso','head')]
    pose.spine(pelvis,chest,head,.2,.44)
    air=step(push-1,push+7,i)*(1.-step(land-7,land+1,i))
    pfoot={}
    for s,n in SIDES:
        label='left_' if (s>0)!=mirror else 'right_'
        def diff(a,b):
            return (point(label+b,i)-point(label+a,i)).normalized()
        humerus=diff('upper_arm','lower_arm')
        fore=diff('lower_arm','hand')
        flex=step(push-9,push+10,i)*(1.-step(land-6,land+8,i))
        palm=chest @ (-s*X)
        if abs(palm.dot(fore))>.88:
            palm=(palm*.63-humerus*.37).normalized()
        pose.arm(n,humerus,fore,palm,fore,.22+.34*flex)
        # The PARC toes and wrists have no extra motion channels. Restore
        # contact pitch from the shank plane and normalized ankle height.
        a,b=diff('thigh','shin'),diff('shin','foot')
        axis=a.cross(b)
        lateral_axis=pelvis @ X
        if axis.dot(lateral_axis)<0:
            axis=-axis
        k=step(.035,.39,axis.length)
        axis=lateral_axis.lerp(axis.normalized(),k).normalized()
        pose.q['thigh_'+n]=align(r.d['thigh_'+n],X,a,axis)
        pose.q['calf_'+n]=align(r.d['calf_'+n],X,b,axis)
        shank=align(-Y,X,b,axis)
        contact=rotation('pelvis') @ Z
        ground=rot(0,degrees(atan2(contact.x,contact.z))+s*5)
        if push-3<=i<=land+3:
            # Keep the planted ends stable while the trunk turns through vertical.
            at=push-4 if i<(push+land)*.5 else land+4
            facing=heading @ angular(rotations['pelvis'],at) @ Z
            ground=rot(0,degrees(atan2(-facing.x if mirror else facing.x,facing.z))+s*5)
        height=point(label+'foot',i).y
        airborne=max(air,step(.131,.29,height))
        pitch=step(.127,.206,height)*31.
        ground_foot=ground @ rot(pitch)
        flying=shank @ rot(23.+12.*flex)
        pose.q['foot_'+n]=ground_foot.slerp(flying,airborne)
        pose.q['ball_'+n]=ground.slerp(flying,airborne)
        pfoot[n]=point(label+'foot',i)
    # Match sole height on the two sides of the flight arc. A deep knee
    # compression on landing stays in the pose, not in the collision capsule.
    clearance=1.e5
    for s,n in SIDES:
        floor=min(pose.pos('foot_'+n).y-.083*r.s,
                  pose.pos('ball_'+n).y-.027*r.s,pose.pos('ball_leaf_'+n).y-.024*r.s)
        clearance=min(clearance,floor)
    grounded=1.-step(.13,.193,min(a.y for a in pfoot.values()))
    pose.hip.y-=min(clearance,0.)+max(clearance,0.)*grounded
    travel=V((0.,0.,0.))
    travel[depth]=base[depth]
    travel.y=max(0.,pose.hip.y-r.hip_height)*step(push-5,push+2,i)*(1.-step(land-3,land+2,i))
    pose.hip.y-=travel.y
    # Match the idle at both cut points without sliding an entire approach in.
    from locomotion import upright
    start=1. if name.startswith('run_') else step(first,first+(12 if side else 9),i)
    weight=start*(1.-step(last-14,last,i))
    if weight<1.:
        rest=upright(r,0.)
        if exit_yaw and i>last-14:
            from contacts import yaw_pose
            yaw_pose(rest,rot(y=exit_yaw))
        pose=rest.mix(pose,weight)
    pose.travel=travel
    return pose

def filter_joints(poses,leg_twist=False):
    """Stabilize the twist ambiguity of straight elbows and unmarked feet.

    Triangular Gaussian-like binomial filter in one hemisphere of S3. Restore
    the measured arm direction after filtering roll, locking the elbow/wrist
    positions. Do not filter pelvis, trunk, knees, timing or travel.
    """
    r=poses[0].r
    weights=(1,6,15,20,15,6,1)
    for k in r.parent:
        family=k.split('_')[0]
        limb=family in ('upperarm','lowerarm') or (leg_twist and family in ('thigh','calf'))
        if not limb and family not in ('hand','index','middle','pinky','thumb','ring','foot','ball'):
            continue
        old=[p.delta(k) for p in poses]
        for i in range(1,len(poses)-1):
            base=old[i]
            blend=np.zeros(4)
            for j,w in enumerate(weights):
                q=old[min(len(old)-1,max(i+j-3,0))]
                blend+=np.asarray(q)*(w if q.dot(base)>=0 else -w)
            new=Q(blend).normalized()
            if limb:
                new=(new @ r.d[k]).rotation_difference(base @ r.d[k]) @ new
            poses[i].q[k]=new
    # Re-evaluate the minimum sole height after smoothing and cut blending.
    for p in poses[1:-1]:
        floor=min(p.pos(b+'_'+n).y+p.travel.y-h*r.s for _,n in SIDES
                  for b,h in [('foot',.083),('ball',.027),('ball_leaf',.024)])
        if floor<0.:
            p.hip.y-=floor
