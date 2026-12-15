"""Create portable, scale-accurate Blender references from the Godot rig."""
import hashlib
import json
import math
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'build' / 'views'
LIB = ROOT / 'godot' / 'library' / 'creatures'
AXES = {
    'front': ('正面 · Num 1', (0, -1, 0)),
    'side': ('右视 · Num 3', (1, 0, 0)),
    'back': ('背面 · Ctrl Num 1', (0, 1, 0)),
}


def prepare(folder):
    meta = json.loads((folder / 'reference.json').read_bytes())
    profile = meta['profile']
    geometry = json.loads((LIB / 'measurements' / (profile + '.json')).read_bytes())
    digest = hashlib.sha256((LIB / 'humanoid' / (profile + '.glb')).read_bytes()).hexdigest()
    assert meta['body_sha256'] == geometry['body_sha256'] == digest, folder
    assert meta['pose'] == 'rest' and set(meta['views']) == set(AXES)
    assert meta['viewport_px'][0] == meta['viewport_px'][1] > 0
    assert folder.name == profile + ('_full' if meta['extensions'] else '')
    return meta


def make_reference(folder, meta):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.unit_settings.system = 'METRIC'
    scene.unit_settings.scale_length = 1
    scene['profile'] = meta['profile']
    scene['body_sha256'] = meta['body_sha256']
    scene['tail_pose'] = meta.get('tail_pose', '')
    scene['pixels_per_metre'] = meta['pixels_per_metre']
    refs = bpy.data.collections.new('三视图 · 正交视图可见')
    scene.collection.children.link(refs)
    size = meta['viewport_px'][0] / meta['pixels_per_metre']
    for key, (label, _) in AXES.items():
        view = meta['views'][key]
        image = bpy.data.images.load(str(folder / (key + '.png')))
        if list(image.size) != meta['viewport_px']:
            raise ValueError('Incorrect image dimensions in ' + image.filepath)
        image.pack()
        image.filepath = '//' + key + '.png'
        obj = bpy.data.objects.new(label, None)
        refs.objects.link(obj)
        obj.empty_display_type = 'IMAGE'
        obj.data = image
        obj.empty_display_size = size
        obj.empty_image_offset = (-.5, -.5)
        obj.empty_image_depth = 'BACK'
        obj.empty_image_side = 'FRONT'
        obj.show_empty_image_orthographic = True
        obj.show_empty_image_perspective = False
        obj.show_empty_image_only_axis_aligned = True
        obj.hide_select = True
        obj['projection'] = key
        # Inverse model spin, then transform the Godot XY film plane to
        # Blender XZ. Keep the side view's horizontal camera displacement.
        rot = Matrix.Rotation(-math.radians(view['yaw_degrees']), 3, 'Z') @ Matrix.Rotation(math.pi/2, 3, 'X')
        obj.rotation_euler = rot.to_euler()
        obj.location = rot.col[0] * view['center_x_m'] + Vector((0, 0, view['center_height_m'])) - rot.col[2] * 1.7
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type != 'VIEW_3D':
                continue
            space = area.spaces.active
            region = space.region_3d
            region.view_distance = 2.85
            region.view_location = (0, 0, .94)
            region.view_rotation = Matrix.Rotation(math.pi / 2, 3, 'X').to_quaternion()
            region.view_perspective = 'ORTHO'
            space.overlay.show_floor = False
            space.overlay.show_cursor = False
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / 'reference.blend'), compress=True,
                                relative_remap=False)


def check_saved(folder, meta):
    bpy.ops.wm.open_mainfile(filepath=str(folder / 'reference.blend'), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    assert scene['body_sha256'] == meta['body_sha256'] and scene.unit_settings.scale_length == 1
    assert {o['projection'] for o in scene.objects} == set(AXES) and len(scene.objects) == 3
    for obj in scene.objects:
        key = obj['projection']
        view = meta['views'][key]
        image = obj.data
        assert image.packed_file and bytes(image.packed_file.data) == (folder / (key + '.png')).read_bytes()
        assert list(image.size) == meta['viewport_px'] and obj.empty_image_side == 'FRONT'
        assert obj.show_empty_image_only_axis_aligned and not obj.show_empty_image_perspective
        assert abs(obj.empty_display_size * meta['pixels_per_metre'] - image.size[0]) < .001
        basis = obj.matrix_world.to_3x3()
        normal = Vector(AXES[key][1])
        assert (normal - basis.col[2]).length < 1.e-5 and abs(basis.col[1].z - 1) < 1.e-5
        assert abs(obj.location.z - view['center_height_m']) < 1.e-5
        assert abs(obj.location.dot(basis.col[0]) - view['center_x_m']) < 1.e-5
        assert obj.location.dot(normal) < -1.
    print('REFERENCE_OK', folder.name, '3 packed orthographic views')


if __name__ == '__main__':
    registry = json.loads((LIB / 'index.json').read_bytes())
    for name in [*registry['order'], 'dragonkin_full']:
        work = OUT / name
        data = prepare(work)
        make_reference(work, data)
        check_saved(work, data)
    print('REFERENCES_OK')
