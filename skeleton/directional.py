"""Camera-relative footwork cut from ACCAD and CMU optical recordings.

The reference body faces +Z. Its anatomical left is +X. Each cycle starts
with the left support, including rightward travel. No reversing a forward
walk or mirroring one side of a lateral step.
"""
from functools import lru_cache
from math import atan2, degrees, hypot
from typing import NamedTuple

import numpy as np

import acclaim
from body import ROOT
from capture import capture
from locomotion import foot_target, legs
from optical import posture
from pose import V, X, Y, Z, SIDES, Pose, rot, smooth, step


class Cycle(NamedTuple):
    title: str
    take: str
    first: int
    last: int
    ticks: int
    stride: float
    axis: tuple
    support: tuple

    @property
    def duration(self):
        return self.ticks/60.

    @property
    def speed(self):
        return self.stride/self.duration


# Contact intervals are the measured stationary portions of each ankle.
# The foot can still be planted across the seam at 1.0.
CYCLES={
    'strafe_left': Cycle('向左并步','141_33',712,784,37,.70,(1,0,0),((.06,.41),(.57,.98))),
    'strafe_right':Cycle('向右并步','141_33',227,305,39,.735,(-1,0,0),((.05,.54),(.63,.98))),
    'walk_back':   Cycle('倒走','Male2_B5_WalkBackwards',41,73,64,1.30,(0,0,-1),((.065,.45),(.57,.94))),
    'crouch_left': Cycle('向左潜行','139_15',778,879,51,.626,(1,0,0),((.095,.585),(.68,1.18))),
    'crouch_right':Cycle('向右潜行','139_15',275,362,44,.563,(-1,0,0),((.08,.54),(.55,1.044))),
    'crouch_back': Cycle('半蹲后退','136_12',611,773,81,.963,(0,0,-1),((.055,.403),(.55,.91))),
}


class Pivot(NamedTuple):
    title: str
    take: str
    first: int
    last: int
    ticks: int
    yaw: int
    swing: tuple


# The two feet turn in sequence. Timing follows 120 Hz ankle-marker motion,
# with a shorter playback duration for the input response.
PIVOTS={
    'pivot_left':Pivot('原地左转','69_17',108,275,34,90,((145,194),(204,265))),
    'pivot_right':Pivot('原地右转','69_18',126,317,36,-90,((235,293),(168,224))),
}


@lru_cache(maxsize=None)
def raw(key):
    if key.startswith('Male'):
        return capture(ROOT/'assets/accad'/(key+'.bvh'),True)
    return acclaim.capture(ROOT/'assets/cmu'/(key+'.amc'))


def angle(toe):
    return degrees(atan2(toe.x,toe.z)),degrees(atan2(-toe.y,hypot(toe.x,toe.z)))


def knee_pole(upper,lower,foot_yaw):
    # Give the optical knee plane priority, with a stable pole at full
    # extension where the cross product has no useful direction.
    pole=upper-(upper+lower)*upper.dot(upper+lower)/max(1.e-6,(upper+lower).length_squared)
    target=rot(y=foot_yaw*.55) @ Z
    return target.lerp(pole.normalized(),.88*step(.022,.115,pole.length))


class Stride:
    def __init__(self,clip):
        self.clip=clip
        m=raw(clip.take)
        a,b=clip.first,clip.last
        delta=m['Hips'][b]-m['Hips'][a]
        delta[1]=0.
        self.length=float(np.linalg.norm(delta))
        along=delta/self.length
        up=np.array([0.,1.,0.])
        x=along*clip.axis[0] if clip.axis[0] else np.cross(up,-along)
        basis=np.array([x,up,np.cross(x,up)])
        self.count=b-a
        time=np.linspace(0.,1.,b-a+1)[:,None]
        self.points={}
        for key,rows in m.items():
            v=(rows[a:b+1]-m['Hips'][a]) @ basis.T
            v-=time*(v[-1]-v[0])
            # Smooth the small marker jitter on 120 Hz data, cyclically.
            v=v[:-1].copy()
            if not clip.take.startswith('Male'):
                for _ in range(3):
                    v=(np.roll(v,-1,axis=0)+2.*v+np.roll(v,1,axis=0))*.25
            self.points[key]=v
        centre=self.points['Hips'].mean(0)
        for v in self.points.values():
            v-=centre
        self.leg=sum(np.linalg.norm(m[k]-m[j],axis=1).mean() for k,j in [
            ('LeftUpLeg','LeftLeg'),('LeftLeg','LeftFoot')])
        self.fits={}
        for i,(s,n) in enumerate(SIDES):
            tag='Left' if s>0 else 'Right'
            lo,hi=clip.support[i]
            mid=(lo+hi)*.5
            foot=self.points[tag+'Foot']
            toe=self.points[tag+'ToeBase']
            span=np.rint(np.linspace(lo,hi,13)*self.count).astype(int)%self.count
            yaw,flat=angle(V(np.median(toe[span]-foot[span],axis=0)))
            anchor=self.point(tag+'Foot',mid)
            # Subject 141 has a marked fixed yaw in the left toe segment
            # even at rest. Measure it against the shoulders at both stops.
            bias=0.
            if clip.take=='141_33':
                still=np.r_[5:47,990:1042]
                v=(m[tag+'ToeBase']-m[tag+'Foot'])[still]
                across=(m['LeftArm']-m['RightArm'])[still]
                a=np.arctan2(v[:,0],v[:,2])+np.arctan2(across[:,2],across[:,0])
                bias=degrees(float(np.median(np.angle(np.exp(1j*a)))))-s*4.
            self.fits[n]=lo,hi,mid,anchor,yaw,flat,float(np.median(foot[span,1])),bias

    def point(self,key,t):
        # Same periodic Catmull-Rom interpolant as the forward gait, but
        # left and right stay independent on an asymmetric lateral step.
        from optical import Cycle as Walker
        return V(Walker.interp(self,key,t))


