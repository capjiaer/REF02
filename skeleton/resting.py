"""Quiet stance and an interruptible glance from ACCAD Female 1 A01/A04."""
from functools import lru_cache

import numpy as np
from mathutils import Matrix

from body import ROOT
from capture import capture
from locomotion import upright,legs
from pose import V,Q,SIDES,step

TAKES={'idle':('Female1_A01_Stand',0,89),
       'crouch_idle':('Female1_A01_Stand',0,89),
       'look':('Female1_A04_Look',15,219)}
MAPPING={'pelvis':'Hips','spine_03':'Spine1','head':'Head'}
for _,side in SIDES:
    for bone,marker in (('upperarm','Arm'),('lowerarm','ForeArm'),('hand','Hand')):
        MAPPING[bone+'_'+side]=('Left' if side=='l' else 'Right')+marker


@lru_cache(maxsize=2)
def channels(filename,a,b):
    basis={}
    data=capture(ROOT/'assets/accad'/(filename+'.bvh'),orientations=basis)
    # A01 and A04 face +X in capture space. Measure the actual heading
    # from the hips, so neither recording nudges the controller's yaw.
    side=data['LeftUpLeg'][a]-data['RightUpLeg'][a]
    side[1]=0.
    side/=np.linalg.norm(side)
    axes=np.asarray([side,[0.,1.,0.],np.cross(side,[0.,1.,0.])])
    pos=(data['Hips'][a:b+1]-data['Hips'][a]) @ axes.T
    rotations={}
    for key,marker in MAPPING.items():
        frames=basis[marker][a:b+1]
        delta=axes @ frames @ frames[0].T @ axes.T
        rotations[key]=[Matrix(m).to_quaternion() for m in delta]
    return pos,rotations


def sample(r,name,t):
    low=name=='crouch_idle'
    p=upright(r,0.,float(low))
    if t<=0. or t>=1.:
        return p
    take,a,b=TAKES[name]
    pos,rotations=channels(take,a,b)
    frame=t*(b-a)
    index=min(int(frame),len(pos)-2)
    alpha=frame-index
    blend=step(0.,.10,t)*(1.-step(.82,1.,t))
    # Return to the shared entry posture without reversing the recording.
    # A crouching person keeps the same low base. Transfer only the sway.
    if low:
        blend*=.67
    elif name=='look':
        blend*=.72
    goals={}
    for _,side in SIDES:
        foot='foot_'+side
        goals[side]=(p.pos(foot),p.delta(foot),p.delta('ball_'+side))
    p.hip+=V(pos[index]).lerp(V(pos[index+1]),alpha)*(blend*r.s)
    turn={}
    for key,keys in rotations.items():
        turn[key]=Q().slerp(keys[index].slerp(keys[index+1],alpha),blend)
    p.spine(*(turn[k] @ p.delta(k) for k in ('pelvis','spine_03','head')))
    for key in p.q:
        if key.startswith(('upperarm_','lowerarm_','hand_')):
            p.q[key]=turn[key] @ p.q[key]
        elif key.startswith(('thumb_','index_','middle_','ring_','pinky_')):
            p.q[key]=turn['hand_'+key[-1]] @ p.q[key]
    legs(p,goals,{'l','r'})
    return p
