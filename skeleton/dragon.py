"""Fit vinish.dev's CC BY 4.0 Fire Dragon and Eastern Dragon to humanoid66.

Only real wing branches, the primary horns, and the skinned tail are used.
The torso and the 66 existing animation channels have no dragon dependency.
See assets/dragon for originals and attribution.
"""
from functools import lru_cache
from hashlib import sha256
import numpy as np
from body import ROOT,weights4,ramp
from stock import Source,quaternion
from mathutils import Quaternion as Q,Matrix,Vector as V

ASSETS=ROOT/'assets/dragon'
FIRE='fire-dragon'
EAST='eastern-dragon'
TAIL=['tail_'+str(i) for i in range(1,7)]+['tail_tip']
JOINTS=np.array([0.,.152,.302,.456,.618,.772,.908,1.])
WING_AXES=np.array([[.095,.023,.005],[-.059,.040,.070],[-.014,-.071,.020]])
TIPS=[[3.94,3.76,-1.28],[3.45,2.48,-2.29],[2.55,1.76,-2.8],[1.61,1.47,-2.62]]


@lru_cache(maxsize=2)
def source(name):
    glb=Source(ASSETS/(name+'.glb'))
    assert glb.doc['asset']['extras']['license']=='CC BY 4.0'
    return glb


@lru_cache(maxsize=6)
def channels(asset,take):
    """Read only the cyclic local rotations from the two extension branches."""
    src=source(asset)
    motion=next(a for a in src.doc['animations'] if a['name']==take)
    result={}
    for track in motion['channels']:
        dest=track['target']
        key=src.names[dest['node']]
        if dest['path']!='rotation' or not key.startswith(('wing_','tail')):
            continue
        info=motion['samplers'][track['sampler']]
        times=src.array(info['input'])[:,0]
        frames=[quaternion(row) for row in src.array(info['output'])]
        assert len(times)==len(frames) and abs(frames[0].dot(frames[-1]))>.9999
        assert np.max(abs(times/times[-1]-np.linspace(0.,1.,len(times))))<1.e-4
        base=frames[0].inverted()
        result[key]=[q @ base for q in frames]
    return result


@lru_cache(maxsize=2)
def wing_basis(sign):
    flip=np.diag([sign,1.,1.])
    u,_,v=np.linalg.svd(flip @ WING_AXES @ flip)
    return Matrix(u @ v)


def extension_motion(r,take,t,weight):
    """Map source rotations to the fitted axes before accumulating local FK."""
    out={}
    def sample(frames):
        pos=min(1.,max(0.,t))*(len(frames)-1)
        j=min(int(pos),len(frames)-2)
        return frames[j].slerp(frames[j+1],pos-j)
    wings=channels(FIRE,take)
    for k in r.parent:
        if k in wings:
            local=sample(wings[k]).to_matrix()
            axes=wing_basis(1 if k.endswith('_l') else -1)
            q=(axes @ local @ axes.transposed()).to_quaternion()
            out[k]=out.get(r.parent[k],Q()) @ Q().slerp(q,weight)
    tail=channels(EAST,take)
    for i,k in enumerate(TAIL):
        q=sample(tail['tail'+str(i+1)])
        out[k]=out.get(r.parent[k],Q()) @ Q().slerp(q,weight)
    return out


def wing(b,xyz):
    local=np.asarray(xyz).copy()
    sign=np.sign(local[...,0])
    local[...,0]=abs(local[...,0])
    p=(local-[.32,1.95,.45])@WING_AXES.T
    p*=b.spec['wings']
    p+=[.074,-.123,-.096]
    p[...,0]*=sign
    return p*(b.height/1.704)+[0.,b.points['upperarm_l'][1],0.]


def tail_root(b):
    return b.points['pelvis']+np.array([0.,.013,-.055])*(b.height/1.704)


def horns(b,xyz):
    """Turn the curved pair upward at the temples; preserve their ridged profile."""
    x,y,z=np.asarray(xyz).T
    s=np.sign(x)
    u=(y-3.18)*.62+(2.016-z)*.785
    f=np.clip(u/.528,0.,1.)
    # Keep both original taper and relief. Broaden the base so that the
    # paired horns read outside the fringe from a three-quarter view.
    center=np.interp(f,[0.,.2,.4,.6,.8,1.],[.091,.109,.134,.148,.155,.157])
    band=1.+.085*np.sin(2.*np.pi*(7.2*f-.12))*(1.-ramp((f-.74)/.25))
    out=.081+.040*np.sin(f*np.pi)+.011*f+(abs(x)-center)*.85*band
    depth=((y-3.18)*.785-(2.016-z)*.62)*.69*band
    p=np.stack([s*out,.085+.345*u,.011-depth-.091*u],axis=-1)
    return p*(b.height/1.704)+b.points['head']


