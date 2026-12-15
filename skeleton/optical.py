"""Map optical captures to a common Y-up set of anatomical points.

Each take retains measured arm, trunk, knee and ankle timing. A contact
constraint is applied only to the stance part of each step.
"""
from math import atan2, degrees, sqrt
from functools import lru_cache
import numpy as np
from body import ROOT
from pose import X,Y,V,Pose,rot,align,step,SIDES
from capture import capture

# Per-source neutral offsets (m, degrees) for marker conventions and balance:
# hip drop/longitudinal offset, foot spacing, foot roll at rest, stance anchor.
# These offsets calibrate different rigs; phase and joint motion come from data.
FITS={
    'parkour_run': (.088,-.088,.088,0.,.277),
    'run':         (.066,-.052,.086,25.,.183),
    'walk':        (.045,-.038,.083,22.,.355),
    'crouch_walk': (.201,-.129,.085,9.,.355),
}
MIRROR=np.array([-1.,1.,1.])


def normalize(raw,first,last):
    """Cut one period and align its measured heading without straightening sway."""
    v=raw['Hips'][last]-raw['Hips'][first]
    v[1]=0.
    length=np.linalg.norm(v)
    z=v/length
    axes=np.array([np.cross([0,1,0],z),[0,1,0],z])
    local={k:(a[first:last+1]-raw['Hips'][first]) @ axes.T for k,a in raw.items()}
    u=np.linspace(0,1,last-first+1)[:,None]
    source={}
    for k,a in local.items():
        # Blend across the recording seam. The feet are corrected below.
        arr=a-u*(a[-1]-a[0])
        source[k]=arr[:-1]
    hip=source['Hips']
    center=hip.mean(0)
    for k in source:
        source[k]-=center
    return source,length


class Cycle:
    def __init__(self,raw,first,last,hz):
        self.points,self.length=normalize(raw,first,last)
        self.period=(last-first)/hz
        self.count=last-first
        def span(k,j):
            return np.linalg.norm(raw[k]-raw[j],axis=1).mean()
        self.leg=span('LeftUpLeg','LeftLeg')+span('LeftLeg','LeftFoot')

    def interp(self,name,t):
        rows=self.points[name]
        f=(t%1.)*self.count
        j=int(f)
        u=f-j
        a,b,c,d=[rows[(j+i)%self.count] for i in (-1,0,1,2)]
        return b+.5*u*(c-a+u*(2*a-5*b+4*c-d+u*(3*b-3*c+d-a)))

    def get(self,name,t):
        other=name
        if name.startswith('Left'):
            other='Right'+name[4:]
        elif name.startswith('Right'):
            other='Left'+name[5:]
        # Average contralateral samples to retain the performer's motion but
        # remove tracking bias and wandering over a repeating game cycle.
        return V((self.interp(name,t)+MIRROR*self.interp(other,t+.5))*.5)


def parkour_stride():
    """A complete loading cycle before the one-hand vault, at 60 Hz."""
    from parkour import recording
    points,_=recording('box-vault-high-wide-119')
    raw={'Hips':np.asarray(points['pelvis']),'Neck':np.asarray(points['torso']),
         'Head':np.asarray(points['head'])}
    first,last=255,299
    axis=raw['Hips'][last]-raw['Hips'][first]
    axis[1]=0.
    axis/=np.linalg.norm(axis)
    for side in ('Left','Right'):
        for tag,joint in [('UpLeg','thigh'),('Leg','shin'),('Foot','foot'),
                          ('Arm','upper_arm'),('ForeArm','lower_arm'),('Hand','hand')]:
            raw[side+tag]=np.asarray(points[side.lower()+'_'+joint])
        # PARC ends at the ankle. Infer the toe direction from shin swing
        # and ankle height, then lock it to the game rig's metatarsal.
        foot=raw[side+'Foot']
        shank=raw[side+'Leg']-foot
        air=np.clip((foot[:,1]-.123)/.155,0.,1.)
        angle=np.arctan2(shank@axis,shank[:,1])
        tilt=np.clip((angle+.32)*air,0.,1.78)
        raw[side+'ToeBase']=foot+.144*(np.cos(tilt)[:,None]*axis-
                                         np.sin(tilt)[:,None]*np.array([0.,1.,0.]))
    return Cycle(raw,first,last,60)


@lru_cache(maxsize=None)
def take(name):
    if name=='parkour_run':
        return parkour_stride()
    if name=='run':
        return Cycle(capture(ROOT/'assets/accad/Female1_C03_Run.bvh'),7,29,30)
    if name=='walk':
        return Cycle(capture(ROOT/'assets/accad/Male2_B3_Walk.bvh'),72,195,120)
    if name=='crouch_walk':
        from acclaim import capture as cmu
        return Cycle(cmu(ROOT/'assets/cmu/136_09.amc'),582,737,120)
    raise KeyError(name)


