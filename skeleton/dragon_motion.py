"""Orient donated wing and tail tracks for a humanoid with extra bones.

The human performance drives the trunk and pelvis. These adjustments only
affect the two branches of the Fire Dragon and the seven Eastern Dragon
segments. All rotation offsets are in degrees. Positions are in metres.
"""
from math import sin,cos,sqrt
from pose import V,Q,Y,TAU,SIDES,key,rot,step
from dragon import TAIL,extension_motion
from locomotion import GAITS
from leap import JUMPS
import athletic
import directional
import ground_skills
import parkour
import roundoff
import tricking


def dragon(p,name,t):
    a = TAU*t
    if name in JUMPS:
        a = (JUMPS.index(name)+t)*TAU/3
    if name in athletic.MOVING_JUMPS:
        a=(athletic.MOVING_JUMPS[name][0]+t)*TAU/3.
    jump_open = (1-cos(a))*.5 if name in JUMPS or name in athletic.MOVING_JUMPS else 0.
    move = name in GAITS or name in directional.CYCLES
    crawl_pose = name in ('crawl','crawl_back')
    crouch = name.startswith('crouch')
    turning = name in ground_skills.ROLLS or name in parkour.SKILLS
    turn = step(0.,.20,t)*(1.-step(.72,1.,t)) if turning else 0.
    if name in tricking.TAKES:
        take=tricking.TAKES[name]
        frame=take.first+(take.last-take.first)*t
        turn=step(take.launch-14,take.launch+5,frame)*(1.-step(take.land-6,take.land+17,frame))
        turning=True
    if name in roundoff.FIRST:
        frame=roundoff.FIRST[name]+(roundoff.LAST-roundoff.FIRST[name])*t
        turn=max(step(232,270,frame)*(1.-step(296,309,frame)),
                 step(308,329,frame)*(1.-step(346,380,frame)))
        turning=True
    spine,hip = p.delta('spine_03'),p.delta('pelvis')
    donor='Fly' if name in JUMPS or name in athletic.MOVING_JUMPS else 'Walk' if move else 'Idle'
    # The flight gesture only opens on the airborne section. The leading
    # and trailing frames both use the exact neutral extension pose.
    accent=.50*jump_open if donor=='Fly' else (.54 if crawl_pose or turning else 1.)
    layer=extension_motion(p.r,donor,a/TAU,accent)
    gear=athletic.MOVING_JUMPS[name][2] if name in athletic.MOVING_JUMPS else name
    # Let the membrane open above the moving tail base. Use the same
    # adjustment on the whole wing so the donor finger poses survive.
    flare=turn
    if name=='run_vault':
        flare=step(.06,.36,t)*(1.-step(.77,1.,t))
    elif gear=='run':
        flare=.49
    for s,n in SIDES:
        lift=rot(0.,-s*19.*flare,s*(12.+25.*flare))
        fold = 55 if crawl_pose else 33 if crouch else 16+39*turn
        for k in p.r.parent:
            if k.startswith('wing_') and k.endswith('_'+n):
                reach = min(1.,(abs(p.r.p[k].x)-.075)*2.)
                p.q[k] = spine @ lift @ rot(0,s*fold*(1.-reach*.34),
                                         s*jump_open*22.) @ layer[k]
    for i,k in enumerate(TAIL):
        f = i/6.
        # Reorient the donor's long spine into a single outward curve.
        # When viewed from behind the tip must clear the thicker shaft.
        yaw = (-32.,-48.,-49.,-24.,-33.,-54.,-65.)[i]*(.53 if move else 1.)
        rest = (-20.,-43.,-64.,-59.,-34.,8.,52.)[i]
        if turning:
            folded = (-24.,-43.,-56.,-48.,-24.,4.,28.)[i]
            rest += (folded-rest)*turn
        # The tail must leave the body behind the stride, above the late
        # swing heel. Keep the walk layer on the tip. Use the same carry for
        # the matching leg in a running takeoff and landing.
        if gear=='run':
            yaw=(5.,4.,-1.,-11.,-23.,-32.,-39.)[i]
            rest=(22.,10.,-9.,-27.,-35.,-20.,17.)[i]
        elif gear in ('walk','walk_back'):
            yaw=(-1.,-8.,-18.,-26.,-34.,-44.,-52.)[i]
            rest=(6.,-14.,-40.,-49.,-33.,5.,41.)[i]
        elif crawl_pose:
            yaw = (-18.,-43.,-62.,-58.,-30.,7.,35.)[i]
            rest = (38.,17.,2.,-6.,-7.,-5.,0.)[i]+3*sin(a-f*4)
        elif crouch:
            rest += 16.
            if move:
                yaw *= .38
                rest += 6.*(1.-f)
        if name in ('lower','wall'):
            clear=step(.13,.45,t)*(1.-step(.68,.94,t))
            rest+=12.*clear*(1.-f)
            yaw+=6.*clear*(1.-f)
        if name in athletic.MOVING_JUMPS and gear=='run':
            part,mirror,_=athletic.MOVING_JUMPS[name]
            # The opposing hand sweeps behind the hips on the push-off.
            yaw+=(-22. if mirror else 11.)*(1.-step(.20,1.,part+t))*(1.-f)
        if name=='run_roundoff_backflip':
            rest+=8.*(1.-step(0.,.07,t))
            yaw+=13.*(1.-step(0.,.07,t))
        # A rotating human carries no tail markers. Follow the actual pelvis,
        # tucking the distal part towards the dorsal side during rotation.
        q = rot(rest+8*jump_open+(27.+50.*f)*turn,yaw*(1.-turn)-19.*turn,0.)
        if name in roundoff.FIRST:
            # Match the exact idle before and after the half-turn.
            alignment=Q() if frame<290 else rot(y=180.)
            carry=step(roundoff.FIRST[name],roundoff.FIRST[name]+10,frame)*(1.-step(383,roundoff.LAST,frame))
            q=alignment.slerp(hip,carry) @ q
        elif turning:
            q = hip @ rot(-3.*(1.-turn)) @ q
        p.q[k] = layer[k] @ q
    limit_tail(p)


