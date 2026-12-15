"""Adapt the shoulder roll in CMU 127_23 to different segment lengths."""
from math import sqrt, radians, asin
import numpy as np
from pose import V,X,Y,Z,Q,step,solve
from contacts import place_hands,move_wrist,floor_fit,envelope,smooth_twist

PLANT = (42,49)
AFTER_IMPACT = 7  # 60 Hz ticks from front-flip foot contact to weight transfer
LEAD = 6          # added in front of the moving dive roll

def fit(poses,first,surface):
    """Anchor the left palm, then settle the recorded right-shoulder roll."""
    # All windows refer to the moving take, on a 60 Hz clock.
    offset=(first-2)//2
    at=lambda i:poses[i-offset]
    a,b=PLANT
    trial=at(45)
    hand='hand_l'
    pivot='upperarm_l'
    reach=trial.r.seg[pivot]+trial.r.seg['lowerarm_l']
    anchor=trial.pos(hand)+trial.travel
    shoulders=[at(i).pos(pivot)+at(i).travel for i in range(a,b+1)]
    anchor=anchor.lerp(V(np.mean(shoulders,axis=0)),.64)
    fingers=(Z+.27*X).normalized()
    test=trial.mix(trial,0.)
    test.hand('l',fingers,-Y,.012)
    anchor.y=test.pos(hand).y-float(surface.skin(test)[surface.hands['l'],1].min())+.004
    free=~(surface.arms&np.char.endswith(surface.joint,'_l'))
    lo,hi=30,92
    if trial.r.body.winged:
        # A human capture has no horns. Tuck towards the free shoulder only
        # as much as needed for the horn tips to clear the receiving arm.
        idx=np.flatnonzero(surface.part=='Horns')
        axes=[]
        angles=[]
        for i in range(34,66):
            p=at(i)
            skin=surface.skin(p)
            tip=V(skin[idx[np.argmin(skin[idx,1])]])
            gap=max(0.,min(.15,float(skin[free&(surface.part=='Mannequin'),1].min()))+.02-tip.y)
            v=tip-p.pos('neck_01')
            angle=asin(min(1.,(v.y+gap)/v.length))-asin(v.y/v.length)
            angles.append(min(radians(21),angle))
            axes.append(v.cross(Y).normalized())
        for i,angle in enumerate(envelope(angles,radians(3.8),4)):
            if angle<.00001:
                continue
            p=at(i+34)
            turn=Q(axes[i],angle)
            for key in ['head','neck_01']:
                p.q[key]=turn @ p.delta(key)
    clearance=np.zeros(len(poses))
    # Ground the shoulder, back and hips in sequence. Exclude only the
    # left arm while it is being solved against the floor below.
    for i in range(lo,hi+1):
        p=at(i)
        s=surface.skin(p)
        clearance[i-offset]=float((s[free,1] if i<52 else s[:,1]).min())-.004
    drop=clearance.copy()
    for i in range(lo,hi+1):
        p=at(i)
        v=p.pos(pivot)+p.travel-anchor
        required=max(0.,v.y-sqrt(max(.0,(reach-.018)**2-v.x**2-v.z**2)))
        catch=step(33,41,i)
        transfer=step(45,52,i)
        y=max(0.,clearance[i-offset])
        drop[i-offset]=min(y,required*catch*(1-transfer)+y*transfer)*(1.-step(78,90,i))
    # Ease into shoulder loading without pulling any vertex below the plane.
    soft=drop.copy()
    for _ in range(3):
        soft=np.convolve(soft,[.25,.5,.25],'same')
    for i in range(lo,hi+1):
        p=at(i)
        blend=step(32,a-1,i)*(1.-step(b+1,61,i))
        p.hip.y-=min(clearance[i-offset],soft[i-offset])
        # Stabilise the receiving palm. The trailing arm stays tucked.
        tgt=anchor-p.travel
        place_hands(p,{'l':tgt},blend,elbow=-Z-.75*X,fingers=fingers)
    smooth_twist(poses,30.)
    floor_fit(poses,surface)
    for i in range(a-2,b+3):
        p=at(i)
        amount=step(a-3,a,i)*(1.-step(b,b+3,i))
        tgt=anchor-p.travel
        gap=float(surface.skin(p)[surface.hands['l'],1].min())
        tgt.y=p.pos(hand).y+.004-gap
        move_wrist(p,'l',p.pos(hand).lerp(tgt,amount))
        if a<=i<=b:
            p.contacts['palm_l']=p.pos(hand)+p.travel
    floor_fit(poses,surface)

