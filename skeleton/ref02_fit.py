"""Retargeted REF02 constraints. Distances and contact times are in metres / seconds."""
import numpy as np
from contacts import envelope, move_wrist, smooth_twist
from pose import V, X, Y, Z, step, sat, rot
from dragon_motion import dragon, limit_tail
import ref02 as ref


def sample(poses, t):
    f = sat(t)*(len(poses)-1)
    i = min(int(f),len(poses)-2)
    return poses[i].mix(poses[i+1],f-i)


def slide(r):
    """REF02 character.gd keeps one travel clock across 046, 047 and 048."""
    start, hold, recover = [ref.retarget(r,'ref_%03d'%k) for k in (46,47,48)]
    poses=[]
    for i in range(60):
        t=.98*i/59.
        p=sample(start,t/.40)
        if t>.34:
            p=p.mix(sample(hold,(t-.40)/2.),step(.34,.44,t))
        if t>.62:
            p=p.mix(sample(recover,(t-.68)/.30),step(.62,.73,t))
        poses.append(p)
    return poses


def integral(t, start, end):
    """Integral of smoothstep for the original speed envelopes."""
    x=sat((t-start)/(end-start))
    return (end-start)*x**3*(1.-.5*x)+max(0.,t-end)


def travel(r,name,t):
    n=ref.TAKES[name]
    scale=r.body.height/1.68
    cfg=ref.BASE[n]['settings']
    distance=cfg.get('distance',0.)
    if name==ref.COMBO:
        return Z*(distance*(5.1*t-3.95*integral(t,.27,1.))/3.65825)
    if n==65:
        return Z*(distance*scale*(.24*t+.76*step(0.,1.,t)))
    if n==45:
        return Z*(distance*(t-integral(t,.45,.93))/.69)
    if n in (53,54):
        return X*((1 if n==53 else -1)*distance*step(.02,.83,t))
    if n==34:
        heights=[0,0,.02,.12,.26,.41,.58,.75,.91,1,1,1,1,1,.96,.86,.69,.49,.31,.16,.08,.03,0]
        f=22.*t
        j=min(int(f),21)
        return Z*(2.26*t)+Y*(heights[j]+(heights[j+1]-heights[j])*(f-j))*1.025
    if n==42:
        return (Z*(.16*step(.07,.49,t)+.84*step(.46,1.,t))+
                Y*1.55*(.25*step(0.,.47,t)+.75*step(.43,1.,t)))
    if n in (63,64):
        return Z*1.25*step(0.,1.,t)+Y*(1. if n==63 else 1.85)*step(.10,.85,t)
    if n in (56,57,58,59):
        curve=ref.INDEX['roots']['cartwheel' if n in ref.CART else 'aerial']
        f=t*(len(curve)-1)
        j=min(int(f),len(curve)-2)
        value=curve[j]+(curve[j+1]-curve[j])*(f-j)
        if n in ref.CART:
            # Preserve the original plant interval even if the stride changes.
            value+=(distance-curve[-1])*.5*(step(0.,.33,t)+step(.69,1.,t))
            return X*((1 if n==56 else -1)*value*scale)
        flat=X*((1 if n==58 else -1)*value*distance*scale/curve[-1])
    elif n in (43,44,61):
        # Foot-driven approach before the contact phase.
        marks={43:[.55,.36,.15,-.04,-.25,-.29,-.31,-.32],
               44:[0.]*8,61:[.21,.15,.06,.01,-.03,-.07,-.10,-.21]}[n]
        f=min(7.,t*36.)
        j=min(int(f),6)
        approach=(marks[0]-marks[j]+(marks[j]-marks[j+1])*(f-j))*scale
        u=sat((t-cfg['takeoff'])/(cfg['touchdown']-cfg['takeoff']))
        flat=Z*(approach+(-1. if n==44 else 1.)*distance*u)
    elif n==62:
        # Follow the toe that plants on the tread, then carry momentum
        # through the exit. The support plane rises by .50 m in the fit below.
        return Z*(1.56*scale*t)+Y*.50*step(.07,.58,t)
    else:
        return None
    phase=sat((t-cfg['takeoff'])/(cfg['touchdown']-cfg['takeoff']))
    return flat+Y*(4.*cfg['height']*scale*phase*(1.-phase))


def contact_windows(n):
    first,second=('l','r') if n==56 else ('r','l')
    # CMU 90_02 frames 320..544 mapped to 96 intervals at 60 Hz.
    return [(first,29,39,48,56),(second,39,48,58,67)]


