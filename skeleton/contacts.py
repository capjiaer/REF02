"""Offline clip-level constraints shared by floor, hurdle and ledge fitting."""
import json
import numpy as np
from body import LIBRARY
from pose import V,X,Y,Z,Q,SIDES,rot,step,solve

COURT=json.loads((LIBRARY/'traversal.json').read_bytes())


def envelope(amounts,slope=.024,passes=2):
    """Anticipate a contact at a bounded speed. Return a smooth upper bound."""
    a=np.array(amounts,dtype=float)
    for i in range(len(a)-2,-1,-1):
        a[i]=max(a[i],a[i+1]-slope)
    for i in range(1,len(a)):
        a[i]=max(a[i],a[i-1]-slope)
    k=np.array([1.,4.,6.,4.,1.])/16.
    for _ in range(passes):
        a=np.maximum(a,np.convolve(np.pad(a,2,mode='edge'),k,'valid'))
    return a


def floor_fit(poses,surface,reference=None,pad=.002):
    """Lift by the minimum amount needed for actual (not proxy) vertices."""
    lifts=[]
    for i,p in enumerate(poses):
        y=p.travel.y if hasattr(p,'travel') else 0.
        if reference is not None:
            y-=reference[i]
        lifts.append(max(0.,pad-y-surface.skin(p)[:,1].min()))
    for p,d in zip(poses,envelope(lifts,.012,3)):
        p.hip.y+=d


def place_hands(p,targets,blend,elbow=-Z,down=-Y,fingers=Z):
    """Change only the arm chains. Preserve hip travel and extension channels."""
    if blend<=0.:
        return
    for s,n in SIDES:
        if n not in targets:
            continue
        before={k:p.delta(k) for k in p.r.parent if k.endswith('_'+n) and
                k.split('_')[0] in ('upperarm','lowerarm','hand','thumb','pinky','index','middle','ring')}
        for k in before:
            if k.startswith('thumb_'):
                p.q.pop(k,None)
        p.reach(n,targets[n],elbow+X*(.71*s),down,fingers,.012)
        after={k:p.delta(k) for k in before}
        for k,q in before.items():
            p.q[k]=q.slerp(after[k],blend)


def move_wrist(p,side,target):
    """Re-solve a two-link arm without reorienting the loaded fingers.

    At full extension, slide the wrist the minimum distance along the plane
    instead of stretching the forearm or leaving a gap normal to the plane.
    """
    from math import sqrt
    upper,lower,hand='upperarm_'+side,'lowerarm_'+side,'hand_'+side
    a,b,c=p.pos(upper),p.pos(lower),p.pos(hand)
    l1,l2=p.r.seg[upper],p.r.seg[lower]
    reach=l1+l2-.00002
    v=target-a
    if v.length>reach and abs(v.y)<reach:
        flat=V((v.x,0.,v.z))
        target=a+flat.normalized()*sqrt(reach**2-v.y**2)+Y*v.y
    mid,end,err=solve(a,target,l1,l2,b-a)
    p.q[upper]=(b-a).rotation_difference(mid-a) @ p.delta(upper)
    p.q[lower]=(c-b).rotation_difference(end-mid) @ p.delta(lower)
    return err


def fit_palms(poses,surface,sides,window,height,pad=.004):
    """Fit the loaded hand surface, after root and foot clearance corrections.

    Windows refer to pose indices in the 60 Hz take. Height is relative to
    the starting root. Sample the whole open hand, including the thumb and
    finger tips, to leave a small margin for subframe interpolation.
    """
    enter,start,end,leave=window
    for i in range(enter+1,min(leave,len(poses))):
        weight=step(enter,start,i)*(1.-step(end,leave,i))
        p=poses[i]
        points=surface.skin(p)
        y=height-p.travel.y
        for side in sides:
            gap=points[surface.hands[side],1].min()-y
            # A releasing hand must be free to leave the support area.
            adjust=max(-.036,min(.016,pad-float(gap)))
            move_wrist(p,side,p.pos('hand_'+side)+Y*(weight*adjust))


def yaw_pose(p,turn):
    """Rotate a complete posture about the controller, leaving the root at zero."""
    p.hip=turn @ p.hip
    for k in list(p.q):
        if k!='root':
            p.q[k]=turn @ p.q[k]
    return p


def tail_clear(p,weight,lift,yaw=-31.):
    """Carry the distal plume above the obstacle as the feet touch down."""
    if not p.r.body.winged or weight<=0.:
        return
    from dragon import TAIL
    for i,k in enumerate(TAIL):
        q=rot(lift-1.5*i,yaw+2.*i)
        p.q[k]=p.delta(k).slerp(q,weight)

def smooth_twist(poses,threshold=32.,families=None):
    """Bridge isolated orientation discontinuities only, never edit root motion.

    Directions from marker pairs cannot resolve pronation when the elbow
    straightens. Shortest-arc interpolation can then flip the finger roll
    at either end of a grip. Keep both reliable outside samples unchanged.
    """
    from math import degrees
    if families is None:
        families=('hand','thumb','index','middle','ring','pinky','tail','wing','lowerarm','upperarm')
    for name in poses[0].r.parent:
        if name.split('_')[0] not in families:
            continue
        q=[p.delta(name) for p in poses]
        def angle(i,j):
            a=degrees(q[i].rotation_difference(q[j]).angle)
            return min(a,360.-a)
        jumps=[j for j in range(1,len(q)) if angle(j-1,j)>threshold]
        for j in jumps:
            if angle(j-1,j)<=threshold:
                continue
            a,b=max(0,j-3),min(len(q)-1,j+3)
            while angle(a,b)>threshold*(b-a)*.75 and (a or b<len(q)-1):
                a,b=max(0,a-1),min(len(q)-1,b+1)
            for i in range(a+1,b):
                q[i]=q[a].slerp(q[b],(i-a)/(b-a))
                poses[i].q[name]=q[i]
