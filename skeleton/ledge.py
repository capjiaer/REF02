"""Adapt the existing Mesh2Motion ledge take to the actual 1.85 m training wall.

The standoff is measured from the near face. Test the skinned surface, not just
the capsule. Only the upper, planar face is a palm support.
"""
from functools import lru_cache
import numpy as np
from contacts import COURT, smooth_twist, fit_palms
from pose import V,Y,Z,SIDES,step,sat,Pose
from locomotion import upright

HEIGHT=COURT['high']['height']
DEPTH=COURT['high']['depth']
APPROACH=COURT['high']['entry']
CLIMB=108
SECONDS=CLIMB/60.


def unbound(r,t):
    """Preserve the timing of ledge-climb-up and remove its root track."""
    p=r.source('wall',t)
    advance=.20*step(.30,.48,t)+DEPTH*.5*step(.45,.72,t)
    rise=sum(h*sat((t-start)/dt) for h,start,dt in
             ((.38,0.,.16),(.50,.16,.16),(.57,.32,.15),(.40,.47,.17)))
    lock=step(0.,.12,t)*(1.-step(.40,.53,t))
    center=(p.pos('hand_l')+p.pos('hand_r'))*.5
    p.hip.y+=(HEIGHT+.034-rise-center.y)*lock
    p.hip.z+=(.238-advance-center.z)*lock
    p.hip+=V((0.,rise,advance-.20))
    if t<.10:
        rest=upright(r,0.)
        rest.hip.z-=APPROACH
        p=rest.mix(p,step(0.,.10,t))
    return p,rise


def grip(p,t,brace=.048):
    """Reach the same two spots with elbows outside the front plane."""
    amount=step(.065,.148,t)*(1.-step(.58,.716,t))
    wrist=step(.065,.148,t)*(1.-step(.683,.79,t))
    if wrist<=0.:
        return p
    original=p.mix(p,0.)
    for s,n in SIDES:
        palm=V((s*.212*p.r.s,HEIGHT+brace,.004))
        for k in tuple(p.q):
            if k.startswith('thumb_') and k.endswith('_'+n):
                del p.q[k]
        p.reach(n,palm,V((s*.70,-.16,-1.)),-Y,Z,.014)
    if amount>=1.:
        return p
    result=original.mix(p,amount)
    # Release the arm before turning the fingers down behind the ledge.
    for k in tuple(result.q):
        if k.split('_')[0] in ('hand','thumb','index','middle','pinky','ring'):
            result.q[k]=original.delta(k).slerp(p.delta(k),wrist)
    return result


def approach(poses,limit):
    """Move forward only as the knees clear. Constrain speed before smoothing."""
    for i in range(len(limit)-2,-1,-1):
        limit[i]=min(limit[i],limit[i+1])
    for i in range(1,len(limit)):
        limit[i]=min(limit[i],limit[i-1]+.041)
    # Envelope must stay on the safe side even where the leading knee changes.
    kernel=np.array([1,4,6,4,1])/16.
    for _ in range(5):
        limit=np.minimum(limit,np.convolve(np.pad(limit,2,mode='edge'),kernel,'valid'))
    for pose,z in zip(poses,limit):
        pose.hip.z=z


@lru_cache(maxsize=1)
def sequence(r,surface):
    from performance import dragon
    poses=[]
    limits=[]
    rises=[]
    for j in range(CLIMB+1):
        t=(j/CLIMB)**1.23
        p,rise=unbound(r,t)
        if r.body.winged:
            dragon(p,'wall',t)
        xyz=surface.skin(p)
        # Below the wall top, vertices must stay behind the vertical face.
        # Once both feet are above the top, support is on the platform.
        soles=xyz[surface.legs,1].min()
        correction=max(0.,.002-soles)
        if t>=.61:
            correction=max(correction,HEIGHT+.011-soles)
        p.hip.y+=correction
        below=(xyz[:,1]+correction<HEIGHT+.010)&~surface.arms
        if t<.095:
            below=xyz[:,1]+correction<HEIGHT+.012
        z=p.hip.z
        if np.any(below):
            z-=max(0.,np.max(xyz[below,2])+.028)
        limits.append(z)
        poses.append(p)
        rises.append(rise)
    approach(poses,np.array(limits))
    # Calibrate palm clearance from the actual mesh of this profile.
    probe=poses[30].mix(poses[30],0.)
    xyz=surface.skin(grip(probe,(30/CLIMB)**1.23))
    contact=surface.arms&(xyz[:,2]>0.)
    brace=.048+HEIGHT+.012-xyz[contact,1].min() if np.any(contact) else .052
    for j,p in enumerate(poses):
        t=(j/CLIMB)**1.23
        p=grip(p,t,brace)
        # Keep the cylinder wholly in front of the wall until it has risen
        # above the top. Hip motion relative to the controller stays in the clip.
        height=rises[j]+step(.54,.64,t)*.008*(1.-step(.90,1.,t))
        z=-APPROACH+(.212*step(0.,.22,t))+(.368+DEPTH*.50)*step(.65,.88,t)
        p.hip-=V((0.,height,z))
        if t>.82:
            p=p.mix(upright(r,0.),step(.82,1.,t))
        p.travel=V((0.,height,APPROACH+z))
        if r.body.winged:
            dragon(p,'wall',t)
        poses[j]=p
    smooth_twist(poses)
    fit_palms(poses,surface,'lr',(17,23,67,74),HEIGHT)
    return poses