def import_branches(b,parent):
    fire=source(FIRE)
    b.branch_digests={k:sha256((ASSETS/(k+'.glb')).read_bytes()).hexdigest() for k in (FIRE,EAST)}
    def bone(name,a,c,par):
        assert par in parent and name not in parent
        b.points[name]=a
        b.ends[name]=c
        parent[name]=par
    # The source has eleven deforming joints per wing. Its fingers spread
    # from the hand. Keep their original names, side and parent chain.
    for idx,par in fire.order:
        name=fire.names[idx]
        if not name.startswith('wing_'):
            continue
        side=name[-1]
        s=1 if side=='l' else -1
        p=fire.names[par]
        begin=fire.bind[name]
        if 'finger' in name and name.endswith('b_'+side):
            end=np.array(TIPS[int(name[11])-1])*[s,1,1]
        elif 'hand' in name:
            end=np.array(begin)+[s*.19,.13,.21]
        else:
            end=fire.bind[fire.names[fire.nodes[idx]['children'][0]]]
        bone(name,wing(b,begin),wing(b,end),p if p.startswith('wing_') else 'spine_03')
    # The seven original axial joints are straightened in bind space. The
    # source's curved plume and individual ventral plates stay separate.
    positions=tail_root(b)+JOINTS[:,None]*[0.,0.,-b.spec['tail_m']]
    for i,k in enumerate(TAIL):
        bone(k,positions[i],positions[i+1],TAIL[i-1] if i else 'pelvis')
    for s,n in ((1,'l'),(-1,'r')):
        guide=horns(b,np.asarray([[s*.092,3.167,2.027],[s*.126,3.285,1.893],
                                  [s*.146,3.395,1.772],[s*.157,3.485,1.596]]))
        par='head'
        for k,start,end in zip(('horn_base_','horn_','horn_tip_'),guide,guide[1:]):
            bone(k+n,start,end,par)
            par=k+n
    assert len(parent)==66+22+7+6


def parts(src):
    names=[src.names[i] for i in src.doc['skins'][0]['joints']]
    for primitive in src.doc['meshes'][0]['primitives']:
        material=src.doc['materials'][primitive['material']]['name']
        v,j,w=[src.array(primitive['attributes'][k]) for k in ('POSITION','JOINTS_0','WEIGHTS_0')]
        tri=src.array(primitive['indices']).reshape(-1,3)
        yield material,v,np.array(names)[j],w,tri


def append(m,v,tri,w,mat,uv=None):
    if not len(tri):
        return
    # Keep the source's triangular surface and weld UV splits in the clay form.
    remap={i:m.vert(v[i],w[i],True) for i in np.unique(tri)}
    for f in tri:
        m.face([remap[i] for i in f],mat,uv[f] if uv is not None else None)


def main_horns(v,tri):
    # Use both connected primary horns, excluding all facial barbs.
    use=np.zeros(len(v),bool)
    for s in (-1,1):
        use[np.argmax(np.where(s*v[:,0]>0,v[:,1],-1))]=True
    while True:
        count=use.sum()
        use[tri[use[tri].any(1)]]=True
        if use.sum()==count:
            break
    return np.where(np.all(use[tri],axis=1))[0]


def textured(src,material,label,tint,level,base=False):
    """Pack the author's tileable maps unchanged. Never import a source scene."""
    import bpy
    from pathlib import Path
    from tempfile import TemporaryDirectory
    from mesh import mat
    definition=next(m for m in src.doc['materials'] if m['name']==material)
    shade=mat(label,tint,.88,True)
    tree=shade.node_tree
    bs=tree.nodes.get("Principled BSDF")
    def texture(item,normal,x,y):
        ref=src.doc['images'][src.doc['textures'][item['index']]['source']]
        view=src.doc['bufferViews'][ref['bufferView']]
        offset=view.get('byteOffset',0)
        data=src.data[offset:offset+view['byteLength']]
        assert ref['mimeType']=='image/jpeg' and data[:2].tobytes()==b'\xff\xd8'
        name=ref['name']+'.jpg'
        with TemporaryDirectory() as directory:
            path=Path(directory)/name
            path.write_bytes(data)
            image=bpy.data.images.load(str(path))
            if normal:
                image.colorspace_settings.name='Non-Color'
            image.pack()
            image.filepath_raw='//maps/'+name
            for packed in image.packed_files:
                packed.filepath=image.filepath_raw
        node=tree.nodes.new('ShaderNodeTexImage')
        node.location=(x,y)
        node.image=image
        return node.outputs['Color']
    bump=tree.nodes.new('ShaderNodeNormalMap')
    bump.location=(-350,-120)
    bump.inputs['Strength'].default_value=level
    tree.links.new(texture(definition['normalTexture'],True,-640,-110),bump.inputs['Color'])
    tree.links.new(bump.outputs['Normal'],bs.inputs['Normal'])
    if base:
        color=texture(definition['pbrMetallicRoughness']['baseColorTexture'],False,-640,260)
        tree.links.new(color,bs.inputs['Base Color'])
    return shade


