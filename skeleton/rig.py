"""Neutral armatures with optional, named extensions. No game-specific controls."""
import json
import math
from pathlib import Path
import bpy
from mathutils import Matrix, Vector
from body import HERE, LIBRARY

BASE = json.loads((HERE/'source/reference.json').read_bytes())
NAMES = [b['name'] for b in BASE['bones']]
PARENTS = {b['name']: NAMES[b['parent']] if b['parent'] >= 0 else None for b in BASE['bones']}
Y_UP = Matrix.Rotation(-math.pi/2, 3, 'X')
Z_UP = Y_UP.transposed()
SOURCES = HERE / "blend"


def xyz(v):
    return [round(float(a), 7) for a in v]


def blueprints(body):
    parent = PARENTS.copy()
    if body.winged:
        from dragon import import_branches
        import_branches(body, parent)
    body.parents = parent


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.unit_settings.system = 'METRIC'
    scene.render.fps = 60


def make_rig(body):
    blueprints(body)
    data = bpy.data.armatures.new(body.key+'_skeleton')
    obj = bpy.data.objects.new('Armature', data)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    data.display_type = 'OCTAHEDRAL'
    data.show_axes = False
    main = data.collections.new("Human • 66")
    fingers = data.collections.new("Fingers")
    extra = data.collections.new("Extensions") if body.winged else None
    bpy.ops.object.mode_set(mode='EDIT')
    for name, parent in body.parents.items():
        bone = data.edit_bones.new(name)
        bone.head = Z_UP @ Vector(body.points[name])
        bone.tail = Z_UP @ Vector(body.ends[name])
        if parent:
            bone.parent = data.edit_bones[parent]
            if (bone.parent.tail-bone.head).length < 1.e-5:
                bone.use_connect = True
        normal = Vector((0,0,1))
        if abs((bone.tail-bone.head).normalized().dot(normal)) > .90:
            normal = Vector((0,-1,0))
        bone.align_roll(normal)
        if name not in PARENTS:
            extra.assign(bone)
        elif name.split('_')[0] in {'index','middle','thumb','ring','pinky'}:
            fingers.assign(bone)
        else:
            main.assign(bone)
    bpy.ops.object.mode_set(mode='OBJECT')
    for bone in data.bones:
        bone.color.palette = ('THEME03' if bone.name not in PARENTS else
                              'THEME04' if bone.name.endswith('_l') else
                              'THEME01' if bone.name.endswith('_r') else 'THEME09')
    obj['core'] = 'humanoid66'
    obj['profile'] = body.key
    obj['height_m'] = body.height
    obj['extension_count'] = len(body.parents)-66
    assert len(data.bones) == len(body.parents)
    for k, v in body.parents.items():
        b = data.bones[k]
        assert (b.parent.name if b.parent else None) == v
        assert (Y_UP @ b.head_local-Vector(body.points[k])).length < .00002
    return obj


def viewport():
    from mathutils import Quaternion
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            r = area.spaces.active.region_3d
            r.view_location = (0., 0., .93)
            r.view_rotation = Quaternion((1.,0.,0.),math.pi*.5)
            r.view_distance = 3.08
            r.view_perspective = 'ORTHO'
            area.spaces.active.overlay.show_floor = False
            area.spaces.active.overlay.show_cursor = False
            area.spaces.active.shading.color_type = 'MATERIAL'


def save_bones(body, rig):
    viewport()
    directory = SOURCES/'rigs'
    directory.mkdir(parents=True,exist_ok=True)
    assert len(bpy.context.scene.objects) == 1 and rig.type == 'ARMATURE'
    bpy.ops.wm.save_as_mainfile(filepath=str(directory/(body.key+'.blend')), compress=True)
    manifest = LIBRARY / 'creatures' / 'rigs'
    manifest.mkdir(parents=True, exist_ok=True)
    bones = [dict(name=k, parent=p, start=xyz(body.points[k]), end=xyz(body.ends[k]))
             for k,p in body.parents.items()]
    (manifest/(body.key+'.json')).write_text(json.dumps({
        'profile': body.key, 'core': 'humanoid66', 'units': 'm', 'up': 'Y', 'front': '+Z',
        'extension_sha256': getattr(body,'branch_digests',{}), 'bones': bones}, indent=2)+'\n', encoding='utf-8')
    print('RIG', body.key, len(bones), 'height', round(body.height,3), flush=True)
