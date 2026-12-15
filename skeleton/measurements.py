"""Approximate fitting guides on the exported *neutral* body, in metres.

Use Blender's 2-D hull on the intersections with real triangle edges. A
taut tape bridges indentations. Arms, face parts and extensions are excluded.
These are reproducible template dimensions, not a clothing size standard.
"""
import json
import numpy as np
from mathutils import Vector
from mathutils.geometry import convex_hull_2d
from body import LIBRARY
from surface import channel


def torso_edges(surface,doc,data):
    edges=[]
    offset=0
    for mesh in doc['meshes']:
        for prim in mesh['primitives']:
            size=doc['accessors'][prim['attributes']['POSITION']]['count']
            if mesh['name']=='Mannequin':
                tri=channel(doc,data,prim['indices']).reshape(-1,3).astype('i')+offset
                for axis in range(3):
                    edges.append(tri[:,[axis,(axis+1)%3]])
            offset+=size
    ids=np.vstack(edges)
    ids=ids[~surface.arms[ids].any(1)]
    a,b=surface.v[ids[:,0]],surface.v[ids[:,1]]
    ok=(a[:,1]<b[:,1])&(a[:,1]<1.55)&(b[:,1]>.60)
    return a[ok].astype('d'),b[ok].astype('d')


def tape(a,b,height):
    valid=(a[:,1]<=height)&(b[:,1]>height)
    start=a[valid]
    travel=b[valid]-start
    pts=start+travel*((height-start[:,1])/travel[:,1])[:,None]
    xz=pts[:,(0,2)]
    ids=convex_hull_2d([Vector(p) for p in xz])
    if len(ids)<10:
        raise ValueError('Open or incomplete torso section')
    ring=xz[ids]
    length=np.linalg.norm(ring-np.roll(ring,1,axis=0),axis=1).sum()
    return length,height,ring


def extract(surface,doc,data,digest):
    r=surface.r
    a,b=torso_edges(surface,doc,data)
    pelvis=r.p['pelvis'].y
    chest=r.p['spine_03'].y
    shoulder=r.p['upperarm_l'].y
    waist=r.p['spine_01'].y
    # Locate the level with greatest anterior projection. Choosing maximum
    # circumference here instead drifts up towards the deltoids in an A pose.
    zones={'chest':(chest+.28*(shoulder-chest),chest+.68*(shoulder-chest),max),
           'waist':(waist,chest,min),
           'seat':(pelvis-.065*r.s,pelvis+.049*r.s,max)}
    circumferences={}
    for name,(low,high,pick) in zones.items():
        def criterion(row):
            return row[2][:,1].max() if name=='chest' else row[0]
        length,height,ring=pick((tape(a,b,y) for y in np.linspace(low,high,29)),key=criterion)
        circumferences[name]=dict(height_m=round(float(height),5),length_m=round(float(length),5),
                                   hull_xz=np.round(ring,5).tolist())
        assert .4<length<1.6 and ring[:,0].min()<-.05 and ring[:,0].max()>.05
    v=surface.v[surface.part=='Mannequin']
    stature=float(np.ptp(v[:,1]))
    assert abs(stature-r.body.spec['height'])<.012
    measures=dict(schema=1,profile=r.body.key,body_sha256=digest,pose='rest',
                  body_height_m=round(stature,5),
                  shoulder_joints_m=round((r.p['upperarm_l']-r.p['upperarm_r']).length,5),
                  arm_joints_m=round(r.seg['upperarm_l']+r.seg['lowerarm_l'],5),
                  leg_joints_m=round(r.seg['thigh_l']+r.seg['calf_l'],5),
                  sections=circumferences)
    return measures


def publish(data):
    folder=LIBRARY/'creatures'/'measurements'
    folder.mkdir(parents=True,exist_ok=True)
    doc=folder/(data['profile']+'.json')
    doc.write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8')
    print('FITTING',data['profile'],'cm',*[round(m['length_m']*100.,1) for m in data['sections'].values()],flush=True)
