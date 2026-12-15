"""Optical take 143 (踢月转体) and the 044 inclined-plane rebound.

Samples are 60 Hz, with the optical movement in its original order. Keep
the single-foot plant in 143 and re-fit the inclined push of 044 to the
front face of the training wall. No extra whole-character rotations.
"""
from collections import namedtuple
import numpy as np
from contacts import COURT, envelope, floor_fit, smooth_twist
from pose import V, rot, solve, step
import parkour

Take=namedtuple('Take','file first last yaw launch land exit')
TAKES={
    'moon_twist':Take('moon-turn-143',220,355,-20,278,314,180),
    'run_moon_twist':Take('moon-turn-143',244,355,-20,278,314,180),
    'wall_rebound':Take('incline-flip-044',335,444,90,362,402,0),
}
WALL=float(COURT['high']['rebound_entry'])
PRESS=(351,359,364,373)


def orient_ankle(p,target,amount):
    # Preserve the captured knee pole. Solve in hip space without changing
    # either bone length or stretching an ankle to make contact.
    hip,knee,foot=(p.pos(name+'_r') for name in ('thigh','calf','foot'))
    aim=foot.lerp(target,amount)
    mid,end,_=solve(hip,aim,p.r.seg['thigh_r'],p.r.seg['calf_r'],knee-hip)
    p.q['thigh_r']=(knee-hip).rotation_difference(mid-hip) @ p.delta('thigh_r')
    p.q['calf_r']=(foot-knee).rotation_difference(end-mid) @ p.delta('calf_r')


def rebound(poses,surface,first):
    enter,hold,leave,out=PRESS
    mask=np.isin(surface.joint,['foot_r','ball_r','ball_leaf_r'])
    support=poses[hold-first:leave-first+1]
    ankle=V(np.median(np.asarray([p.pos('foot_r')+p.travel for p in support]),axis=0))
    for f in range(enter+1,out):
        p=poses[f-first]
        w=step(enter,hold,f)*(1.-step(leave,out,f))
        for name in ('foot_r','ball_r'):
            p.q[name]=p.delta(name).slerp(rot(-88.),w)
        depth=surface.skin(p)[mask,2].max()-p.pos('foot_r').z
        ankle.z=WALL-depth-.004
        orient_ankle(p,ankle-p.travel,w)
    # Catch the sweeping heel and the tip of the tail after release. Limit
    # the backwards correction per frame and keep the entry/exit unmodified.
    retreat=[]
    for p in poses:
        front=float(surface.skin(p)[:,2].max())+p.travel.z
        retreat.append(max(0.,front-WALL+.003))
    for p,amount in zip(poses,envelope(retreat,.024,3)):
        p.travel.z-=amount
    # The sweep may move the pelvis away from a stationary sole, especially
    # for the longer male leg. Resolve the same contact after the retreat.
    for f in range(enter+1,out):
        p=poses[f-first]
        w=step(enter,hold,f)*(1.-step(leave,out,f))
        gap=WALL-.004-p.travel.z-float(surface.skin(p)[mask,2].max())
        orient_ankle(p,p.pos('foot_r')+V((0.,0.,gap)),w)


def sequence(r,name,surface):
    from dragon_motion import dragon
    take=TAKES[name]
    frames=take.last-take.first
    poses=[]
    for k in range(frames+1):
        t=k/frames
        p=parkour.source_frame(r,name,t,take[:6],exit_yaw=take.exit)
        # Momentum can change once the loading foot has released. The
        # airborne time, angular order and impact pose stay as captured.
        release=PRESS[2] if name=='wall_rebound' else take.launch
        u=(k+take.first-release)/(take.land-release)
        p.travel.z+=parkour.STYLE[name]['extra_distance_m']*parkour.flight_distance(u)
        if r.body.winged:
            dragon(p,name,t)
        poses.append(p)
    parkour.filter_joints(poses,leg_twist=True)
    smooth_twist(poses)
    smooth_twist(poses,26.,('foot','ball'))
    if name=='wall_rebound':
        rebound(poses,surface,take.first)
    floor_fit(poses,surface)
    return poses
