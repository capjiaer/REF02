"""Read the CC0 reference armature and local animation bake, never the render mesh.

Store parent-relative motion in character axes, independent of any target bind
rotation. Space is metres, right-handed, Y up, facing +Z. Quaternion order xyzw.
"""
import hashlib
import json
import math
from pathlib import Path
import struct

import bpy
from mathutils import Matrix, Quaternion, Vector

HERE = Path(__file__).resolve().parent
DATA = HERE / "source"
REFERENCE = HERE.parent / "assets/mesh2motion/rig-human.blend"
RUNNER = HERE.parent / "godot/assets/runner.glb"
Y_UP = Matrix.Rotation(-math.pi / 2, 3, 'X')


def vec3(v):
    return [round(x, 8) for x in v]


def rotation(xyzw):
    return Quaternion((xyzw[3], *xyzw[:3])).normalized()


def reference():
    with bpy.data.libraries.load(str(REFERENCE), link=False) as (available, added):
        added.armatures = list(available.armatures)
    arm, = [r for r in added.armatures if r and len(r.bones) > 100]
    bones = [b for b in arm.bones if b.use_deform]
    names = [b.name for b in bones]
    assert len(names) == 66 and names[0] == "root"
    entries = []
    for b in bones:
        parent = names.index(b.parent.name) if b.parent else -1
        assert parent < len(entries)
        entries.append(dict(name=b.name, parent=parent, start=vec3(Y_UP @ b.head_local),
                            end=vec3(Y_UP @ b.tail_local), up=vec3(Y_UP @ b.z_axis)))
    return entries


def build():
    entries = reference()
    raw = RUNNER.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:20+size])
    data = memoryview(raw)[28+size:]
    nodes = doc["nodes"]
    joints = doc["skins"][0]["joints"]
    index = {nodes[i]["name"]: i for i in joints}
    parents = {child: i for i, n in enumerate(nodes) for child in n.get("children", [])}
    assert set(index) == {b["name"] for b in entries}
    ids = [index[b["name"]] for b in entries]
    for i, b in enumerate(entries):
        if b["parent"] >= 0:
            assert ids[b["parent"]] == parents[ids[i]]
    root = index["root"]
    hip = index["pelvis"]
    assert nodes[root]["children"] == [hip]
    local = {i: rotation(nodes[i].get("rotation", [0, 0, 0, 1])) for i in ids}
    world = {}
    for i in ids:
        world[i] = (world[parents[i]] @ local[i] if i != root else local[i]).normalized()
    pelvis = world[root] @ Vector(nodes[hip]["translation"])

    def rows(i, width):
        a = doc["accessors"][i]
        buf = doc["bufferViews"][a["bufferView"]]
        if a["componentType"] != 5126 or "byteStride" in buf or "sparse" in a:
            raise ValueError("Expected packed float samples from blender/build.py")
        start = buf.get("byteOffset", 0) + a.get("byteOffset", 0)
        return list(struct.iter_unpack("<" + "f"*width, data[start:start+a["count"]*width*4]))

    motion = bytearray()
    clips = {}
    for action in doc["animations"]:
        tracks = {}
        clocks = {}
        for c in action["channels"]:
            target = c["target"]
            i, key = target["node"], target["path"]
            sampler = action["samplers"][c["sampler"]]
            if key == "scale" or (key == "translation" and i not in [root, hip]):
                continue
            assert sampler.get("interpolation", "LINEAR") == "LINEAR"
            clocks[sampler["input"]] = rows(sampler["input"], 1)
            tracks[i, key] = rows(sampler["output"], 4 if key == "rotation" else 3)
        times = max(clocks.values(), key=len)
        n = len(times)
        duration = times[-1][0]
        assert all(abs(t[0] - duration*k/(n-1)) < 1e-5 for k, t in enumerate(times))
        assert all(v == times or len(v) == 2 for v in clocks.values())
        clips[action["name"]] = dict(frames=n, seconds=round(duration, 6), offset=len(motion)//4)

        def read(i, key, frame):
            values = tracks[i, key]
            if len(values) == n:
                return values[frame]
            assert len(values) == 2 and max(abs(a-b) for a, b in zip(*values)) < 2e-5
            return values[0]

        prior = {}
        for k in range(n):
            root_rot = rotation(read(root, "rotation", k))
            move = (Vector(read(root, "translation", k)) +
                    root_rot @ Vector(read(hip, "translation", k)) - pelvis)
            motion.extend(struct.pack("<3f", *move))
            for i in ids:
                q = rotation(read(i, "rotation", k))
                if i == root:
                    q = Quaternion()
                else:
                    basis = root_rot if i == hip else world[parents[i]]
                    q = (basis @ q @ world[i].inverted()).normalized()
                if i in prior and q.dot(prior[i]) < 0:
                    q.negate()
                prior[i] = q
                motion.extend(struct.pack("<4f", q.x, q.y, q.z, q.w))
    assert len(clips) == 15
    result = dict(version=1, unit="m", up="Y", forward="+Z", bones=entries,
                  reference_pelvis=vec3(pelvis), clips=clips,
                  glb_sha256=hashlib.sha256(raw).hexdigest(),
                  source_sha256=hashlib.sha256(REFERENCE.read_bytes()).hexdigest(),
                  motion_sha256=hashlib.sha256(motion).hexdigest())
    DATA.mkdir(parents=True, exist_ok=True)
    (DATA / "reference.json").write_text(json.dumps(result, indent=2)+"\n", encoding="utf-8")
    (DATA / "motion.bin").write_bytes(motion)
    print("FOUNDATION", len(entries), "joints", len(clips), "motions", len(motion), "bytes")


if __name__ == "__main__":
    build()