def cartwheel(poses,surface,n):
    """Retain the two distinct world-space plants from CMU 90_02.

    A long torso can put the second palm out of reach. Find the highest
    reachable shoulder first. Lower the trunk smoothly, then solve both arms,
    including the free hand as it passes close to the floor.
    """
    from math import sqrt
    goals={}
    lower=np.zeros(len(poses))
    rig=poses[0].r
    for side,start,a,b,end in contact_windows(n):
        key='hand_'+side
        targets=[p.pos(key)+p.travel for p in poses[a:b+1]]
        target=sum(targets,V((0.,0.,0.)))/len(targets)
        reach=rig.seg['upperarm_'+side]+rig.seg['lowerarm_'+side]-.001
        for i in range(start+1,end):
            p=poses[i]
            weight=step(start,a,i)*(1.-step(b,end,i))
            wrist=p.pos(key)
            goal=target-p.travel
            goal.y=wrist.y+.004-float(surface.skin(p)[surface.hands[side],1].min())
            point=wrist.lerp(goal,weight)
            goals[i,side]=point
            delta=p.pos('upperarm_'+side)-point
            drop=delta.y-sqrt(max(.01,reach**2-delta.x**2-delta.z**2))
            lower[i]=max(lower[i],drop)
    for i,d in enumerate(envelope(lower,.012,3)):
        if i<26 or i>70:
            continue
        p=poses[i]
        p.hip.y-=float(d)
        v=surface.skin(p)
        for side in 'lr':
            wrist=p.pos('hand_'+side)
            target=goals.get((i,side),wrist.copy())
            target.y=max(target.y,wrist.y+.004-float(v[surface.hands[side],1].min()))
            if (target-wrist).length>.00001:
                move_wrist(p,side,target)


def wall_contacts(r,n,poses,surface):
    """Bring the active extremity to the panel without changing the gesture.

    Sample the skinned contact, not an elbow or the centre of a shoe.  The
    root path is still the actor's. The free dragon branches are solved in
    world space by the same panel constraints as on the main course.
    """
    if n not in (*range(35,42),49,50,51,52):
        return
    on_side=n>=49
    axis=0 if on_side else 2
    sign=-1. if n in (50,52) else 1.
    gap=(.835 if on_side else .412)*r.body.height/1.68
    solids=~np.isin(surface.part,['Tail','Wings','Hair'])
    shifts=[]
    for i,p in enumerate(poses):
        reach=float(np.max(sign*surface.skin(p)[solids,axis]))
        delta=reach-gap+.004
        weight=1.
        t=i/(len(poses)-1)
        if n==36:
            weight=step(.06,.25,t)
        if n==37:
            weight=1.-step(.48,.75,t)
        if n in (51,52):
            weight=1.-step(.02,.20,t)
        shifts.append(max(0.,delta)+min(0.,delta)*weight)
    if n in (36,37,51,52):
        amounts=envelope(shifts,.026,2)
    else:
        period=len(poses)-1
        amounts=list(envelope(shifts[:-1]*3,.026,2)[period:2*period])
        amounts.append(amounts[0])
    for p,d in zip(poses,amounts):
        p.hip[axis]-=sign*float(d)


def fit_step(r,poses,surface):
    """The donor's StepUp includes a pelvic lift. Solve the base height
    against *two* planes instead of adding another 50 cm to that lift.
    The lower shoe stays outside the riser until the swing has cleared it.
    """
    face=.51*r.body.height/1.68
    riser=poses[-1].travel.y
    def required(p):
        v=surface.skin(p)
        above=v[:,2]+p.travel.z>face-.016
        floor=.005-float(v[:,1].min())
        return max(floor,.005+riser-float(v[above,1].min())) if above.any() else floor
    lift=[required(p) for p in poses]
    # The original trailing leg extends during the toe-off. Smooth hip
    # height in world space, preserving contacts where the shoe is planted.
    hip=envelope([p.hip.y+h for p,h in zip(poses,lift)],.038,2)
    for p,height in zip(poses,hip):
        p.hip.y=float(height)-p.travel.y
        if r.body.winged:
            limit_tail(p)
        p.hip.y+=max(0.,required(p)-p.travel.y)


