"""Geometry and material helpers for fitted, detachable skinned parts."""
from collections import defaultdict
import bpy
import numpy as np
from mathutils import Vector
from mannequin import PARTS, form, fitted
from body import ramp, weights4
from rig import Z_UP
import face_units




def rgb(hexcode):
    def linear(c):
        return c/12.92 if c<.04045 else ((c+.055)/1.055)**2.4
    return tuple(linear(v/255) for v in bytes.fromhex(hexcode.lstrip('#')))+(1.,)


def mat(name, tint, rough=.60, two=False):
    found = bpy.data.materials.get(name)
    if found:
        return found
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = rgb(tint)
    m.use_backface_culling = not two
    nodes = m.node_tree.nodes
    bs = nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = m.diffuse_color
    bs.inputs['Metallic'].default_value = 0.
    bs.inputs['Roughness'].default_value = rough
    return m


class Mesh:
    def __init__(self,name):
        self.name=name
        self.v,self.w,self.faces,self.uv,self.materials,self.indices = [],[],[],[],[],[]
        self.cache={}

    def vert(self,p,w,weld=False):
        if weld:
            key = tuple(round(float(x),6) for x in p)
            index = self.cache.get(key)
            if index is not None:
                return index
            self.cache[key]=len(self.v)
        self.v.append(tuple(p))
        self.w.append({w:1.} if isinstance(w,str) else w)
        return len(self.v)-1

    def face(self,indices,material,uv=None):
        indices = tuple(indices)
        if len(set(indices)) < len(indices):
            return
        if material not in self.materials:
            self.materials.append(material)
        self.indices.append(self.materials.index(material))
        self.faces.append(indices)
        if uv is not None:
            self.uv.extend(uv)

    def obj_part(self,geo,weights,material,accept=None,replace=None):
        v,tex,faces,polys,groups = geo
        remap={}
        for f,uv,g in zip(faces,polys,groups):
            if accept and not accept(f,g):
                continue
            for i in f:
                if i not in remap:
                    remap[i]=self.vert(v[i],weights[i] if not isinstance(weights,str) else weights)
            m = material if replace is None else replace(f,g)
            self.face([remap[i] for i in f],m,tex[list(uv)] if len(uv)==len(f) else None)
        return np.asarray(list(remap),dtype=int)

    def finish(self,rig,subdiv=0,edge=.0,shapes=None):
        if not self.faces:
            raise ValueError('Empty geometry '+self.name)
        data = bpy.data.meshes.new(self.name)
        data.from_pydata([Z_UP @ Vector(p) for p in self.v], [], self.faces)
        for m in self.materials:
            data.materials.append(m)
        data.polygons.foreach_set('material_index',np.array(self.indices,dtype=np.int32))
        data.polygons.foreach_set('use_smooth',np.ones(len(self.faces),dtype=np.bool_))
        if self.uv:
            assert len(self.uv)==len(data.loops)
            layer = data.uv_layers.new(name='Surface')
            layer.uv.foreach_set('vector',np.array(self.uv,dtype=np.float32).ravel())
        data.update()
        obj = bpy.data.objects.new(self.name,data)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = rig
        verts = defaultdict(lambda:defaultdict(list))
        for i,w in enumerate(self.w):
            if not w:
                raise ValueError(f'{self.name} missing weight at {self.v[i]}')
            for bone,amount in w.items():
                assert bone in rig.data.bones,bone
                verts[bone][round(amount,6)].append(i)
        for bone,items in verts.items():
            group = obj.vertex_groups.new(name=bone)
            for w,ids in items.items():
                group.add(ids,w,'REPLACE')
        if subdiv:
            sub = obj.modifiers.new('Surface','SUBSURF')
            sub.levels = sub.render_levels = subdiv
            sub.boundary_smooth = 'PRESERVE_CORNERS'
        if edge:
            shell = obj.modifiers.new('Edge','SOLIDIFY')
            shell.thickness = edge
            shell.offset = -1.
        face_units.apply(obj,shapes)
        deform = obj.modifiers.new('Skeleton','ARMATURE')
        deform.object = rig
        deform.use_deform_preserve_volume = False
        return obj



def face_part(body,rig,label,path,tint,subdiv=0,thickness=0.):
    geo,src,f=fitted(body,next((PARTS/path).glob('*.mhclo')))
    m=Mesh(label)
    order=m.obj_part(geo,'head',mat(label+' clay',tint,.86,two=True))
    return m.finish(rig,subdiv,thickness,face_units.keys(body,label,order,(src,f)))


