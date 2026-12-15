"""Full-body, non-cyclic optical takes. Coordinate conventions match optical.py.

Run-up and landing are cut from the same ACCAD take. The sprint evade keeps
the brake from CMU 127_05 and only the aerial back somersault from CMU 88_05.
See assets/cmu and assets/accad for provenance and the source licences.
"""
from functools import lru_cache
from pathlib import Path
import numpy as np
from body import ROOT
from pose import Pose, V, X,Y,Z, SIDES, align, rot, step
from capture import capture
import acclaim

JUMP_CUTS={'run':(6,13,33,45),'walk':(63,71,91,104)}
STAGES=('start','air','land')
MOVING_JUMPS={gear+'_jump_'+side+suffix:(i,bool(side),gear)
              for gear in JUMP_CUTS for side in ('','r_') for i,suffix in enumerate(STAGES)}
BRAKE='run_backflip'
# 60 Hz output ticks of CMU back somersault. 88_05 sample 48 is the stance
# immediately after the cartwheel. Earlier images of the cartwheel are unused.
BACK_FIRST=48
CROSS=18
PUSH=CROSS+57-BACK_FIRST
LAND=CROSS+97-BACK_FIRST
END=CROSS+115-BACK_FIRST


def seconds(name):
    i,_,gear=MOVING_JUMPS[name]
    cuts=JUMP_CUTS[gear]
    return (cuts[i+1]-cuts[i])/30.


class Track:
    def __init__(self,raw,first,last,backwards=False,axis=None):
        z=raw['Hips'][last]-raw['Hips'][first] if axis is None else np.asarray(axis,dtype=float)
        z[1]=0
        z/=np.linalg.norm(z)
        if backwards:
            z=-z
        x=np.cross([0,1,0],z)
        frame=np.array([x,[0,1,0],z])
        origin=raw['Hips'][first].copy()
        origin[1]=0.
        self.points={k:(v-origin) @ frame.T for k,v in raw.items()}
        self.leg=sum(np.linalg.norm(raw[a]-raw[b],axis=1).mean() for a,b in
                     [('LeftUpLeg','LeftLeg'),('LeftLeg','LeftFoot')])

    def point(self,key,f,mirror=False):
        if mirror:
            if key.startswith('Left'):
                key='Right'+key[4:]
            elif key.startswith('Right'):
                key='Left'+key[5:]
        array=self.points[key]
        j=int(f)
        v=V(array[j]).lerp(V(array[j+1]),f-j)
        if mirror:
            v.x=-v.x
        return v

    def pose(self,r,f,mirror=False):
        point=lambda k:self.point(k,f,mirror)
        p=Pose(r)
        scale=(r.seg['thigh_l']+r.seg['calf_l'])/self.leg
        hip=point('Hips')
        across=point('LeftUpLeg')-point('RightUpLeg')
        shoulder=point('LeftArm')-point('RightArm')
        pelvis=align(X,Y,across,point('HipUp')-hip if 'HipUp' in self.points else Y)
        chest=align(X,Y,shoulder,point('Neck')-hip)
        if 'FaceUp' in self.points:
            head=align(Y,X,point('FaceUp')-point('Head'),shoulder)
        else:
            head=align(Y,X,point('Head')-point('Neck'),shoulder)
        p.spine(pelvis,chest,head)
        # Hip marker sits between femur heads, with a rig-specific vertical offset.
        mid=.5*(point('LeftUpLeg')+point('RightUpLeg'))
        origin=.5*(r.offset['thigh_l']+r.offset['thigh_r'])
        p.hip=mid*scale-pelvis @ origin
        forward=p.hip.z
        p.hip.z=0.
        for s,n in SIDES:
            prefix='Left' if s>0 else 'Right'
            a,k,b,toe,u,e,w=[point(prefix+key)for key in
                              ('UpLeg','Leg','Foot','ToeBase','Arm','ForeArm','Hand')]
            upper,lower=(e-u).normalized(),(w-e).normalized()
            palm=chest @ (-s*X)
            if abs(palm.dot(lower))>.90:
                palm=(palm-upper*.6).normalized()
            p.arm(n,upper,lower,palm,lower,.29)
            thigh,shin=(k-a).normalized(),(b-k).normalized()
            outward=pelvis @ X
            axis=thigh.cross(shin)
            if axis.dot(outward)<0:
                axis=-axis
            axis=outward.lerp(axis.normalized(),step(.09,.45,axis.length)).normalized()
            p.q['thigh_'+n]=align(r.d['thigh_'+n],X,thigh,axis)
            p.q['calf_'+n]=align(r.d['calf_'+n],X,shin,axis)
            foot=align(Z,X,toe-b,axis) @ rot(-20.)
            p.q['foot_'+n]=p.q['ball_'+n]=foot
        return p,forward


