"""Skinned geometry only. Takes are generated separately by the motion baker."""
import bpy
from body import LIBRARY
from rig import SOURCES
from mesh import gray_body


def build_model(body,rig):
    gray_body(body,rig)
    rig.show_in_front = False
    rig.hide_render = True
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH':
            assert obj.parent==rig
            assert all(v.groups for v in obj.data.vertices)
    rig.hide_render = False
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            area.spaces.active.overlay.show_bones=False
            area.spaces.active.shading.color_type='MATERIAL'
    directory = SOURCES/'models'
    directory.mkdir(parents=True,exist_ok=True)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(directory/(body.key+'.blend')),compress=True)
    out = LIBRARY/'creatures'/'humanoid'
    out.mkdir(parents=True,exist_ok=True)
    path = out/(body.key+'.glb')
    status = bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',
                export_apply=False,export_animations=False,export_yup=True,export_morph=True,
                export_skins=True, export_all_influences=False, export_materials='EXPORT',
                export_texcoords=True, export_normals=True, export_tangents=True,export_extras=False,
                export_image_format='AUTO', export_try_sparse_sk=True)
    assert 'FINISHED' in status
    print('MODEL',body.key, path.stat().st_size,flush=True)
    return path
