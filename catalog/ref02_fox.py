"""Create an editable centimetre-to-metre copy of the REF02 test fox."""
import hashlib
from pathlib import Path
import bpy

folder = Path(__file__).resolve().parent
source = folder/'models/ref02_fox.glb'
assert hashlib.sha256(source.read_bytes()).hexdigest() == 'd97044e701822bac5a62696459b27d7b375aada5de8574ed4362edbba94771f7'
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.fps = 30
bpy.ops.import_scene.gltf(filepath=str(source),import_pack_images=True)
root = bpy.data.objects.new('REF02 · 赤狐 · cm → m',None)
for obj in list(bpy.context.scene.objects):
    if obj.parent is None:
        obj.parent=root
bpy.context.scene.collection.objects.link(root)
root.scale=(.01,.01,.01)
root.empty_display_size=.05
root['来源']='Khronos Fox · PixelMannen · tomkranis · AsoboStudio · scurest · CC BY 4.0'
root['许可']='https://creativecommons.org/licenses/by/4.0/'
actions={a.name:a for a in bpy.data.actions}
assert set(actions)=={'Survey','Walk','Run'}, list(actions)
for name,label in [('Survey','观察'),('Walk','行走'),('Run','奔跑')]:
    act=actions[name]
    act.use_fake_user=True
    act.asset_mark()
    act.asset_data.description='REF02 · 赤狐 · '+label
    act.asset_data.tags.new(label)
    act['中文名称']=label
rig,=[o for o in bpy.context.scene.objects if o.type=='ARMATURE']
rig.animation_data.action=actions['Walk']
bpy.context.scene.frame_start=0
bpy.context.scene.frame_end=int(actions['Walk'].frame_range.y)
bpy.context.scene.frame_set(0)
bpy.context.view_layer.objects.active=rig
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        region=area.spaces.active.region_3d
        region.view_distance=2.55
        region.view_location=(0.,0.,.35)
bpy.ops.file.pack_all()
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(folder/'blend/ref02_fox.blend'),compress=True)
print('FOX_OK', len(rig.data.bones),list(actions))