def wing_mesh(b,rig,clay):
    from mesh import Mesh,mat
    wings=Mesh('Wings')
    pair=Mesh('Horns')
    for material,v,names,weights,tri in parts(source(FIRE)):
        if material=='Horn_Dark':
            subset=tri[main_horns(v,tri)]
            assert 400<len(subset)<3500
            src=source(FIRE)
            primitive=next(p for p in src.doc['meshes'][0]['primitives'] if
                           src.doc['materials'][p['material']]['name']==material)
            uv=src.array(primitive['attributes']['TEXCOORD_0']).copy()
            uv[:,1]=1.-uv[:,1]*.24
            w={}
            for i in np.unique(subset):
                x,y,z=v[i]
                t=np.clip(((y-3.18)*.62+(2.016-z)*.785)/.528,0.,1.)
                side='l' if x>0 else 'r'
                a,bend=ramp((t-.17)/.31),ramp((t-.56)/.33)
                w[i]=weights4([('horn_base_'+side,1.-a),('horn_'+side,a-bend),('horn_tip_'+side,bend)])
            shade=textured(src,material,'Horn porcelain','e2ddec',.72)
            append(pair,horns(b,v),subset,w,shade,uv)
            continue
        if material not in ('Scales','Membrane','Claw'):
            continue
        active=np.char.startswith(names,'wing_')
        select=(weights*active).sum(1)>.17
        if material!='Membrane':
            tri=tri[select[tri].all(1)]
        vs=wing(b,v)
        w={}
        for i in np.unique(tri):
            w[i]=weights4((k,u) for k,u in zip(names[i],weights[i]) if k.startswith('wing_'))
            if not w[i]:
                w[i]={'wing_arm_'+('l' if v[i,0]>0 else 'r'):1.}
        shade=mat('Wing membrane','aaa5c7',.84,True) if material=='Membrane' else clay
        append(wings,vs,tri,w,shade)
    wings.finish(rig)
    pair.finish(rig)


@lru_cache(maxsize=1)
def curve():
    src=source(EAST)
    nodes=np.asarray([[0.,1.13,-1.16]]+[list(src.bind['tail'+str(i)])for i in range(1,8)]
                     +[[-.30,1.663,-5.23],[-.26,1.85,-5.72]])
    # Smoothly parallel axes along the donor spine. Closest-point projection
    # below avoids slicing the scales at an angle as the spine bends in 3D.
    path=[]
    points=np.pad(nodes,((1,1),(0,0)),mode='edge')
    for a,b,c,d in zip(points,points[1:],points[2:],points[3:]):
        for t in np.linspace(0.,1.,24,endpoint=False):
            path.append(b+t*.5*((c-a)+t*((2*a-5*b+4*c-d)+t*(3*b-3*c+d-a))))
    points=np.asarray(path+[nodes[-1]])
    dist=np.r_[0.,np.cumsum(np.linalg.norm(np.diff(points,axis=0),axis=1))]
    tangent=np.gradient(points,axis=0)
    tangent/=np.linalg.norm(tangent,axis=1)[:,None]
    return points,dist,tangent


