"""Read the ASCII ASF/AMC pair used by CMU's Vicon Motion Capture Database.

Lengths in these ASF files are scaled inches, angles are in degrees. We keep
bone endpoints, not Euler channels, so bind rotations and bone lengths remain
properties of the receiving character. No executable loader or external module.
"""
from pathlib import Path
import numpy as np
from capture import rotation


def xyz(degrees):
    rx,ry,rz=np.deg2rad(np.atleast_2d(degrees)).T
    return rotation('Z',rz) @ rotation('Y',ry) @ rotation('X',rx)


def capture(path):
    path=Path(path)
    subject=path.name.split('_')[0]
    source=(path.parent/(subject+'.asf')).read_text(encoding='ascii')
    header,parts=source.split(':bonedata')
    assert 'TX TY TZ RX RY RZ' in header and 'angle deg' in header
    scale=.0254/float(header.split(':units')[1].split('length')[1].split()[0])
    blocks,tree=parts.split(':hierarchy')
    spec={}
    for block in blocks.split('begin')[1:]:
        props={}
        for line in block.splitlines():
            cols=line.split()
            if cols:
                props[cols[0]]=cols[1:]
        name=props['name'][0]
        assert props['axis'][3]=='XYZ'
        axis=xyz(np.array(props['axis'][:3],float))[0]
        d=np.array(props['direction'],float)*float(props['length'][0])*scale
        ids=['xyz'.index(key[-1]) for key in props.get('dof',[])]
        spec[name]=axis,d,ids
    channels={}
    clip=path.read_text(encoding='ascii')
    assert ':FULLY-SPECIFIED' in clip and ':DEGREES' in clip
    for line in clip.splitlines():
        cols=line.split()
        if cols and (cols[0]=='root' or cols[0] in spec):
            channels.setdefault(cols[0],[]).append([float(s) for s in cols[1:]])
    root=np.array(channels['root'])
    out={'root':root[:,:3]*scale}
    basis={'root':xyz(root[:,3:])}
    for line in tree.splitlines():
        if len(line.split())<2:
            continue
        parent,*children=line.split()
        for name in children:
            c,offset,dof=spec[name]
            angles=np.zeros((len(root),3))
            if dof:
                angles[:,dof]=np.asarray(channels[name])
            basis[name]=basis[parent] @ c @ xyz(angles) @ c.T
            out[name]=out[parent]+basis[name] @ offset
    points={'Hips':out['root'],'Neck':out['thorax'],'Head':out['upperneck']}
    for label,side in [('Left','l'),('Right','r')]:
        for name,key in [('UpLeg','hipjoint'),('Leg','femur'),('Foot','tibia'),
                         ('ToeBase','foot'),('Arm','clavicle'),('ForeArm','humerus'),('Hand','radius')]:
            points[label+name]=out[side+key]
    # Extra orientation references for non-upright skills. The points are
    # transformed alongside the other markers before deriving any vectors.
    points['HipUp']=out['root']+basis['root'][:,:,1]
    points['FaceUp']=out['upperneck']+basis['head'][:,:,1]
    return points