def from_flip(r,surface,rolling):
    """Transfer the impact of Parkour 148 into the CMU dive roll.

    Both versions of the front flip have the same final 44 source ticks.
    Keep the final knee compression. Keep the right forefoot in place as
    the left foot lifts and steps across, then follow CMU 127_23 directly.
    """
    import parkour
    from performance import sequence
    from rig import PARENTS
    name='run_frontflip'
    ticks=round(60*parkour.duration(name))
    length,_,landing=parkour.timing(name)
    flip=sequence(r,name,ticks+1,surface)[ticks-(length-landing):]
    feet={n:np.flatnonzero(np.isin(surface.joint,['foot_'+n,'ball_'+n,'ball_leaf_'+n])) for n in 'lr'}
    entry=AFTER_IMPACT
    hold=LEAD
    finish=19
    count=hold+len(rolling)
    poses=[]
    toe=flip[entry].pos('ball_r')
    heel=flip[entry].pos('foot_l')
    for i in range(count):
        f=i-hold
        incoming=rolling[max(0,f)]
        if i<finish:
            a=flip[entry+i]
            mix=step(2,finish,i)
            p=a.mix(incoming,mix)
            for k in r.parent:
                if k not in PARENTS:
                    p.q[k]=a.delta(k).slerp(incoming.delta(k),mix)
            p.hip.z=0.
            correction=toe-p.pos('ball_r')
            p.travel=Z*max(poses[-1].travel.z if poses else 0.,correction.z)
            p.hip.x+=correction.x
            shift=correction-incoming.travel
            # Keep real insole height while shifting weight to the right.
            skin=surface.skin(p)
            p.hip.y+=(.003-float(skin[feet['r'],1].min()))*step(0,3,i)
            for k in ('foot_l','ball_l'):
                p.q[k]=flip[entry].delta(k).slerp(p.delta(k),step(4,13,i))
            # Preserve the source knee pole and both anatomical lengths.
            fwd=step(5,13,i)
            ankle=p.pos('foot_l')
            facing=(heel-p.travel).lerp(ankle,fwd)
            source=float(surface.skin(incoming)[feet['l'],1].min())
            height=.003+(source-.003)*step(3,11,i)
            facing.y=ankle.y+(height-float(surface.skin(p)[feet['l'],1].min()))*step(0,2,i)*(1.-step(10,finish,i))
            thigh=p.pos('thigh_l')
            pole=p.pos('calf_l')-thigh
            knee,tip,_=solve(thigh,facing,r.seg['thigh_l'],r.seg['calf_l'],pole)
            p.q['thigh_l']=pole.rotation_difference(knee-thigh) @ p.delta('thigh_l')
            p.q['calf_l']=(ankle-thigh-pole).rotation_difference(tip-knee) @ p.delta('calf_l')
            if 2<=i<=14:
                contact=p.pos('ball_r')+p.travel
                contact.y=0.
                p.contacts['plant_r']=contact
            if i<5:
                contact=p.pos('ball_l')+p.travel
                contact.y=0.
                p.contacts['plant_l']=contact
        else:
            # Undo the lateral offset during the short aerial interval,
            # before the receiving palm is planted.
            p=incoming
            p.hip.x+=shift.x*(1.-step(hold+29,hold+42,i))
            p.travel+=Z*shift.z
            if 'palm_l' in p.contacts:
                p.contacts['palm_l']=p.pos('hand_l')+p.travel
        poses.append(p)
    floor_fit(poses,surface)
    return poses
