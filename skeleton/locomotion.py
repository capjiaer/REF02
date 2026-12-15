"""Contact-driven locomotion and jumps. Gait clocks are distance based."""
from math import radians, sqrt, pi, sin, cos
from capture import stroke
from pose import Pose, V, Q, X, Y, Z, SIDES, TAU, rot, step, smooth, key, solve, align, sat

GAITS = {
    # seconds per full left/right cycle, ground m/s, stance fraction
    'walk': (61/60, 1.65, .517),
    'run': (.700, 4.90, .180),
    'parkour_run': (40/60, 4.90, .210),
    'crouch_walk': (77/60, .90, .625),
    'crawl': (1.40, .39, .66),
    'crawl_back': (1.40, .31, .64),
}
from leap import JUMP, jump


def foot_target(r, n, x, z, lift=0., heel=0., yaw=0.):
    """Roll about back edge on impact, then about metatarsals on push-off."""
    low = V((x,lift,z))
    base = Y*r.p['foot_'+n].y
    tilt, turn = rot(heel), rot(y=yaw)
    ball = base+r.d['foot_'+n]
    pivot = ball if heel>0 else -Z*.044*r.s
    ankle = low + turn @ (pivot + tilt @ (base-pivot))
    return ankle,turn @ tilt,turn if heel>0 else turn @ tilt


def legs(p, goals, lock):
    """Lower the hips only for a planted leg at its extension limit."""
    for _,n in SIDES:
        if n not in lock:
            continue
        delta = p.pos('thigh_'+n)-goals[n][0]
        length = p.r.seg['thigh_'+n]+p.r.seg['calf_'+n]-.001
        h = sqrt(max(.01,length**2-delta.x**2-delta.z**2))
        p.hip.y -= max(0.,delta.y-h)
    for _,n in SIDES:
        p.leg(n,*goals[n])
        if n in lock:
            p.contacts['sole_'+n] = p.pos('ball_'+n)


def upright(r,t,low=0.,breathe=True):
    p = Pose(r)
    a = t*TAU
    wind = sin(a) if breathe else 0.
    k = low
    p.hip = V((.010*r.s*wind,r.hip_height-(.021+.198*k-.004*wind)*r.s,
               (-.045-.078*k)*r.s))
    p.spine(rot(3+13*k,-2*wind),rot(3+23*k-1.15*wind,2*wind),rot(2+4*k,1.8*wind))
    goals = {}
    for s,n in SIDES:
        goals[n] = foot_target(r,n,s*(.111+.011*k)*r.s,(-.035+s*.019)*r.s,yaw=s*(6+4*k))
        p.swing(n, -6-22*k+s*3*wind, 14+49*k, 9+8*k,-2+11*k,.22+.1*k)
    legs(p,goals,{'l','r'})
    return p


def gait(r,t,name):
    from optical import moving
    return moving(r,t,name)


def fit_prone(r,surface):
    """Calibrate the same three support planes once per new body.

    The baked floor contact must not bob vertically from frame to frame.
    Measure the loaded half cycle on the bound, subdivided body and adjust
    torso, elbow and trailing toe offsets independently before solving IK.
    """
    import numpy as np
    r.prone_bias={False:np.zeros(3),True:np.zeros(3)}
    left=np.char.endswith(surface.joint,'_l')
    shell=surface.part=='Mannequin'
    masks=[shell & ~(surface.legs|surface.arms),left & surface.arms,left & surface.legs]
    for back in (False,True):
        for _ in range(2):
            lows=np.full(3,np.inf)
            for i in range(0,84,4):
                xyz=surface.skin(crawl(r,i/84.,back))
                lows=np.minimum(lows,[xyz[mask,1].min() for mask in masks])
            r.prone_bias[back]+=np.array([.006,.0025,.0035])-lows


def crawl(r,t,backwards=False):
    """The elbow and wrist stop in world space while the trunk passes over them.

    The shorter two-link chain is clavicle to elbow. Locking just the hand with
    a regular arm IK would drag the forearm backwards during the pull.
    """
    seconds,speed,duty = GAITS['crawl_back' if backwards else 'crawl']
    stride = seconds*speed*(-1. if backwards else 1.)
    S = r.s
    p = Pose(r)
    x,y,z,_,_,_,_,yaw,roll = stroke(t,backwards)
    trunk,elbow_bias,toe_bias=getattr(r,'prone_bias',{}).get(backwards,(0.,0.,0.))
    p.hip = V((.52*x,.142+.27*y,-.056+.65*z))*S + Y*trunk
    # Preserve the recorded lateral load, chest roll and forward surges.
    p.spine(rot(86,49*x,-36*x),rot(83-26*y,-56*(yaw-.027),56*(roll-.037)),
            rot(26-33*y,-18*yaw,-18*x),neck=.65)
    mid = r.chest-.024*S
    for s,n in SIDES:
        f = (t+(.5 if s<0 else 0))%1.
        _,_,_,extension,spread,elbow_lift,elbow_out,_,_ = stroke(f,backwards)
        back = sat((f-duty)/(1.-duty))
        air = sin(pi*back)**2
        z = mid+stride*(.5*duty-f+smooth(back))
        elbow = V((s*(.236+air*(elbow_out-.18))*S,
                   (.048+(.13+elbow_lift*.6)*air)*S+elbow_bias,z))
        shoulder_base = p.pos('clavicle_'+n)
        shoulder,elbow,err = solve(shoulder_base,elbow,r.seg['clavicle_'+n],
                                   r.seg['upperarm_'+n],V((s,.055,.035)))
        clav = 'clavicle_'+n
        p.q[clav] = align(r.d[clav],Y,shoulder-shoulder_base,p.delta('spine_03') @ Y)
        # Support is across the body, not straight ahead. Reach on recovery only.
        fore = V((-s*(.72-.32*air),-.049+.24*sin(2*pi*back)*air,.71+.29*air)).normalized()
        p.arm(n,elbow-shoulder,fore,-Y,V((-.42*s,.045+.14*air,1.)),.031)
        if f<=duty:
            p.contacts['elbow_'+n] = p.pos('lowerarm_'+n)
            p.contacts['wrist_'+n] = p.pos('hand_'+n)
        # Derive the knee lead and ankle offset from the same measured cycle.
        length = r.seg['thigh_'+n]+r.seg['calf_'+n]
        reach = min(.995,extension*1.094)*length
        pull = 1-step(.57,.915,extension)
        x = s*(.65*spread)*S
        if backwards:
            x=s*max(.018*S,abs(x))
        sole = rot(139-4*pull,-s*(13+5*pull),s*26)
        end = r.p['ball_leaf_'+n]-r.p['foot_'+n]
        h = -(sole @ end).y + toe_bias + S*(.035+.028*step(.46,.625,f)*(1-step(.63,.724,f)))
        start = p.pos('thigh_'+n)
        z = start.z-sqrt(max(.02,reach**2-x*x-(h-start.y)**2))
        p.leg(n,V((start.x+x,h,z)),sole,pole=V((s,-.125,.04)))
    return p
