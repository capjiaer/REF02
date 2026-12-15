"""CMU 16_03 (High Jump), split only at the two support transitions."""
from math import atan2,degrees,sqrt
from functools import lru_cache
import numpy as np
from body import ROOT
from pose import Pose,V,X,Y,Z,SIDES,rot,step
from optical import posture
from acclaim import capture

# 0-based AMC samples. Raw timing at 120 Hz, exported at 60 Hz.
CUTS=(112,178,254,316)
JUMPS=('jump_start','jump_air','jump_land')
JUMP=tuple((b-a)/120. for a,b in zip(CUTS,CUTS[1:]))


@lru_cache(maxsize=1)
def take():
    pts=capture(ROOT/'assets/cmu/16_03.amc')
    x=(pts['LeftUpLeg']-pts['RightUpLeg'])[40:110].mean(0)
    x[1]=0.
    x/=np.linalg.norm(x)
    frame=np.array([x,[0,1,0],np.cross(x,[0,1,0])])
    return {k:v @ frame.T for k,v in pts.items()}


def jump(r,part,t):
    """Use the optical knee plane, heel lift and trunk lean on all profiles.

    The controller follows gravity between toe-off and touchdown. Store only
    relative bone poses, so the upward motion is never applied twice.
    """
    from locomotion import foot_target,legs,upright
    pts=take()
    i=CUTS[part]+(CUTS[part+1]-CUTS[part])*t
    j=int(i)
    def point(k):
        return V(pts[k][j]).lerp(V(pts[k][j+1]),i-j)
    p=Pose(r)
    posture(p,point)
    ref=upright(r,0.)
    base=V(pts['Hips'][95])
    offset=point('Hips')-base
    # Camera-relative movement comes entirely from player input. Remove the
    # performer's slow drift using the planted ankles before and after flight.
    drift=V(pts['Hips'][316])-base
    offset-=drift*step(CUTS[1],CUTS[2],i)
    source_leg=sum((point(a)-point(b)).length for a,b in (
        ('LeftUpLeg','LeftLeg'),('LeftLeg','LeftFoot')))
    scale=(r.seg['thigh_l']+r.seg['calf_l'])/source_leg
    p.hip=ref.hip+V((offset.x,0.,offset.z))*scale
    air=step(CUTS[1],CUTS[1]+11,i)*(1.-step(CUTS[2]-10,CUTS[2],i))
    data={}
    heights=[]
    for s,n in SIDES:
        label='Left' if s>0 else 'Right'
        a,k,b,toe=(point(label+key) for key in ('UpLeg','Leg','Foot','ToeBase'))
        upper=(k-a).normalized()*r.seg['thigh_'+n]
        lower=(b-k).normalized()*r.seg['calf_'+n]
        limb=upper+lower
        axis=upper.cross(lower).normalized()
        if axis.x<0:
            axis=-axis
        # CMU's foot segment descends approximately 20 degrees at rest.
        pitch=degrees(atan2((b-toe).y,(toe-b).z))
        neutral=pts[label+'ToeBase'][50]-pts[label+'Foot'][50]
        rest_pitch=degrees(atan2(-neutral[1],neutral[2]))
        heel=max(0.,pitch-rest_pitch)
        heel*=step(0.,4.,heel)
        # Use the same ground pivot as the receiving model's idle.
        foot,turn,ball=foot_target(r,n,ref.pos('foot_'+n).x,ref.pos('foot_'+n).z,
                                   heel=heel,yaw=s*6.)
        hip=p.pos('thigh_'+n)
        gap=foot-hip
        support=foot.y+sqrt(max(.01,limb.length_squared-gap.x**2-gap.z**2))
        heights.append(p.hip.y+support-hip.y)
        data[n]=(foot,limb,turn,ball.slerp(turn,air),axis)
    # The measured hip height at the apex contains the full jump height.
    # Blend from the contact solve to the residual above the ballistic root.
    u=(i-CUTS[1])/(CUTS[2]-CUTS[1])
    ground=sum(heights)*.5
    if air>0:
        begin,end=contact_heights(r)
        series=pts['Hips'][:,1]
        baseline=(1.-u)*series[CUTS[1]]+u*series[CUTS[2]]
        arc=point('Hips').y-baseline
        height=series[CUTS[1]:CUTS[2]+1].max()-.5*(series[CUTS[1]]+series[CUTS[2]])
        # Remove the same arc that Godot integrates. Preserve the measured
        # non-ballistic pelvic motion relative to the contact endpoints.
        p.hip.y=begin+(end-begin)*u+scale*(arc-4.*u*(1.-u)*height)
    else:
        p.hip.y=ground
    goals={}
    for s,n in SIDES:
        foot,limb,turn,ball,axis=data[n]
        hip=p.pos('thigh_'+n)
        ankle=foot.lerp(hip+limb,air)
        pole=(ankle-hip).cross(axis).normalized()
        goals[n]=(ankle,turn,ball,pole)
    legs(p,goals,set() if air>0. else {'l','r'})
    blend=step(CUTS[0],CUTS[0]+14,i)*(1.-step(CUTS[3]-24,CUTS[3],i))
    if blend<1.:
        p=ref.mix(p,blend)
        for side,n in SIDES:
            ankle,turn,ball,pole=goals[n]
            axis=V((side*.13,0.,1.)).lerp(pole,blend)
            goals[n]=(ref.pos('foot_'+n).lerp(ankle,blend),ref.delta('foot_'+n).slerp(turn,blend),
                      ref.delta('ball_'+n).slerp(ball,blend),axis)
        legs(p,goals,{'l','r'})
    return p

@lru_cache(maxsize=6)
def contact_heights(r):
    return jump(r,0,1.).hip.y,jump(r,2,0.).hip.y
