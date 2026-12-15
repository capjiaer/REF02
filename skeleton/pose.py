"""Kinematics for the common 66-joint contract.

All rotations here are GLOBAL deltas from the anatomical bind, independent of
the arbitrary roll of the edit bones. Source T, target A and glTF local frames
are converted once, at the boundaries. A body's bone lengths never animate.
"""
from math import sqrt, sin, cos, pi, radians as rad
from mathutils import Vector as V, Quaternion as Q, Matrix
import numpy as np
from body import HERE
from rig import BASE, NAMES, PARENTS

X, Y, Z = V((1,0,0)), V((0,1,0)), V((0,0,1))
ZERO = V((0,0,0))
SIDES = ((1, 'l'), (-1, 'r'))
REF = {b['name']: V(b['start']) for b in BASE['bones']}
REFDATA = np.fromfile(HERE / 'source/motion.bin', dtype='<f4')
TAU = pi * 2


def sat(x):
    return min(1.,max(0.,x))


def smooth(t):
    u = sat(t)
    return u*u*(3-2*u)


def step(a,b,t):
    return smooth((t-a)/(b-a))


def ease(t):
    t = sat(t)
    return t**3 * (10.+t*(-15.+6.*t))


def key(t, *pts):
    """Cubic Hermite interpolation with optional explicit endpoint velocities."""
    for a,b in zip(pts,pts[1:]):
        if t <= b[0]:
            dt = b[0]-a[0]
            k = sat((t-a[0])/dt)
            m, n = (a[2] if len(a)>2 else 0.), (b[2] if len(b)>2 else 0.)
            return a[1]+smooth(k)*(b[1]-a[1])+dt*k*(k-1)*((k-1)*m+k*n)
    return pts[-1][1]


def rot(x=0.,y=0.,z=0.):
    return Q(Y,rad(y)) @ Q(Z,rad(z)) @ Q(X,rad(x))


def axes(direction, hint):
    a = direction.normalized()
    c = a.cross(hint)
    if c.length_squared < 1e-10:
        c = a.orthogonal()
    c.normalize()
    return Matrix((a,c.cross(a),c)).transposed().to_quaternion()


def align(a,b,c,d):
    return axes(c,d) @ axes(a,b).inverted()


def solve(a,c,l1,l2,pole):
    """Return middle joint, reachable end and residual for a two-bone chain."""
    v = c-a
    axis = v.normalized() if v.length>1e-6 else -Y
    dist = max(abs(l1-l2)+.00001,min(v.length,l1+l2-.00001))
    along = (dist*dist+l1*l1-l2*l2)/(2*dist)
    h = sqrt(max(0.,l1*l1-along*along))
    out = pole-axis*axis.dot(pole)
    if out.length_squared < 1.e-9:
        out = axis.orthogonal()
    return a+axis*along+out.normalized()*h, a+axis*dist, abs(dist-v.length)


class Bind:
    def __init__(self, body):
        self.body, self.parent = body, body.parents
        self.p = {k:V(p) for k,p in body.points.items()}
        self.d = {k:V(body.ends[k])-p for k,p in self.p.items()}
        self.seg = {k:v.length for k,v in self.d.items()}
        self.offset = {k:self.p[k]-self.p[parent] for k,parent in self.parent.items() if parent}
        self.s = self.p['pelvis'].y/REF['pelvis'].y
        self.tpose = {k:Q() for k in self.p}
        self.hand = {}
        for s,n in SIDES:
            u,e,w = ('upperarm_'+n,'lowerarm_'+n,'hand_'+n)
            hinge = self.d[u].cross(self.d[e]).normalized()
            for k,b in ((u,e),(e,w)):
                self.tpose[k] = align(self.d[k],hinge,REF[b]-REF[k], -Y*s)
            palm = self.d[w].cross(self.p['index_01_'+n]-self.p['pinky_01_'+n]).normalized()*s
            self.hand[n] = (self.d[w],palm)
            q = align(self.d[w],palm,X*s,-Y)
            for k in NAMES:
                if k.endswith('_'+n) and k.split('_')[0] in ('hand','index','middle','pinky','ring','thumb'):
                    self.tpose[k] = q
            for k,b in [('thigh_'+n,'calf_'+n),('calf_'+n,'foot_'+n)]:
                self.tpose[k] = align(self.d[k],X,REF[b]-REF[k],X)
        self.hip_height = (self.p['foot_l'].y+self.seg['thigh_l']+self.seg['calf_l']
                           -self.offset['thigh_l'].y)
        self.chest = (self.p['upperarm_l']-self.p['pelvis']).y

    def source(self, name, t):
        """Import a CC0 take via character-space rotations. Keep its root in place."""
        cfg = BASE['clips'][name]
        count = cfg['frames']
        i = cfg['offset']
        tracks = REFDATA[i:i+267*count].reshape(count,267)
        f = sat(t)*(count-1)
        k = min(int(f),count-2)
        row = tracks[k] + (tracks[k+1]-tracks[k])*(f-k)
        pose = Pose(self)
        pose.hip = self.p['pelvis']+V(row[:3])*self.s
        world = {}
        for j,b in enumerate(NAMES):
            x,y,z,w = row[3+j*4:7+j*4]
            q = Q((w,x,y,z)).normalized()
            world[b] = world[PARENTS[b]] @ q if j else q
            pose.q[b] = world[b] @ self.tpose[b]
        return pose


