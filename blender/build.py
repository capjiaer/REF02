"""Bake the editable Mesh2Motion control rig into one game-ready GLB.

Run with Blender in background mode. The source rig and actions stay untouched.
"""
from pathlib import Path
import json
import math
import struct
import sys

import bpy
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from outfit import dress

ROOT = HERE.parent
SOURCE = ROOT / "assets/mesh2motion"
BUILD = ROOT / "build"
GLB = ROOT / "godot/assets/runner.glb"
TO_Y_UP = Matrix.Rotation(-math.pi / 2, 4, 'X')

# Output clip, source file, source frame range, playback seconds.
# Control layer supplies locomotion. Only residual motion stays on the pelvis.
CLIPS = [
    ("idle", "idle-subtle", 0, 62, 2.58),
    ("walk", "walk", 0, 40, .91),
    ("run", "sprint", 0, 20, .66),
    ("crouch_idle", "crouch-idle", 0, 88, 3.0),
    ("crouch_walk", "crouch-walk", 0, 60, 1.3),
    ("crawl", "crawl", 0, 40, 1.30),
    ("jump_start", "jump-start", 0, 13, .24),
    ("jump_air", "jump-air", 0, 75, 2.0),
    ("jump_land", "jump-land", 0, 29, .30),
    ("backflip", "backflip", 0, 60, 1.34),
    ("frontflip", "backflip", 56, 0, 1.25),
    ("vault", "climbup-1m_RM", 0, 14, .84),
    ("wall", "ledge-climb-up", 0, 66, 1.55),
    ("roll", "roll", 0, 40, 1.07),
    ("wave", "greeting", 0, 115, 2.1),
]


def curve(t, points):
    for (a, x), (b, y) in zip(points, points[1:]):
        if a <= t <= b:
            return x + (y - x) * (t - a) / (b - a)
    return points[-1][1]


def smooth(t, a, b):
    u = min(1.0, max(0.0, (t - a) / (b - a)))
    return u * u * (3 - 2 * u)


def source_frame(name, t, start, end):
    if name == "frontflip":
        return curve(t, [(0, 56), (.2, 40), (.72, 11), (1, 0)])
    if name == "vault":
        return curve(t, [(0, 0), (.25, 4), (.48, 8), (.73, 14), (1, 14)])
    return start + t * (end - start)


def offset(name, t, frame):
    """Remove displacement already applied by the physics controller, in metres."""
    if name in ("backflip", "frontflip"):
        h = curve(frame, [(0, 0), (11, 0), (14, .37), (18, .94), (22, 1.47),
                          (26, 1.77), (28, 1.79), (32, 1.57), (36, .92),
                          (40, 0), (60, 0)])
        return 0, -h
    if name == "wall":
        # The source ledge is 2.10 m. Keep hands fixed at the 1.85 m lip
        # while the legs fold, then move the feet onto the upper surface.
        lift = curve(t, [(0, 0), (.16, .38), (.32, .88), (.47, 1.45), (.64, 1.85), (1, 1.85)])
        shift = .2 * smooth(t, .30, .48) + .275 * smooth(t, .45, .72)
        # Leave room for the gloved palm above the visible top edge.
        y_adjust = -.176 * smooth(t, .01, .14) - .074 * smooth(t, .36, .55)
        return .098 - shift + .088 * smooth(t, .5, .86), -lift + y_adjust
    if name == "vault":
        # The climb action includes root motion. Recenter for the short rail.
        advance = curve(t, [(0, 0), (.47, .72), (.70, 1.27), (1, 2.12)])
        lift = 1.01 * min(t / .47, 1.0) * (1 - max(0, (t - .7) / .3) ** 2)
        return -advance, -lift - .066 * min(1, t / .2)
    return 0, 0