def posture(p,get):
    hips = get('LeftUpLeg')-get('RightUpLeg')
    across = get('LeftArm')-get('RightArm')
    vertical = get('Neck')-get('Hips')
    chest = align(X,Y,across,vertical)
    pelvis = align(X,Y,hips,Y)
    head = align(Y,X,get('Head')-get('Neck'),across)
    # Neck/head marker direction is oblique in a neutral performer. The
    # global forward is retained, with a smaller cervical bend for the game rig.
    p.spine(pelvis,chest,rot().slerp(head,.33))
    for s,n in SIDES:
        group='Left' if s>0 else 'Right'
        a,b,c=[get(group+k) for k in ('Arm','ForeArm','Hand')]
        u,v=(b-a).normalized(),(c-b).normalized()
        palm=chest @ (-s*X)
        p.arm(n,u,v,palm,v,.37)


def moving(r,t,name):
    from locomotion import GAITS,foot_target,legs
    rec=take(name)
    duration,speed,duty=GAITS[name]
    stride=duration*speed
    ratio=(r.seg['thigh_l']+r.seg['calf_l'])/rec.leg
    p=Pose(r)
    h=rec.get('Hips',t)
    dip,rear,spacing,flat_bias,plant=FITS[name]
    p.hip=V((h.x*ratio*(.68 if name in ('run','parkour_run') else 1.),
             r.hip_height+ratio*(h.y-dip),rear*r.s+h.z*.55))
    posture(p,lambda k:rec.get(k,t))
    goals,lock={},set()
    limbs={}
    heights=[]
    for s,n in SIDES:
        f=(t+(0. if s==1 else .5))%1.
        a,k,b,toe=(rec.get('Left'+j,f) for j in ('UpLeg','Leg','Foot','ToeBase'))
        def mirror(d):
            return V((s*d.x,d.y,d.z))
        upper=mirror(k-a).normalized()*r.seg['thigh_'+n]
        lower=mirror(b-k).normalized()*r.seg['calf_'+n]
        limb=upper+lower
        # Capture the actual knee plane. Near full extension the cross product
        # is poorly conditioned, so converge to the anatomical forward plane.
        axis=upper.normalized().cross(lower.normalized())
        if axis.x<0.:
            axis=-axis
        axis=X.lerp(axis.normalized(),step(.13,.42,axis.length)).normalized()
        flat=degrees(atan2((b-toe).y,(toe-b).z))
        tilt=max(-20.,min(108.,flat-flat_bias))
        interval=f if f<(1.+duty)*.5 else f-1.
        weight=step(-.118,0.,interval)*(1.-step(duty,duty+.13,interval))
        # Keep the centre of pressure under the heel, then the ball. Remove
        # residual marker roll around neutral before locking the support.
        heel=tilt*step(0.,6.,abs(tilt))
        if name in ('run','parkour_run'):
            heel=max(0.,heel)
        pivot=plant-stride*interval
        planted=foot_target(r,n,s*spacing*r.s,pivot,0.,heel,s*4)
        hip=p.pos('thigh_'+n)
        delta=planted[0]-hip
        level=planted[0].y+sqrt(max(.01,limb.length_squared-delta.x**2-delta.z**2))
        levels=level+p.hip.y-hip.y
        influence=step(-.08,.05,interval)*(1.-step(duty-.04,duty+.07,interval))
        heights.append((influence,levels))
        limbs[n]=(limb,axis,weight,rot(tilt,s*4),planted,heel)
    # Let each supporting leg carry the measured flexion through contact.
    # The swing leg contributes no load. Blend the double-support transfer.
    total=sum(w for w,y in heights)
    if total>1e-6:
        fit=sum(w*y for w,y in heights)/total
        p.hip.y+=(fit-p.hip.y)*min(1.,total)
    for s,n in SIDES:
        limb,axis,weight,pitch,planted,heel=limbs[n]
        hip=p.pos('thigh_'+n)
        ankle=(hip+limb).lerp(planted[0],weight)
        foot=pitch.slerp(planted[1],weight)
        toe_angle=pitch.slerp(planted[2],weight)
        ball=foot @ r.d['foot_'+n]
        tip=ball+toe_angle @ r.d['ball_'+n]
        floor=max(.081*r.s,.026*r.s-ball.y,.024*r.s-tip.y)
        if weight<.99999:
            # No knee lock in flight. Limit projected reach when blending into
            # a contact that would otherwise straighten the returning leg.
            distance=(ankle-hip).length
            target=limb.length+(distance-limb.length)*weight**4
            if distance>target:
                ankle=hip+(ankle-hip).normalized()*target
            ankle.y=max(ankle.y,floor)
        else:
            lock.add(n)
        pole=(ankle-hip).cross(axis).normalized()
        goals[n]=(ankle,foot,toe_angle,pole)
    legs(p,goals,lock)
    for n in lock:
        if limbs[n][-1]<0:
            # The heel, not the ball, is planted before the shoe rolls flat.
            del p.contacts['sole_'+n]
            p.contacts['heel_'+n]=p.pos('foot_'+n)+p.delta('foot_'+n) @ V((0.,-r.p['foot_'+n].y,-.044*r.s))
    return p