class Pose:
    def __init__(self, bind):
        self.r = bind
        self.hip = bind.p['pelvis'].copy()
        self.q = {'root':Q()}
        self.contacts = {}

    def delta(self, name):
        while name not in self.q:
            name = self.r.parent[name]
        return self.q[name]

    def pos(self, name):
        if name == 'pelvis':
            return self.hip.copy()
        if name == 'root':
            return ZERO.copy()
        p = self.r.parent[name]
        return self.pos(p)+self.delta(p) @ self.r.offset[name]

    def spine(self, pelvis, chest, head, waist=.40, neck=.57):
        self.q['pelvis'] = pelvis
        self.q['spine_01'] = pelvis.slerp(chest,waist)
        self.q['spine_02'] = pelvis.slerp(chest,.76)
        self.q['spine_03'] = chest
        self.q['neck_01'] = chest.slerp(head,neck)
        self.q['head'] = head

    def leg(self, n, ankle, foot, toe=None, pole=None):
        s = 1 if n=='l' else -1
        if pole is None:
            pole = V((s*.13,0.,1.))
        u,l = 'thigh_'+n,'calf_'+n
        p = self.pos(u)
        k,f,err = solve(p,ankle,self.r.seg[u],self.r.seg[l],pole)
        axis = (k-p).cross(f-k).normalized()
        if axis.length_squared < .001:
            axis = X
        self.q[u] = align(self.r.d[u],X,k-p,axis)
        self.q[l] = align(self.r.d[l],X,f-k,axis)
        self.q['foot_'+n] = foot
        self.q['ball_'+n] = foot if toe is None else toe
        return err

    def hand(self, n, forward, palm, curl=.3):
        s = 1 if n=='l' else -1
        w = 'hand_'+n
        vec, normal = self.r.hand[n]
        turn = align(vec,normal,forward,palm)
        self.q[w] = turn
        # Uncurl the natural A-rest when the hand carries weight.
        for finger, spread in (('index',-.10),('middle',0.),('ring',.08),('pinky',.19)):
            bend = .0
            for j,factor in enumerate((50,64,39)):
                name = f'{finger}_0{j+1}_{n}'
                bend += rad(curl*factor)
                direction = forward.normalized()
                across = direction.cross(palm).normalized()*s
                inside = (palm-direction*direction.dot(palm)).normalized()
                direction = (direction*cos(bend)+inside*sin(bend)+across*spread).normalized()
                self.q[name] = align(self.r.d[name],vec.cross(normal),direction,
                                     forward.cross(palm))
        if curl < .1:
            thumb = f'thumb_01_{n}'
            self.q[thumb] = Q(forward.normalized(),s*rad(-18)) @ turn

    def arm(self, n, upper, lower, palm=None, fingers=None, curl=.28):
        s = 1 if n=='l' else -1
        u,e = 'upperarm_'+n,'lowerarm_'+n
        axis = self.r.d[u].cross(self.r.d[e]).normalized()
        target = upper.cross(lower)
        if target.length_squared < 1e-9:
            target = -s*X
        target.normalize()
        self.q[u] = align(self.r.d[u],axis,upper,target)
        elbow = align(self.r.d[e],axis,lower,target)
        if palm is None:
            palm = -s*X
        if fingers is None:
            fingers = lower
        self.hand(n,fingers,palm,curl)
        # Split pronation between forearm and wrist, keeping the wrist on its mark.
        end = self.q['hand_'+n]
        untwist = (end @ self.r.d[e]).rotation_difference(lower.normalized()) @ end
        self.q[e] = elbow.slerp(untwist,.62)

    def swing(self, n, angle, bend, out=8., inward=5., curl=.28, wrist=-6.):
        s = 1 if n=='l' else -1
        def vec(pitch, side):
            p,r = rad(pitch),rad(side)
            return V((s*sin(r),-cos(p)*cos(r),sin(p)*cos(r)))
        a = vec(angle,out)
        b = vec(angle+bend,-inward)
        self.arm(n,a,b,fingers=vec(angle+bend+wrist,-inward),curl=curl)

    def reach(self, n, wrist, pole, palm=-Y, fingers=Z, curl=0.):
        u,e = 'upperarm_'+n,'lowerarm_'+n
        p = self.pos(u)
        mid,w,err = solve(p,wrist,self.r.seg[u],self.r.seg[e],pole)
        self.arm(n,mid-p,w-mid,palm,fingers,curl)
        return err

    def mix(self, other, f):
        q = Pose(self.r)
        t = sat(f)
        q.hip = self.hip.lerp(other.hip,t)
        for k in NAMES:
            q.q[k] = self.delta(k).slerp(other.delta(k),t)
        return q