def load_actions(arm):
    # Load Action data blocks alone. Linked collections in the source animation
    # files point to the author's workstation and are unnecessary here.
    result = {}
    for _, source, *_ in CLIPS:
        if source in result:
            continue
        with bpy.data.libraries.load(str(SOURCE / (source + ".blend")), link=False) as (src, dst):
            if len(src.actions) != 1:
                raise ValueError(f"Expected one action in {source}: {src.actions}")
            dst.actions = list(src.actions)
        act = dst.actions[0]
        # This rig switches each arm between FK and IK on the armature itself.
        # Older IK clips omit those keys. Set the default in each action so that
        # manually switching clips in the saved .blend also releases the FK arms.
        slot = next(s for s in act.slots if s.identifier == 'OBRig')
        curves = act.layers[0].strips[0].channelbag(slot).fcurves
        defaults = {
            '["FK_L"]': (0,), '["FK_R"]': (0,),
            'pose.bones["DRV_root"].location': (0, 0, 0),
            'pose.bones["DRV_root"].rotation_quaternion': (1, 0, 0, 0),
            'pose.bones["DRV_head_tip"].rotation_quaternion': (1, 0, 0, 0),
            'pose.bones["DRV_hips"].rotation_quaternion': (1, 0, 0, 0),
        }
        for channel, values in defaults.items():
            for index, default in enumerate(values):
                if curves.find(channel, index=index) is None:
                    fc = curves.new(channel, index=index)
                    fc.keyframe_points.insert(0.0, default).interpolation = 'CONSTANT'
                    fc.update()
        act.use_fake_user = True
        result[source] = act
    arm.animation_data_create()
    return result


def sample(arm, action, frame, delta=(0, 0)):
    if arm.animation_data.action != action:
        # Unkeyed channels otherwise retain the previous clip's control pose.
        # In particular a climb's translated root must not leak into a roll.
        arm.animation_data.action = None
        for b in arm.pose.bones:
            b.matrix_basis = Matrix.Identity(4)
        arm.animation_data.action = action
        arm.animation_data.action_slot = next(s for s in action.slots if s.identifier == 'OBRig')
    bpy.context.scene.frame_set(int(frame), subframe=frame % 1)
    pose = {}
    for bone in arm.pose.bones:
        if not bone.bone.use_deform:
            continue
        local = bone.parent.matrix.inverted() @ bone.matrix if bone.parent else TO_Y_UP @ bone.matrix
        pos, quat, scale = local.decompose()
        # The jump source deliberately stretches both arms for balance. Lower
        # the shoulders and lead with the forearms for a more compact landing.
        if action.name in ('Jump_air', 'Jump_Start', 'Jump_Land') and bone.name.startswith(('upperarm_', 'lowerarm_')):
            side = 1 if bone.name.endswith('_l') else -1
            amount = {'Jump_air': 1.0, 'Jump_Start': smooth(frame, 4, 13),
                      'Jump_Land': 1.0 - smooth(frame, 0, 6)}[action.name]
            axis, angle = ('Y', 24) if bone.name.startswith('upper') else ('Z', -22)
            turn = Matrix.Rotation(math.radians(angle * side * amount), 3, axis).to_quaternion()
            basis = bone.parent.matrix.to_quaternion()
            quat = basis.inverted() @ turn @ basis @ quat
        if not bone.parent:
            if action.name != 'ClimbUp_1m_RM' and pos.length > .01:
                raise ValueError(f"Unexpected root offset in {action.name}: {pos}")
            pos.z += delta[0]
            pos.y += delta[1]
        pose[bone.name] = (pos, quat, scale)
    return pose


def bake(arm, actions, spec):
    name, source, start, end, seconds = spec
    steps = max(12, round(seconds * 36))
    poses = []
    for i in range(steps + 1):
        t = i / steps
        frame = source_frame(name, t, start, end)
        pose = sample(arm, actions[source], frame, offset(name, t, frame))
        if name == "vault" and t > .59:
            # Blend the step-up into an airborne descent instead of finishing
            # on an imaginary platform behind the thin rail.
            w = min(1, (t - .59) / .18)
            w = w * w * (3 - 2 * w)
            landing = sample(arm, actions['jump-land'], max(0, (t - .89) * 64))
            for key, (p, q, s) in pose.items():
                pp, qq, ss = landing[key]
                pose[key] = (p.lerp(pp, w), q.slerp(qq, w), s.lerp(ss, w))
        poses.append(pose)
    return poses