def limit_tail(p):
    """Project each segment above the floor in world space, preserving length."""
    joint = p.pos('tail_1')
    if hasattr(p,'travel'):
        joint += p.travel
    for i,k in enumerate(TAIL):
        d = p.delta(k) @ p.r.d[k]
        floor = (.119-.011*i)*p.r.s
        if joint.y + d.y < floor:
            height = min(floor-joint.y,d.length*.998)
            side = V((d.x,0.,d.z))
            if side.length<1e-5:
                side = V((.2,0.,-1.))
            fixed = side.normalized()*sqrt(max(0.,d.length_squared-height*height))+Y*height
            p.q[k] = d.rotation_difference(fixed) @ p.delta(k)
            d = fixed
        joint += d


def roll_clearance(p,frame,last):
    """Swing past the shoulder during CMU 127_23 in its 120 Hz source clock."""
    support=step(72,105,frame)*(1.-step(147,185,frame))
    if support:
        for k in p.r.parent:
            if k.startswith('wing_'):
                sign=1 if k.endswith('_l') else -1
                p.q[k]=p.delta(k).slerp(rot(0,sign*19,sign*59),support)
    sweep=step(18,45,frame)*(1.-step(214,last,frame))
    if not sweep:
        return
    for i,k in enumerate(TAIL):
        # Follow the rotating pelvis over the free shoulder.
        # A slight phase lag keeps the tip behind the sacrum.
        phase=(frame-20.)*.5-1.3*i
        lift=key(phase,(0.,-18.),(9.,2.,3.8),(23.,58.),(34.,56.),
                 (43.,39.,-3.9),(51.,6.,-2.),(55.,-11.),(59.,-11.),(65.,3.),(92.,5.),(110.,-12.))
        yaw=key(phase,(0.,-32.),(18.,-24.,2.4),(30.,36.,6.),(43.,102.),
                (54.,106.),(56.,105.,-3.),(59.,64.,-11.),(65.,28.,-3.),(73.,6.),(94.,6.),(112.,-5.))
        lift=lift*(1.-.063*i) if lift>=0. else lift*max(0.,1.-.95*i)
        # Let the lighter end trail instead of acting like a rigid lever.
        curl=step(2.,6.,i)
        lift-=52.*curl*step(6.,22.,phase)*(1.-step(35.,47.,phase))
        lift+=23.*curl*step(60.,76.,phase)
        yaw-=24.*curl*step(59.,81.,phase)
        p.q[k]=p.delta(k).slerp(rot(lift,yaw),sweep)
