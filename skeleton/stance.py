"""Transitions cut from the ACCAD Female1 A07, A08, A10 optical takes.

The capture includes a deep squat, stepping left/right onto the toes and
pressing up on the palms. Keep these support changes when shortening the
takes for play. Only the short half-squat reuses its lowering in reverse.
"""
from functools import lru_cache
import numpy as np

from athletic import Track
from body import ROOT
from capture import capture
from contacts import floor_fit,place_hands,smooth_twist
from locomotion import upright,crawl,legs
from pose import V,X,Y,Z,SIDES,step,sat,rot
from math import sqrt

SQUAT=20
LOWER=58
PRESS=52
TICKS={'crouch_enter':SQUAT,'crouch_exit':SQUAT,
       'crouch_to_prone':LOWER,'prone_to_crouch':PRESS,
       'crawl_enter':SQUAT+LOWER,'crawl_exit':PRESS+SQUAT}
SOURCE={'squat':('Female1_A07_Crouch',56,92),
        'down':('Female1_A08_CrouchToLie',48,128),
        'up':('Female1_A10_LieToCrouch',23,88)}


@lru_cache(maxsize=3)
def take(key):
    file,a,b=SOURCE[key]
    return Track(capture(ROOT/'assets/accad'/(file+'.bvh'),True),a,b,axis=(1.,0.,0.))


def extend(p,a,b,t):
    # Retarget the wing and tail layers independently of the optical channels.
    from performance import dragon,limit_tail
    if not p.r.body.winged:
        return
    dragon(p,a,0.)
    before={k:p.delta(k) for k in p.r.parent if k.startswith(('wing_','tail_'))}
    dragon(p,b,0.)
    for k,q in before.items():
        p.q[k]=q.slerp(p.delta(k),t)
    limit_tail(p)


def crouch(r,j):
    t=j/SQUAT
    start,end=upright(r,0.),upright(r,0.,1.)
    p,z=take('squat').pose(r,58.+16.*t)
    p.hip.z=start.hip.z+z*.74
    p.hip.y-=.044*r.s
    p=start.mix(p,step(0.,.29,t)).mix(end,step(.53,1.,t))
    goals={}
    for s,n in SIDES:
        ankle='foot_'+n
        toe='ball_'+n
        pole=p.pos('calf_'+n)-p.pos('thigh_'+n)
        goals[n]=(start.pos(ankle).lerp(end.pos(ankle),t),
                  start.delta(ankle).slerp(end.delta(ankle),t),
                  start.delta(toe).slerp(end.delta(toe),t),pole)
    if 0<j<SQUAT:
        legs(p,goals,{'l','r'})
    extend(p,'idle','crouch_idle',step(.0,1.,t))
    return p


def support(p,anchors,weight):
    """Move the shoulder girdle before solving a supporting palm.

    A shorter arm on a different body cannot reach a marker recorded on a
    longer one. Lower the torso toward the planted hands, with the clavicles
    carrying the final few centimetres. Do not stretch any segment.
    """
    if weight<=0.:
        return
    r=p.r
    def shortage(n):
        gap=anchors[n]-p.pos('upperarm_'+n)
        length=r.seg['upperarm_'+n]+r.seg['lowerarm_'+n]-.003
        return max(0.,-gap.y-sqrt(max(.01,length**2-gap.x**2-gap.z**2)))
    bend=min(27.,max(shortage(n) for _,n in SIDES)*117.)*weight
    for key,ratio in (('spine_01',.68),('spine_02',1.),('spine_03',.93)):
        p.q[key]=rot(bend*ratio) @ p.delta(key)
    for sign,n in SIDES:
        key='clavicle_'+n
        p.q[key]=rot(z=-sign*min(29.,shortage(n)*400.)*weight) @ p.delta(key)
    p.hip.y-=min(.075,max(shortage(n) for _,n in SIDES))*weight
    place_hands(p,anchors,weight,V((0.,.12,-1.)),fingers=Z)


def press(r,j,down):
    t=j/(LOWER if down else PRESS)
    start=upright(r,0.,1.)
    flat=crawl(r,0.)
    if down:
        # The last fraction of A07 continues into A08's squat.
        s,sz=take('squat').pose(r,74.+14.*sat(j/13.))
        s.hip.z=sz
        f=53.+73.*sat((j-10.)/(LOWER-10.))
        p,z=take('down').pose(r,f)
        p.hip.z=z-.16*r.s
        p=s.mix(p,step(8,15,j))
        p.hip.y-=.035*r.s*(1.-step(86,116,f))
        contact=step(55.,69.,f)
        anchors={n:V((side*.249,.040,.465))*r.s for side,n in SIDES}
        begin,end=step(0.,7.,j),step(42.,LOWER,j)
    else:
        # A10 presses from prone to a squat. Normalise the actor's backward
        # drift to stay centred on the controller when the feet step forward.
        f=22.+60.*t
        p,z=take('up').pose(r,f)
        p.hip.z=z+.005+.388*r.s*step(46.,79.,f)
        p.hip.y-=.037*r.s*step(60.,75.,f)
        contact=1.-step(58.,69.,f)
        anchors={n:V((side*.266,.040,.218))*r.s for side,n in SIDES}
        begin,end=step(0.,13.,j),step(35.,PRESS,j)
    support(p,anchors,contact)
    if down:
        p=start.mix(p,begin).mix(flat,end)
        low=step(.05,.80,t)
    else:
        p=flat.mix(p,begin).mix(start,end)
        low=1.-step(.17,.96,t)
    # At the prone end the elbows slide from a push-up to a staggered
    # forearm support. Blend wrist positions as well as their orientation.
    prone=end if down else 1.-begin
    if 0.<prone<1.:
        for s,n in SIDES:
            target=anchors[n].lerp(flat.pos('hand_'+n),prone)
            target.y+=.034*4.*prone*(1.-prone)
            before=p.pos('upperarm_'+n)
            elbow=flat.pos('lowerarm_'+n)-before
            pole=V((s*.77,.06,-1.)).lerp(elbow.normalized(),prone)
            fingers=Z.lerp(V((-.42*s,.06,1.)),prone)
            p.reach(n,target,pole,-Y,fingers,.024)
    extend(p,'crouch_idle','crawl',low)
    return p


def sequence(r,name,surface):
    if name.startswith('crouch_') and name!='crouch_to_prone':
        ps=[crouch(r,j) for j in range(SQUAT+1)]
        if name=='crouch_exit':
            ps.reverse()
    else:
        down=name in ('crawl_enter','crouch_to_prone')
        ps=[press(r,j,down) for j in range((LOWER if down else PRESS)+1)]
        if name=='crawl_enter':
            ps=[crouch(r,j) for j in range(SQUAT)]+ps
        elif name=='crawl_exit':
            ps.extend(crouch(r,j) for j in range(SQUAT-1,-1,-1))
    smooth_twist(ps,26.)
    # The pose on each end is shared verbatim with the circular gait.
    begin,end=ps[0].hip.copy(),ps[-1].hip.copy()
    if name not in ('crouch_enter','crouch_exit'):
        # Between opposite supports at least one limb must carry weight.
        # A moving toe may leave, but the whole body should not float.
        gaps=np.array([max(0.,surface.skin(p)[:,1].min()-.002) for p in ps])
        for _ in range(2):
            gaps=np.convolve(np.pad(gaps,2,mode='edge'),np.array([1,4,6,4,1])/16.,'valid')
        for p,d in zip(ps,gaps):
            p.hip.y-=d
    floor_fit(ps,surface,pad=.0018)
    ps[0].hip,ps[-1].hip=begin,end
    return ps