def eyes(body,rig):
    geo,_,_=fitted(body,PARTS/'eyes/high-poly/high-poly.mhclo')
    v=geo[0]
    eye=v[v[:,0]>0.]
    center=eye[eye[:,2].argmax()]
    radius=np.ptp(eye[:,0])*(.233 if body.winged else .183)
    center=center.copy()
    center[1]-=.00065
    # Local frontal UVs on the curved MakeHuman eye geometry. Both
    # eyes share an origin and scale, even after applying head targets.
    uv=np.column_stack([(v[:,0]-np.sign(v[:,0])*center[0]),v[:,1]-center[1]])/(2.*radius)+.5
    geo=(v,uv,geo[2],geo[2],geo[4])
    white=mat('Porcelain','f1f2f4')
    iris=mat('Iris','767588')
    pupil=mat('Pupil','36374b')
    def shade(f,g):
        p=v[list(f)].mean(0)
        dist=np.linalg.norm([abs(p[0])-center[0],p[1]-center[1]])
        if dist<radius and p[2]>center[2]-.0045:
            if np.linalg.norm([p[0]-np.sign(p[0])*center[0]+.0019,p[1]-center[1]-.0022])<.00135:
                return white
            return pupil if dist<radius*.47 or dist>radius*.86 else iris
        return white
    m=Mesh('Eyes')
    m.obj_part(geo,'head',white,replace=shade)
    m.finish(rig)
    face_part(body,rig,'Brows','eyebrows/eyebrow005','a5a1b7' if body.winged else '878593',1)
    if body.winged:
        lashes(body,rig)


def lashes(body,rig):
    """Follow the existing eyelid loops. Taper the lower stroke of the
    fitted CC0 lashes toward the inner corner and keep the upper fringe."""
    geo,src,coeff=fitted(body,next((PARTS/'eyelashes/stylized').glob('*.mhclo')))
    v=geo[0]
    groups=[set() for _ in v]
    for f in geo[2]:
        for i in f:
            groups[i].update(f)
    pieces=[]
    remaining=set(range(len(v)))
    while remaining:
        todo=[remaining.pop()]
        part=[]
        while todo:
            i=todo.pop()
            part.append(i)
            for j in groups[i]:
                if j in remaining:
                    todo.append(j)
                    remaining.remove(j)
        pieces.append(np.asarray(part))
    assert len(pieces)==4
    split=sorted(pieces,key=lambda ids:v[ids,1].mean())
    lower=set()
    for order,ids in enumerate(split):
        x=np.abs(v[ids,0])
        y=v[ids,1].copy()
        t=(x-x.min())/np.ptp(x)
        distance=np.abs(x[:,None]-x[None,:])
        if order<2:
            lower.update(ids)
            high=np.max(y[None,:]-.55*distance,axis=1)
            v[ids,1]=high+(y-high)*(.12+.15*t)
        else:
            low=np.min(y[None,:]+.60*distance,axis=1)
            v[ids,1]=low+(y-low)*(.66+.32*t)
    upper_mat=mat('Upper lashes','514b68',.86,two=True)
    lower_mat=mat('Lower lashes','928ca4',.86,two=True)
    m=Mesh('Lashes')
    order=m.obj_part(geo,'head',upper_mat,replace=lambda f,g:lower_mat if f[0] in lower else upper_mat)
    m.finish(rig,1,.00014,face_units.keys(body,m.name,order,(src,coeff)))


def long_hair(body,rig):
    """CC0 long hairstyle, attached to head, neck and upper spine only."""
    with np.load(PARTS/'hair/long.npz') as source:
        pts=source['v'].astype(float)
        faces=source['faces']
    x,y,z=pts.T
    nape=ramp((.18-y)/.40)
    ends=ramp((.35-y)/1.35)
    locks=ramp((z+.13)/.17)*ramp((abs(x)-.15)/.13)
    length=.95-y
    height=body.height+.029-.239*length-.087*ends
    side=x*(.322+.038*nape)+.009*np.sin(4.5*y+1.5)*ends
    depth=.280*z-.054+nape*(.110*locks-.018*(1.-locks))
    # Place the fringe above the eye line and part it slightly off centre.
    front=ramp((z-.30)/.18)
    tips=ramp((.73-y)/.26)
    slope=(.5+.5*np.cos(26.*x-.245))**1.9
    height+=front*(.004+.007*np.sin(x*18.+.38)-tips*(.0015+.022*slope))
    side+=front*(-.013+.012*(.60-y)+.022*tips)
    depth+=front*(.006+.002*np.cos(x*38.+.6))
    # Broaden the lower mass as it falls around the folded wings. Shift
    # opposing locks differently so the nape keeps the donor's centre part.
    side*=1.+.06*ends+.035*nape*np.sin(y*6.+.45)
    height+=.010*ends*np.sin(12.*x-1.)*nape
    v=np.column_stack([side,height,depth])
    a=ramp((1.54-height)/.155)
    b=ramp((1.48-height)/.18)
    weights=[weights4([('head',1.-i),('neck_01',i*(1.-j)),('spine_03',i*j)]) for i,j in zip(a,b)]
    m=Mesh('Hair')
    m.obj_part((v,None,faces,[()]*len(faces),['']*len(faces)),weights,mat('Pearl hair','e6e3f1',.86,True))
    m.finish(rig)


def gray_body(body,rig):
    """Continuous skinned fitting surface, separate rigid facial details."""
    clay=mat('Gray clay','c3c4cb',.88,two=True)
    geo,weights=form(body)
    torso=Mesh('Mannequin')
    order=torso.obj_part(geo,weights,clay)
    keys=face_units.keys(body,torso.name,order,getattr(body,'proxy_mapping',None))
    torso.finish(rig,subdiv=1,shapes=keys)
    eyes(body,rig)
    if body.winged:
        from dragon import copy_mesh
        long_hair(body,rig)
        copy_mesh(body,rig,clay)