@lru_cache(maxsize=4)
def track(name):
    if name=='run_jump':
        return Track(capture(ROOT/'assets/accad/Male2_C19_RunToJumpToWalk.bvh',True),8,35)
    if name=='walk_jump':
        return Track(capture(ROOT/'assets/accad/Male2_B18_WalkToLeapToWalk.bvh',True),63,97)
    if name=='stop':
        return Track(acclaim.capture(ROOT/'assets/cmu/127_05.amc'),36,148)
    if name=='somersault':
        return Track(acclaim.capture(ROOT/'assets/cmu/88_05.amc'),52,104,True)
    raise KeyError(name)


def sole(p):
    return min(p.pos(k+'_'+n).y-h*p.r.s for _,n in SIDES
               for k,h in [('foot',.083),('ball',.027),('ball_leaf',.024)])


def moving_jump(r,name,t):
    part,mirror,gear=MOVING_JUMPS[name]
    cuts=JUMP_CUTS[gear]
    first,last=cuts[part:part+2]
    f=first+t*(last-first)
    raw=track(gear+'_jump')
    p,_=raw.pose(r,f,mirror)
    a,b=cuts[1:3]
    p.hip.x-=(raw.point('Hips',a,mirror).x+raw.point('Hips',b,mirror).x)*.5
    if f<=a or f>=b:
        p.hip.y-=sole(p)
    else:
        # The controller travels horizontally and integrates vertical velocity.
        # Remove only the airborne part of the measured hip displacement.
        begin=raw.pose(r,a,mirror)[0]
        end=raw.pose(r,b,mirror)[0]
        u=(f-a)/(b-a)
        baseline=(1.-u)*begin.hip.y+u*end.hip.y
        mid=raw.pose(r,(a+b)*.5,mirror)[0]
        height=mid.hip.y-.5*(begin.hip.y+end.hip.y)
        p.hip.y-=height*4.*u*(1.-u)+(1.-u)*sole(begin)+u*sole(end)
    return p


def running_backflip(r,g):
    """Bridge the measured braking step into the two-foot takeoff, in order."""
    from locomotion import upright
    brake,acro=track('stop'),track('somersault')
    first=86
    stop,sz=brake.pose(r,min(first+2*g,142))
    sz0=brake.pose(r,first)[1]
    a=max(0.,g-CROSS)
    f=BACK_FIRST+a
    turn,tz=acro.pose(r,f)
    # The 88_05 toe markers reverse abruptly around samples 68 and 88. Bridge only
    # the local ankle rotation between reliable frames, retaining the
    # measured shin trajectory and the complete torso rotation.
    for lo,hi in ((62,75),(83,91)):
        if not lo<f<hi:
            continue
        before,after=ankles(r,lo,hi)
        for _,n in SIDES:
            q=turn.delta('calf_'+n) @ before[n].slerp(after[n],(f-lo)/(hi-lo))
            turn.q['foot_'+n]=turn.q['ball_'+n]=q
    tz0=acro.pose(r,BACK_FIRST)[1]
    # Use the last planted feet as the join anchor.
    stop.hip.x-=brake.point('Hips',first).x
    turn.hip.x-=acro.point('Hips',BACK_FIRST).x
    stop.hip.y-=sole(stop)
    clearance=sole(turn)
    contact=1.-step(PUSH,PUSH+3,g)*(1.-step(LAND-3,LAND,g))
    turn.hip.y-=min(clearance,0.)+max(clearance,0.)*contact
    blend=step(CROSS,CROSS+8,g)
    p=stop.mix(turn,blend)
    p.hip.y-=min(0.,sole(p))
    lead=sz-sz0
    anchor=brake.pose(r,first+2*CROSS)[1]-sz0
    advance=lead*(1.-blend)+(anchor+tz-tz0)*blend
    peak=max(0.,p.hip.y-r.hip_height)*step(PUSH-3,PUSH+3,g)*(1.-step(LAND-3,LAND+2,g))
    p.hip.y-=peak
    if g>END-13:
        p=p.mix(upright(r,0.),step(END-13,END,g))
    p.travel=V((0.,peak,advance))
    return p

@lru_cache(maxsize=6)
def ankles(r,lo,hi):
    out=[]
    for f in (lo,hi):
        p,_=track('somersault').pose(r,f)
        out.append({n:p.delta('calf_'+n).inverted() @ p.delta('foot_'+n) for _,n in SIDES})
    return out
