"""Map this project's sampled humanoid GLB to an independently proportioned T-pose.

Blender's local animation is relative to rest. A glTF rotation already includes
the local bind rotation. Conjugate the rest-relative motion into the new bone's
axes so the same motion is performed in character space. Never copy limb lengths.
"""
from pathlib import Path
import json
import math
import struct

import bpy
from mathutils import Quaternion, Vector


def quat(v):
    return Quaternion((v[3], *v[:3])).normalized()


def add_curve(bag, path, count, frames, values):
    for axis in range(count):
        curve = bag.fcurves.new(path, index=axis)
        keys = curve.keyframe_points
        keys.add(len(frames))
        keys.foreach_set("co", [x for t, v in zip(frames, values) for x in (t, v[axis])])
        for key in keys:
            key.interpolation = 'LINEAR'
        curve.update()


def transfer(arm, source: Path):
    """Read the local runner build, whose accessors are tightly packed floats."""
    raw = source.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:20+size])
    binary = memoryview(raw)[28+size:]
    nodes = doc["nodes"]
    joints = doc["skins"][0]["joints"]
    parents = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    index = {nodes[i]["name"]: i for i in joints}
    rest = [quat(n.get("rotation", [0, 0, 0, 1])) for n in nodes]
    convert = Quaternion((1, 0, 0), math.pi / 2)

    def world(i):
        return (world(parents[i]) if i in parents else convert) @ rest[i]

    def rows(i, width):
        acc = doc["accessors"][i]
        buf = doc["bufferViews"][acc["bufferView"]]
        if acc["componentType"] != 5126 or "byteStride" in buf or "sparse" in acc:
            raise ValueError("Expected the project's packed float animation")
        offset = buf.get("byteOffset", 0) + acc.get("byteOffset", 0)
        return struct.iter_unpack("<" + "f" * width, binary[offset:offset+width*4*acc["count"]])

    # Quaternius 'Head' corresponds to the runner's 'head'. Its terminal
    # 'head_leaf' has no equivalent in the outfit. All other parents must agree.
    mapping = {}
    for bone in arm.data.bones:
        i = index[bone.name.lower()]
        if parents[i] != (index[bone.parent.name.lower()] if bone.parent else parents[index["root"]]):
            raise ValueError("Different hierarchy at " + bone.name)
        dest = bone.matrix_local.to_quaternion()
        mapping[i] = (arm.pose.bones[bone.name], dest.inverted() @ world(i))
    if set(joints) - set(mapping) != {index["head_leaf"]}:
        raise ValueError("Unexpected humanoid joint set")

    fps = bpy.context.scene.render.fps
    actions = {}
    for clip in doc["animations"]:
        action = bpy.data.actions.new(clip["name"])
        action.use_fake_user = True
        slot = action.slots.new("OBJECT", arm.name)
        strip = action.layers.new("Motion").strips.new(type='KEYFRAME')
        bag = strip.channelbags.new(slot)
        # These clips are in place. The runner stores the controller correction
        # on the root and the opposing motion on the pelvis. Fold both into the
        # pelvis so importers that omit constant tracks cannot leave a stale
        # root offset behind when another clip follows a climb.
        root = index["root"]
        hips = arm.data.bones["pelvis"].matrix_local
        axes = hips.to_quaternion()
        channels = {c["target"]["path"]: clip["samplers"][c["sampler"]]
                    for c in clip["channels"] if c["target"]["node"] == root}
        turns = [convert @ quat(q) @ world(root).inverted() for q in rows(channels["rotation"]["output"], 4)]
        if (any(abs(q.dot(turns[0])) < 0.999999 for q in turns)
                or nodes[root]["children"] != [index["pelvis"]]
                or arm.data.bones["root"].head_local.length > 1e-5):
            raise ValueError("Expected a single fixed root orientation per clip")
        turn = turns[0]
        offsets = [convert @ Vector(t) for t in rows(channels["translation"]["output"], 3)]
        if all(v.length < 1e-5 for v in offsets):
            offsets = []
        for channel in clip["channels"]:
            target = channel["target"]
            i, field = target["node"], target["path"]
            if i not in mapping or i == root or field == "scale":
                continue
            pb, basis = mapping[i]
            sampler = clip["samplers"][channel["sampler"]]
            frames = [t[0] * fps for t in rows(sampler["input"], 1)]
            if field == "rotation":
                rotations = []
                pb.rotation_mode = 'QUATERNION'
                for r in rows(sampler["output"], 4):
                    q = (basis @ rest[i].inverted() @ quat(r) @ basis.inverted()).normalized()
                    if pb.name == "pelvis":
                        q = axes.inverted() @ turn @ axes @ q
                    if rotations and q.dot(rotations[-1]) < 0:
                        q.negate()
                    rotations.append(q)
                add_curve(bag, pb.path_from_id("rotation_quaternion"), 4, frames, rotations)
            elif field == "translation" and pb.name == "pelvis":
                origin = Vector(nodes[i].get("translation", (0, 0, 0)))
                if offsets and channels["translation"]["input"] != sampler["input"]:
                    raise ValueError("Root and pelvis sample times must agree")
                locs = []
                for j, r in enumerate(rows(sampler["output"], 3)):
                    point = turn @ (hips.translation + world(root) @ (Vector(r) - origin))
                    if offsets:
                        point += offsets[j]
                    locs.append(axes.inverted() @ (point - hips.translation))
                add_curve(bag, pb.path_from_id("location"), 3, frames, locs)
        actions[clip["name"]] = action
    return actions