@lru_cache(maxsize=None)
def recording(name):
    return Stride(CYCLES[name])


def moving(r,name,t):
    tr=recording(name)
    clip=tr.clip
    axis=V(clip.axis)
    low=name.startswith('crouch')
    side=bool(clip.axis[0])
    ratio=(r.seg['thigh_l']+r.seg['calf_l'])/tr.leg
    travel=clip.stride/tr.length
    phase=tr.point('Hips',t)
    def horizontal(v):
        flat=V((v.x,0.,v.z))
        return flat*ratio+axis*flat.dot(axis)*(travel-ratio)
    p=Pose(r)
    p.hip=horizontal(phase)+Y*(r.hip_height+phase.y*ratio-(.183 if low else .054)*r.s)
    p.hip.z-=(.094 if low else .04)*r.s
    posture(p,lambda k:tr.point(k,t))
    goals={}
    locked=set()
    air={}
    for s,n in SIDES:
        tag='Left' if s>0 else 'Right'
        thigh,knee,ankle,toe=(tr.point(tag+k,t) for k in ('UpLeg','Leg','Foot','ToeBase'))
        lo,hi,mid,anchor,yaw,flat,level,bias=tr.fits[n]
        now=(t-mid+.5)%1.+mid-.5
        load=step(lo-.092,lo,now)*(1.-step(hi,hi+.092,now))
        point=horizontal(ankle).lerp(horizontal(anchor)-axis*clip.stride*(now-mid),load)
        point.z-=(.094 if low else .04)*r.s
        # The actor's malleoli can be closer together than this avatar's
        # foot width when the feet meet. Increase both spacings equally.
        point.x+=s*(.032 if side else .05 if low else .016)*r.s
        heading,tilt=angle(toe-ankle)
        # A near-vertical toe marker cannot define a stable yaw. Transfer
        # to the measured support heading as its horizontal chord vanishes.
        heading=yaw-bias+(heading-yaw)*(1.-load)*(1.-step(39.,73.,tilt))
        heel=min(43.,max(-21.,tilt-flat))*(1.-load)
        rise=max(0.,(ankle.y-level)*ratio)*(1.-load)
        goal=foot_target(r,n,point.x,point.z,rise,heel,heading)
        pole=knee_pole(knee-thigh,ankle-knee,heading)
        goals[n]=(*goal,pole)
        air[n]=rise
        if lo<=now<=hi:
            locked.add(n)
    # The turns of the sole may overlap, but walking has no flight phase.
    # Remove the shared marker offset during transfer, leaving the relative
    # height of the swinging foot and both heel rotations untouched.
    for goal in goals.values():
        goal[0].y-=min(air.values())
    legs(p,goals,locked)
    return p


def pivot(r,name):
    """Use one measured quarter-turn and restore the yaw in the player."""
    from contacts import yaw_pose
    from links import loaded_mix
    from athletic import Track
    from performance import dragon,sample
    clip=PIVOTS[name]
    m=raw(clip.take)
    a,b=clip.first,clip.last
    x=(m['LeftUpLeg'][a:a+5]-m['RightUpLeg'][a:a+5]).mean(0)
    tr=Track(m,a,b,axis=np.cross(x,[0.,1.,0.]))
    ref=sample(r,'idle',0.)
    scale=(r.seg['thigh_l']+r.seg['calf_l'])/tr.leg
    centre=tr.point('Hips',a)
    drift=tr.point('Hips',b)-centre
    poses=[]
    for i in range(clip.ticks+1):
        t=i/clip.ticks
        frame=a+(b-a)*t
        p,_=tr.pose(r,frame)
        q=rot(y=-clip.yaw*smooth(t))
        p.hip=ref.hip+q @ ((tr.point('Hips',frame)-centre-drift*t)*scale)
        for k in list(p.q):
            if k!='root':
                p.q[k]=q @ p.q[k]
        goals={}
        fixed=set()
        for j,(s,n) in enumerate(SIDES):
            tag='Left' if s>0 else 'Right'
            lo,hi=clip.swing[j]
            u=step(lo,hi,frame)
            ankle=tr.point(tag+'Foot',frame)
            lift=max(0.,ankle.y-(tr.point(tag+'Foot',lo).y*(1.-u)+tr.point(tag+'Foot',hi).y*u))*scale
            if frame<=lo or frame>=hi:
                fixed.add(n)
                lift=0.
            else:
                lift*=step(.0,.14,u)*(1.-step(.86,1.,u))
            base=ref.pos('foot_'+n)
            heading=q @ rot(y=clip.yaw*u)
            goal=heading @ base+Y*lift
            foot=heading @ ref.delta('foot_'+n)
            goals[n]=(goal,foot,heading @ ref.delta('ball_'+n),heading @ V((.13*s,0.,1.)))
        if t<.22:
            p=loaded_mix(ref,p,step(0.,.22,t))
        elif t>.8:
            p=loaded_mix(p,ref,step(.8,1.,t))
        legs(p,goals,fixed)
        for side in 'lr':
            p.q.pop('ball_leaf_'+side,None)
        if r.body.winged:
            dragon(p,name,t)
        poses.append(p)
    return poses
