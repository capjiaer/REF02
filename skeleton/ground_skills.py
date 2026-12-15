"""Recorded dive roll and two complementary optical vaults."""
from functools import lru_cache
import numpy as np
from body import ROOT
from pose import V,X,Y,Z,SIDES,rot,step
from contacts import COURT,envelope,place_hands,tail_clear,floor_fit,smooth_twist,fit_palms
from athletic import Track,sole
from locomotion import upright
import acclaim
import parkour
import roll_contact

BAR=COURT['bar']
VAULTS={
    'vault':('box-vault-high-036',198,296,-90,224,267),
    'run_vault':('box-vault-high-wide-119',322,381,-90,322,365),
}
ROLLS={'roll':(20,240),'run_roll':(2,248),'landing_roll':(2,248)}


def duration(name):
    if name in ROLLS:
        a,b=ROLLS[name]
        lead=roll_contact.LEAD if name=='landing_roll' else 0
        return (b-a)/120.+lead/60.
    _,a,b,*_=VAULTS[name]
    return (b-a)/60.


@lru_cache(maxsize=1)
def roll_recording():
    return Track(acclaim.capture(ROOT/'assets/cmu/127_23.amc'),12,240)


def roll(r,name,surface):
    """Keep the recorded shoulder and recovery. Fold extensions out of its path."""
    from dragon_motion import dragon,roll_clearance
    tr=roll_recording()
    a,b=ROLLS[name]
    z0=tr.pose(r,a)[1]
    poses=[]
    stand=upright(r,0.)
    for f in range(a,b+1,2):
        p,z=tr.pose(r,f)
        t=(f-a)/(b-a)
        p.hip.y-=min(0.,sole(p))
        start=step(a,a+22,f) if name=='roll' else 1.
        blend=start*(1.-step(b-30,b,f))
        p=stand.mix(p,blend)
        p.travel=Z*(z-z0)
        if r.body.winged:
            dragon(p,'roll_balance',t)
            roll_clearance(p,f,b)
        poses.append(p)
    parkour.filter_joints(poses)
    smooth_twist(poses)
    floor_fit(poses,surface)
    roll_contact.fit(poses,a,surface)
    if name=='landing_roll':
        return roll_contact.from_flip(r,surface,poses)
    return poses


def vault(r,name,surface):
    from performance import dragon
    take=VAULTS[name]
    run=name=='run_vault'
    count=take[2]-take[1]
    approach=BAR['run_entry' if run else 'entry']
    h=BAR['height']
    poses=[]
    for j in range(count+1):
        p=parkour.source_frame(r,name,j/count,take)
        # Normalise distance to the course, not to the height of the actor.
        p.travel.z*=.92574/r.hip_height
        if not run:
            p.travel.z+=.20*step(38,62,j)
        p.hip.y+=p.travel.y
        p.travel.y=0.
        poses.append(p)
    parkour.filter_joints(poses)
    lifts=[]
    for j,p in enumerate(poses):
        z=p.travel.z-approach
        if not run:
            # The donor block is lower than ours. Preserve the two-foot drive
            # by applying the height difference gradually during takeoff.
            push=step(17,33,j)*(1.-step(54,69,j))
            p.q['head']=rot(-16*step(8,16,j)*(1.-step(24,35,j))) @ p.delta('head')
            p.hip.y+=push*(.167-.83*(r.hip_height-.92574))
        else:
            push=step(3,16,j)*(1.-step(30,41,j))
            p.hip.y+=push*.028
        if r.body.winged:
            dragon(p,name,j/count)
            if run:
                tail_clear(p,step(10,25,j)*(1.-step(47,59,j)),6.+24.*step(31,43,j),yaw=-3.)
            else:
                tail_clear(p,step(19,40,j)*(1.-step(84,98,j)),7.+24.*step(53,70,j),yaw=-24.)
        if run:
            lock=step(13,19,j)*(1.-step(28,36,j))
            targets={'r':V((-.23,h+.032,.19-z))}
        else:
            lock=step(1,7,j)*(1.-step(58,67,j))
            depth=.151+.39*step(46,61,j)
            targets={n:V((s*.245,h+.050,depth-z)) for s,n in SIDES}
        place_hands(p,targets,lock,V((0.,-.12,-1.)))
    smooth_twist(poses)
    for j,p in enumerate(poses):
        z=p.travel.z-approach
        skin=surface.skin(p)
        mask=(skin[:,2]+z>-.031)&(skin[:,2]+z<BAR['depth']+.031)
        if run and np.any(mask & surface.arms):
            plant=step(16,21,j)*(1.-step(25,32,j))
            depth=max(-.078,min(.0,h+.004-skin[mask & surface.arms,1].min()))*plant
            skin[:,1]+=depth
            p.hip.y+=depth
        margin=.004 if run and 19<=j<=26 else .007
        lifts.append(max(0.,.002-skin[:,1].min(),h+margin-skin[mask,1].min() if mask.any() else 0.))
    for j,(p,dy) in enumerate(zip(poses,envelope(lifts,.015,4))):
        # The capsule rises before its front can touch the near face and stays
        # above the slab until the back has cleared. Motion relative to this
        # conservative collider is retained on the animated pelvis.
        z=p.travel.z-approach
        up=step(-1.17 if run else -.77,-.378,z)
        down=step(BAR['depth']+.38,BAR['depth']+(.81 if run else .66),z)
        p.travel.y=(h+.014)*up*(1.-down)
        p.hip.y+=dy-p.travel.y
    if run:
        fit_palms(poses,surface,'r',(17,20,25,29),h)
    else:
        fit_palms(poses,surface,'lr',(10,16,40,46),h)
    return poses
