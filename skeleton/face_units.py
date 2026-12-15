"""MakeHuman CC0 Faceunits 01, transferred through the same fitted proxy."""
from functools import lru_cache

import bpy
import numpy as np

from body import SOURCE
from rig import Z_UP

DIRECTORY=SOURCE/'targets/faceunits'
PARTS={'Mannequin':('eyeBlink','mouthSmile','browDown'),
       'Brows':('browDown',),'Lashes':('eyeBlink','browDown')}


@lru_cache(maxsize=6)
def unit(name):
    values=np.loadtxt(DIRECTORY/(name+'.target'))
    return values[:,0].astype(int),values[:,1:]*.1


def keys(body,label,order,correspondence=None):
    """Preserve left/right shapes for tools and future expression tracks."""
    result={}
    for prefix in PARTS[label]:
        for side in ('Left','Right'):
            name=prefix+side
            idx,delta=unit(name)
            offsets=np.zeros_like(body.v)
            offsets[idx]=delta*body.face_scale
            if correspondence is not None:
                indices,factors=correspondence
                offsets=np.einsum('ij,ijk->ik',factors,offsets[indices])
            offsets=offsets[order]
            if np.max(np.abs(offsets))>1.e-6:
                result[name]=offsets
    return result


def apply(obj,shapes):
    """Evaluate the same subdivision and rim on basis and targets.

    Blender's glTF apply-modifiers switch otherwise discards shape keys.
    Evaluate before Armature, preserving UVs and vertex groups. No edits to
    bind joints, triangle order or topology are allowed during a morph.
    """
    if not shapes:
        return
    raw=obj.data
    base=np.empty((len(raw.vertices),3),dtype='f')
    raw.vertices.foreach_get('co',base.ravel())
    graph=bpy.context.evaluated_depsgraph_get()
    graph.update()
    clean=bpy.data.meshes.new_from_object(obj.evaluated_get(graph),
                                          preserve_all_data_layers=True,depsgraph=graph)
    deltas={}
    for name,shift in shapes.items():
        coords=base+np.asarray(shift@np.array(Z_UP).T,dtype='f')
        raw.vertices.foreach_set('co',coords.ravel())
        raw.update()
        graph.update()
        evaluated=obj.evaluated_get(graph)
        mesh=evaluated.to_mesh()
        assert len(clean.vertices)==len(mesh.vertices),(name,'topology changed')
        positions=np.empty((len(mesh.vertices),3),dtype='f')
        mesh.vertices.foreach_get('co',positions.ravel())
        evaluated.to_mesh_clear()
        deltas[name]=positions
    obj.modifiers.clear()
    obj.data=clean
    old=raw.name
    bpy.data.meshes.remove(raw)
    clean.name=old
    obj.shape_key_add(name='Basis',from_mix=False)
    basis=np.empty((len(clean.vertices),3),dtype='f')
    clean.vertices.foreach_get('co',basis.ravel())
    for name,positions in deltas.items():
        assert np.isfinite(positions).all() and np.max(abs(positions-basis))<.035,name
        key=obj.shape_key_add(name=name,from_mix=False)
        key.data.foreach_set('co',positions.ravel())
        key.value=0.
    clean.update()