class Asset:
    """Keep Blender's meshes, materials, inverse binds and skin; add named clips."""
    def __init__(self, path):
        raw = path.read_bytes()
        size = struct.unpack_from('<I', raw, 12)[0]
        self.doc = json.loads(raw[20:20 + size])
        self.data = bytearray(raw[28 + size:])
        self.nodes = {n.get('name'): i for i, n in enumerate(self.doc['nodes'])}
        self.doc['animations'] = []

    def floats(self, rows):
        width = len(rows[0])
        index = len(self.doc['bufferViews'])
        chunk = struct.pack('<' + 'f' * width * len(rows), *(v for row in rows for v in row))
        self.doc['bufferViews'].append(dict(buffer=0, byteOffset=len(self.data), byteLength=len(chunk)))
        self.data.extend(chunk)
        kind = 'SCALAR' if width == 1 else f'VEC{width}'
        attr = dict(bufferView=index, componentType=5126, count=len(rows), type=kind)
        if width == 1:
            attr.update(min=rows[0], max=rows[-1])
        self.doc['accessors'].append(attr)
        return len(self.doc['accessors']) - 1

    def animate(self, name, seconds, poses):
        times = self.floats([[seconds * i / (len(poses)-1)] for i in range(len(poses))])
        endpoints = self.floats([[0], [seconds]])
        samplers, channels = [], []
        for key in poses[0]:
            node = self.nodes[key]
            for field, kind in enumerate(('translation', 'rotation', 'scale')):
                rows = []
                for pose in poses:
                    val = pose[key][field]
                    if kind == 'rotation':
                        row = [val.x, val.y, val.z, val.w]
                        if rows and sum(a*b for a, b in zip(row, rows[-1])) < 0:
                            row = [-x for x in row]
                    else:
                        row = list(val)
                    rows.append(row)
                # Keep the first and last sample of static tracks. They are
                # needed to reset the pose when blending two different clips.
                if all(max(abs(a-b) for a,b in zip(r,rows[0])) < 1e-5 for r in rows):
                    rows = [rows[0], rows[-1]]
                timer = endpoints if len(rows) == 2 else times
                channels.append(dict(sampler=len(samplers), target=dict(node=node, path=kind)))
                samplers.append(dict(input=timer, output=self.floats(rows), interpolation='LINEAR'))
        self.doc['animations'].append(dict(name=name, samplers=samplers, channels=channels))

    def save(self, path):
        self.doc['buffers'][0]['byteLength'] = len(self.data)
        meta = json.dumps(self.doc, separators=(',', ':')).encode()
        meta += b' ' * (-len(meta) % 4)
        header = struct.pack('<4sIIII', b'glTF', 2, 28 + len(meta) + len(self.data), len(meta), 0x4E4F534A)
        temp = BUILD / 'pending.glb'
        temp.write_bytes(header + meta + struct.pack('<I4s', len(self.data), b'BIN\x00') + self.data)
        temp.replace(path)


def build():
    BUILD.mkdir(exist_ok=True)
    GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE / "rig-human.blend"), load_ui=False, use_scripts=False)
    arm = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
    body = next(o for o in bpy.context.scene.objects if o.type == 'MESH' and o.find_armature() == arm)
    if bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    body.data.validate()
    extras = dress(arm, body)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in [arm, body, *extras]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    base = BUILD / 'bind.glb'
    bpy.ops.export_scene.gltf(filepath=str(base), export_format='GLB', use_selection=True,
                             export_apply=True, export_def_bones=True, export_influence_nb=8,
                             export_skins=True, export_animations=False, export_rest_position_armature=True)
    result = Asset(base)
    actions = load_actions(arm)
    for spec in CLIPS:
        name, source, _, _, seconds = spec
        poses = bake(arm, actions, spec)
        result.animate(name, seconds, poses)
        print('CLIP', name, len(poses), 'frames')
    sample(arm, actions['idle-subtle'], 0)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = 62
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BUILD / 'runner.blend'), check_existing=False)
    result.save(GLB)
    print('BUILT', GLB)


if __name__ == '__main__':
    build()