def fit_branches(r,name,poses,surface):
    """Clear support limbs with the secondary chain, preserving the take.

    Pitch/yaw knots are measured clearance directions for the first free
    21 cm of the dragon tail. Times are fractions of the imported take.
    Near the floor the thicker base can bear weight while the tip trails.
    """
    from dragon import TAIL,extension_motion
    profiles={
        'ref_slide':[(0,-20,-32),(.08,-7,-18),(.14,-5,1),(.176,-15,12),
                     (.21,-18,13),(.26,-6,10),(.66,-6,10),(.73,-10,9),
                     (.79,-5,-4),(.87,-3,-12),(1,-5,-30)],
        'ref_065':[(0,-4,-33),(.066,27,-7),(.13,44,24),(.165,56,24),
                   (.226,72,2),(.30,74,-38),(.38,71,-101),(.46,36,-120),
                   (.52,3,-118),(.573,-23,-97),(.60,-24,-82),
                   (.635,-10,-57),(.69,1,-32),(.78,3,-18),(.90,0,-19),(1,-11,-30)],
        'ref_045':[(0,-17,-29),(.13,7,-21),(.235,41,13),(.29,63,70),(.355,55,136),
                   (.421,19,156),(.46,1,172),(.50,-21,206),(.535,-29,268),
                   (.585,-14,330),(.63,1,355),(.735,6,344),(1,-18,328)],
        'ref_059':[(0,-20,-32),(.036,-9,25),(.074,-5,17),(.15,10,-47),(.23,17,-60)],
        'ref_051':[(0,19,4),(.11,22,-11),(.21,8,-17),(.36,-7,-27)],
        'ref_052':[(0,19,4),(.11,22,-11),(.21,8,-17),(.36,-7,-27)],
    }
    if name=='ref_050':
        # The returning left heel passes the fourth tail segment mid-stride.
        # Turn the whole chain together and preserve the cyclic seam.
        for i,p in enumerate(poses):
            t=i/(len(poses)-1)
            angle=5.5*step(.29,.425,t)*(1.-step(.64,.78,t))
            for k in TAIL:
                p.q[k]=rot(y=angle) @ p.delta(k)
        return
    if name not in profiles:
        return
    knots,pitch,yaw=np.array(profiles[name]).T
    heights=[]
    for i,p in enumerate(poses):
        t=i/(len(poses)-1)
        mix=1. if knots[-1]==1. else 1.-step(knots[-1]-.08,knots[-1],t)
        if mix>0.:
            layer=extension_motion(r,"Idle",t,.32)
            for j,k in enumerate(TAIL):
                # Follow the root with progressively increasing lag. Only
                # distal joints keep the full secondary curl from the donor.
                time=max(0.,t-.005*j)
                lift=float(np.interp(time,knots,pitch))
                turn=float(np.interp(time,knots,yaw))
                if name in ('ref_slide','ref_065','ref_045'):
                    lift=lift*(1.-.095*j) if lift>0. else lift*max(0.,1.-.82*j)
                    turn-=16.*step(2.,6.,j)
                # Carry a single continuous local curl across the inversion.
                # Mixing two absolute orientations near 180° flips the tip.
                curl=rot(lift,turn)
                target=curl.slerp(layer[k] @ curl,step(2.,6.,j))
                p.q[k]=target if mix==1. else p.delta(k).slerp(target,mix)
        root=p.pos(TAIL[0])
        lower=root.y+(p.delta(TAIL[0])@r.d[TAIL[0]]).y
        heights.append(max(0.,.125-lower))
    for p,lift in zip(poses,envelope(heights,.021,2)):
        p.hip.y+=float(lift)
        limit_tail(p)
    # Check the tips of the sculpted ridges as well as the joint centre.
    floor=[max(0.,.004-float(surface.skin(p)[:,1].min())-getattr(p,'travel',Y*0).y) for p in poses]
    for p,lift in zip(poses,envelope(floor,.018,2)):
        p.hip.y+=float(lift)


def fit(r,name,poses,surface):
    n=ref.TAKES[name]
    wall_contacts(r,n,poses,surface)
    if n==62:
        fit_step(r,poses,surface)
        return
    has_path=hasattr(poses[0],'travel')
    grounded=n in (*range(1,10),12,13,14,15,16,19,*range(20,34),46,47,48,55,56,57,65)
    # The raw source uses a different hand thickness, shoulder span and hip
    # height. Fit to actual mesh vertices, not just the closest ankle joint.
    corrections=[]
    for i,p in enumerate(poses):
        t=i/(len(poses)-1)
        low=float(surface.skin(p)[:,1].min())+(p.travel.y if has_path else 0.)
        correction=.004-low
        contact=grounded
        if n in ref.FLIPS and name not in ref.SAMPLES:
            spec=ref.BASE[n]['settings']
            contact=t<=spec['takeoff'] or t>=spec['touchdown']
        if n in (45,65):
            contact=not (.18<t<.56)
        if n in (42,62,63,64):
            target=poses[-1].travel.y
            correction=max(correction, .004+target-low if i==len(poses)-1 else 0.)
        corrections.append(correction if contact else max(0.,correction))
    if name in ref.LOOPS:
        period=len(poses)-1
        heights=envelope(corrections[:-1]*3,.020,2)[period:period*2].tolist()
        heights.append(heights[0])
    else:
        heights=envelope(corrections,.026,2)
    for p,d in zip(poses,heights):
        p.hip.y+=float(d)
    if n in ref.CART:
        cartwheel(poses,surface,n)
    if r.body.winged:
        for p in poses:
            limit_tail(p)
        fit_branches(r,name,poses,surface)
    if n in ref.CART:
        # The wrist solve can slightly change a finger's lowest point.
        for p in poses:
            p.hip.y+=max(0.,.002-float(surface.skin(p)[:,1].min()))