def straighten(b,verts,material):
    points,dist,direction=curve()
    a=points[:-1]
    edges=np.diff(points,axis=0)
    samples=[]
    for batch in np.array_split(verts,max(1,len(verts)//420)):
        rel=batch[:,None,:]-a
        u=np.clip((rel*edges).sum(2)/(edges**2).sum(1),0.,1.)
        offset=rel-edges*u[:,:,None]
        k=np.argmin((offset**2).sum(2),axis=1)
        t=u[np.arange(len(k)),k]
        side=offset[np.arange(len(k)),k]
        f=direction[k]+t[:,None]*(direction[k+1]-direction[k])
        f/=np.linalg.norm(f,axis=1)[:,None]
        right=np.cross(f,[0.,1.,0.])
        right/=np.linalg.norm(right,axis=1)[:,None]
        up=np.cross(right,f)
        arc=dist[k]+t*(dist[k+1]-dist[k])
        index=(arc-dist[19])/(dist[192]-dist[19])
        samples.append(np.column_stack([(right*side).sum(1),(up*side).sum(1),index]))
    x,y,u=np.concatenate(samples).T
    if material=='Mane':
        # Keep the small ridge and taper the tall end fan toward the point.
        cap=.29-.23*np.clip(u,0.,1.)
        extra=np.maximum(0.,y-cap)
        u+=.088*extra*np.clip((u-.76)/.21,0.,1.)
        y=np.minimum(cap,y)+.48*extra
        y*=1.-.18*np.clip((u-.72)/.28,0.,1.)
    size=(.328+.065*np.clip(u,0.,1.))*(b.height/1.704)
    return tail_root(b)+np.column_stack([x*size,y*size,-b.spec['tail_m']*u]),u


def dorsal_ridge(xyz,tri,u):
    """Keep only the connected dorsal spines, excluding the long plume at the tip."""
    adj=[set() for _ in xyz]
    for i,j,k in tri:
        adj[i].update((j,k))
        adj[j].update((k,i))
        adj[k].update((i,j))
    pending=set(range(len(xyz)))
    keep=np.zeros(len(xyz),bool)
    while pending:
        component=[pending.pop()]
        for i in component:
            connected=pending.intersection(adj[i])
            pending.difference_update(connected)
            component.extend(connected)
        ids=np.array(component)
        if len(ids)<20 or min(u[ids])>.87 or np.mean(u[ids])<.015:
            continue
        keep[ids]=True
        x,y,z=xyz[ids].T
        angle=np.arctan2(x.mean(),y.mean())
        sn,cs=np.sin(angle),np.cos(angle)
        lateral=x*cs-y*sn
        height=x*sn+y*cs
        station=u[ids]
        radius=np.interp(station,[0.,.3,.65,.87,.97,1.],[.103,.082,.053,.031,.016,.0])
        # Flatten the fringe into swept plates. The insertion remains below
        # the surface throughout the bend so that no spines float off.
        xyz[ids,0]=lateral*.83
        crest=.58-.28*ramp((station-.54)/.42)
        xyz[ids,1]=np.minimum(height,radius)+np.maximum(0.,height-radius)*crest
        xyz[ids,1]-=.004
    return tri[np.all(keep[tri],axis=1)]


def tail_mesh(b,rig,clay):
    from mesh import Mesh,mat
    tail=Mesh('Tail')
    centers=(JOINTS[1:]+JOINTS[:-1])*.5
    for material,v,names,w,tri in parts(source(EAST)):
        if material not in ('Scales','Plates','Mane'):
            continue
        active=(np.char.startswith(names,'tail')*w).sum(1)>.24
        tris=tri[np.all(active[tri],axis=1)]
        ids,inverse=np.unique(tris,return_inverse=True)
        xyz,u=straighten(b,v[ids],material)
        tri=inverse.reshape(-1,3)
        xyz-=tail_root(b)
        if material=='Mane':
            tri=dorsal_ridge(xyz,tri,u)
        elif material=='Plates':
            # The donor's belly twists around a coiled spine. Centre the
            # overlapping ventral plates on the straightened belly.
            angle=.93-.70*np.clip(u,0.,1.)
            sn,cs=np.sin(angle),np.cos(angle)
            x,y=xyz[:,0].copy(),xyz[:,1].copy()
            xyz[:,0]=x*cs-y*sn
            xyz[:,1]=x*sn+y*cs
        # A pointed end and continuous arc replace the donor's tufted tip.
        xyz[:,:2]*=(1.045-.96*ramp((u-.930)/.072))[:,None]
        xyz[:,1]+=.051*ramp((u-.895)/.108)
        uv=np.zeros((len(xyz),2))
        if material=='Scales':
            # Two tiles around the tail. A whole number of repeats keeps
            # the seam closed at the original UV split under the belly.
            uv[:,0]=np.arctan2(xyz[:,0],xyz[:,1])/np.pi
            uv[:,1]=1.-(1.58*u+1.46*u*u)
            edges=uv[tri,0]
            # Store loop UVs independently, even at a welded seam.
            loop=uv[tri].copy()
            across=np.ptp(edges,axis=1)>1.
            loop[across,:,0]+=2.*(edges[across]<0.)
        else:
            loop=uv[tri]
        xyz+=tail_root(b)
        influence=np.interp(u,centers,np.arange(len(centers)))
        skin=[]
        for f in influence:
            i=min(int(f),len(TAIL)-2)
            skin.append(weights4([(TAIL[i],1.-(f-i)),(TAIL[i+1],f-i)]))
        if material=='Scales':
            tint=textured(source(EAST),material,'Pearl scales','d6d2e2',.90,True)
        else:
            tint=mat('Tail '+material,'e2ddec' if material=='Mane' else 'c6c3d5')
        remap={i:tail.vert(xyz[i],skin[i],True) for i in np.unique(tri)}
        for f,tex in zip(tri,loop):
            tail.face([remap[i] for i in f],tint,tex)
    tail.finish(rig)


def copy_mesh(b,rig,clay):
    wing_mesh(b,rig,clay)
    tail_mesh(b,rig,clay)
