"""Round-off into back salto. Both skills and the rebound are a single
continuous Parkour optical take, including the change in facing at landing.
"""
import numpy as np
from math import sqrt, radians
from pose import V,Y,Z,Q,step,solve
import parkour
from contacts import floor_fit, move_wrist, smooth_twist, envelope

TAKE='round-off-back-flip-149'
# Source clock, in 60 Hz samples. Select a rolling entry only at speed.
FIRST={'roundoff_backflip':171,'run_roundoff_backflip':234}
LAST=407
PUSH=312
LAND=359
# The PARC capture has wrist centres, without finger rotations.
# First and last frames of the two distinct load transfers.
PALMS={'r':(267,280,290,302),'l':(273,285,293,305)}


def plant(poses,surface,first):
    """A two-stage support projection. Estimate stationary targets from the
    measured wrist tracks, then allow the shoulder girdle to reach around the
    rib cage. This keeps the palm fixed as the legs swing overhead, without
    making the arm any longer. The body can sink only as far as the horns,
    head and trailing foot allow.
    """
    anchors={}
    lower=np.zeros(len(poses))
    for side,(a,b,c,d) in PALMS.items():
        key='hand_'+side
        samples=poses[b-first:c+1-first]
        world=[p.pos(key)+p.travel for p in samples]
        mid=samples[len(samples)//2]
        anchor=V(np.median(np.asarray(world),axis=0))
        anchor.y=mid.pos(key).y-surface.skin(mid)[surface.hands[side],1].min()+.0045
        anchors[side]=anchor
        for f in range(b-3,c+4):
            i=f-first
            p=poses[i]
            start=p.pos('upperarm_'+side)+p.travel
            reach=p.r.seg['upperarm_'+side]+p.r.seg['lowerarm_'+side]
            vec=start-anchor
            required=vec.y-sqrt(max(.0,reach**2-vec.x**2-vec.z**2))
            weight=step(b-3,b,f)*(1.-step(c,c+3,f))
            lower[i]=max(lower[i],weight*min(.054,required-.022))
    for p,drop in zip(poses,envelope(lower,.010,3)):
        if drop>1e-6:
            allowed=surface.skin(p)[~surface.arms,1].min()+p.travel.y-.006
            p.hip.y-=max(0.,min(allowed,drop))
    for side,(a,b,c,d) in PALMS.items():
        up,low,hand,neck=(k+'_'+side for k in ('upperarm','lowerarm','hand','clavicle'))
        for f in range(b-5,c+6):
            p=poses[f-first]
            amount=step(b-5,b,f)*(1.-step(c,c+5,f))
            wrist=p.pos(hand)
            target=wrist.lerp(anchors[side]-p.travel,amount)
            pivot,shoulder=p.pos(neck),p.pos(up)
            reach=p.r.seg[up]+p.r.seg[low]-.0004
            if (target-shoulder).length>reach:
                mid,_,_=solve(pivot,target,(shoulder-pivot).length,reach,shoulder-pivot)
                adjust=(shoulder-pivot).rotation_difference(mid-pivot)
                adjust=Q().slerp(adjust,min(1.,radians(21.)/max(.0001,adjust.angle)))
                p.q[neck]=adjust @ p.delta(neck)
            move_wrist(p,side,target)


def sequence(r,name,surface):
    from performance import dragon
    first=FIRST[name]
    take=(TAKE,first,LAST,90,PUSH,LAND)
    poses=[]
    for frame in range(first,LAST+1):
        t=(frame-first)/(LAST-first)
        p=parkour.source_frame(r,name,t,take,exit_yaw=180.)
        if r.body.winged:
            # The turn belongs to the donor pelvis. Keep both the tail and
            # the membranes on its rotating frame, including at the cut.
            dragon(p,name,t)
        poses.append(p)
    parkour.filter_joints(poses,leg_twist=True)
    for side,(a,b,c,d) in PALMS.items():
        direction=V((.80,0.,-.60)) if side=='r' else -Z
        for frame in range(a+1,d):
            p=poses[frame-first]
            amount=step(a,b-3,frame)*(1.-step(c+2,d,frame))
            keys=[k for k in r.parent if k.endswith('_'+side) and
                k.split('_')[0] in ('hand','thumb','index','middle','ring','pinky')]
            before={k:p.delta(k) for k in keys}
            for k in keys:
                if k.startswith('thumb_'):
                    p.q.pop(k,None)
            p.hand(side,direction,-Y,.012)
            for k in keys:
                p.q[k]=before[k].slerp(p.delta(k),amount)
    smooth_twist(poses)
    smooth_twist(poses,25.,('foot','ball'))
    plant(poses,surface,first)
    # Extra sub-frame margin when the first thumb sweeps onto the floor.
    floor_fit(poses,surface,reference=[.002 if 266<=i<=279 else 0. for i in range(first,LAST+1)],pad=.002)
    return poses