def sequence(r,name,surface):
    n=ref.TAKES[name]
    if name in ref.SAMPLES:
        poses=ref.raw_sample(r,name)
    else:
        poses=slide(r) if name==ref.COMBO else ref.retarget(r,name)
    for i,p in enumerate(poses):
        t=i/(len(poses)-1)
        displacement=None if name in ref.SAMPLES else travel(r,name,t)
        if displacement is not None:
            p.travel=displacement
        if not r.body.winged:
            continue
        trait='idle'
        if 2<=n<=9:
            trait='walk'
        elif n in (10,11,12,49,50,60):
            trait='run'
        elif n in (17,18,19,51,52):
            trait={17:'jump_start',19:'jump_land'}.get(n,'jump_air')
        elif 20<=n<=26:
            trait='crouch_idle' if n<=22 else 'crouch_walk'
        elif 27<=n<=33:
            trait='crawl'
        elif n in (43,44,61):
            trait='backflip' if n==44 else 'frontflip'
        elif n in (45,65):
            trait='roll'
        elif n in (46,47,48):
            trait='crouch_idle'
        elif n in (56,57,58,59):
            trait='sideflip'
        elif n in (34,42,62,63,64):
            trait='wall'
        dragon(p,trait,t)
        if n in (32,33):
            # Return from the prone fold to the standing curl over the
            # actual press-up. Reaching idle in a single blend clips a spar.
            upright=(1.-step(.15,.48,t)) if n==32 else step(.48,.84,t)
            if upright>0.:
                crouched={k:p.delta(k) for k in p.r.parent if k.startswith(('wing_','tail_'))}
                dragon(p,'idle',t)
                for k,prior in crouched.items():
                    p.q[k]=prior.slerp(p.delta(k),upright)
        if 2<=n<=9:
            # REF02's backward diagonals counter-rotate the chest. Carry
            # the wing spars outside the tail through a crossed stride.
            spine=p.delta('spine_03')
            for side,letter in ((1,'l'),(-1,'r')):
                flare=spine @ rot(0.,-side*10.,side*14.) @ spine.inverted()
                for k in p.r.parent:
                    if k.startswith('wing_') and k.endswith('_'+letter):
                        p.q[k]=flare @ p.delta(k)
        if n in (45,65):
            # Carry the tail over the free shoulder rather than turning
            # the body on its tip. Reuse the CMU roll's measured support.
            from dragon_motion import roll_clearance
            roll_clearance(p,18.+t*221.,239.)
        if n in (45,46,47,48,65):
            # Shoulders rotate towards the floor in a slide. Fold the extra
            # branches independently instead of balancing on a wing tip.
            if n in (45,65):
                fold=step(.07,.30,t)*(1.-step(.66,.90,t))
            elif name==ref.COMBO:
                fold=step(.015,.14,t)*(1.-step(.74,.97,t))
            else:
                fold={46:step(.04,.32,t),47:1.,48:1.-step(.06,.86,t)}[n]
            for k in p.r.parent:
                if k.startswith('wing_'):
                    sign=1 if k.endswith('_l') else -1
                    p.q[k]=p.delta(k).slerp(rot(0.,sign*19.,sign*59.),fold)
    if name not in ref.LOOPS:
        # CMU's 90_08 ankle has a single-frame roll discontinuity. Avoid
        # filtering the high but intentional knee speed of the slide.
        families=('hand','thumb','index','middle','ring','pinky','tail','wing','lowerarm','upperarm')
        if n in (*ref.CART,*ref.FLIPS):
            families+=('thigh','calf','foot','ball')
        smooth_twist(poses,24.,families)
    if surface is not None:
        fit(r,name,poses,surface)
    if name in ref.LOOPS:
        poses[-1]=poses[0]
    return poses
