"""Adult HM08 fitting forms. Keep anatomical contours, native UVs and smooth weights.

All variants are monochrome sculpt meshes. No skin textures or human shaders.
Profiles share the same 66 joint names; topology belongs to the profile.
"""
from collections import Counter

import numpy as np

from body import SOURCE, read_obj, mix_weights, ramp

PARTS=SOURCE/'parts'


def fitted(body,path):
    """Read a MakeHuman .proxy or .mhclo and transfer its vertex correspondence."""
    refs=[]
    bbox=np.ones(3)
    reading=False
    for line in path.read_text(encoding='utf-8-sig').splitlines():
        row=line.split('#',1)[0].split()
        if not row:
            continue
        key=row[0]
        if key=='verts':
            reading=True
        elif key=='obj_file':
            mesh=path.with_name(row[1])
        elif key=='basemesh':
            assert row[1]=='hm08'
        elif key in ('x_scale','y_scale','z_scale'):
            axis='xyz'.index(key[0])
            bbox[axis]=abs(body.v[int(row[1]),axis]-body.v[int(row[2]),axis])/float(row[3])
        elif reading:
            if not key.isdecimal():
                break
            if len(row)==1:
                row=row*3+['1','0','0','0','0','0']
            assert len(row)==9,(path.name,row)
            refs.append([float(x) for x in row])
    values=np.asarray(refs)
    src,f=values[:,:3].astype(int),values[:,3:6]
    verts=(body.v[src]*f[:,:,None]).sum(1)+bbox*values[:,6:9]
    geo=read_obj(mesh)
    assert len(geo[0])==len(verts),path
    return (verts,*geo[1:]),src,f


def female(body):
    path,=(PARTS/'proxy/female').glob('*.proxy')
    geo,src,f=fitted(body,path)
    body.proxy_mapping=src,f
    w=[mix_weights([body.weights[j] for j in row],factors) for row,factors in zip(src,f)]
    assert all(w) and np.isfinite(geo[0]).all()
    return geo,w


def boundary(faces,start):
    edges=Counter(tuple(sorted((x,y))) for face in faces for x,y in zip(face,face[1:]+face[:1]))
    links={x:y for face in faces for x,y in zip(face,face[1:]+face[:1])
           if edges[tuple(sorted((x,y)))]==1}
    ring=[start]
    for _ in range(len(links)-1):
        ring.append(links[ring[-1]])
    assert links[ring[-1]]==start and len(set(ring))==len(ring)
    return ring


def male(body):
    """Weld the stock HM08 adult helper to the torso. Both are from base.obj.

    Twelve quad faces cover the attachment site in the original body. Match
    their 14-edge perimeter to the 34-edge boundary of the anatomical insert.
    Splitting the neighbouring faces keeps it closed under large leg rotations.
    """
    verts=body.v.copy()
    weights=body.weights.copy()
    uv=body.uv.tolist()
    core={4347,4362,10986,4370,4371,10993}
    cover=[f for f,g in zip(body.faces,body.groups_face) if g=='body' and core.intersection(f)]
    patch=[f for f,g in zip(body.faces,body.groups_face) if g=='helper-genital']
    outside=boundary(cover,4341)
    ring=boundary(patch,15128)
    assert len(cover)==12 and len(outside)==14 and len(ring)==34
    cuts=[0,2,5,8,10,12,14,17,20,22,24,26,29,32,34]
    remap={}
    split={}
    for i,a in enumerate(outside):
        b=outside[(i+1)%len(outside)]
        j,end=cuts[i:i+2]
        remap[ring[j]]=a
        # Adjacent faces use the shared edge in reverse order.
        split[b,a]=[]
        for k in range(end-1,j,-1):
            w=(k-j)/(end-j)
            v=ring[k]
            verts[v]=(1.-w)*verts[a]+w*verts[b]
            weights[v]=mix_weights((weights[a],weights[b]),(1.-w,w))
            split[b,a].append((v,1.-w))
    faces,tex=[],[]
    for f,uvs,g in zip(body.faces,body.fuv,body.groups_face):
        if g=='helper-genital':
            faces.append(tuple(remap.get(i,i) for i in f))
            tex.append(uvs)
        elif g=='body' and not core.intersection(f):
            face,coords=[],[]
            for i,(x,y) in enumerate(zip(f,f[1:]+f[:1])):
                face.append(x)
                coords.append(uvs[i])
                for v,t in split.get((x,y),[]):
                    face.append(v)
                    coords.append(len(uv))
                    uv.append((1.-t)*body.uv[uvs[i]]+t*body.uv[uvs[(i+1)%len(f)]])
            faces.append(tuple(face))
            tex.append(tuple(coords))
    weld=set(outside)|set(ring)
    edges=Counter(tuple(sorted((a,b))) for f in faces for a,b in zip(f,f[1:]+f[:1]) if a in weld or b in weld)
    assert set(edges.values())=={2},'Open seam on anatomical insert'
    return (verts,np.asarray(uv),faces,tex,['body']*len(faces)),weights


def form(body):
    geo,weights=male(body) if body.male else female(body)
    v=geo[0]
    # Express the floor using the same reference as the sole contact solver.
    v[:,1]-=ramp((.095-v[:,1])/.06)*.015
    return geo,weights
