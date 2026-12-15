"""Rebuild independent wardrobe and creature samples in background Blender."""
import hashlib
import json
from pathlib import Path
import sys

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "sources"
M2M = SRC / "mesh2motion"
OUT = ROOT / "models"
BLEND = ROOT / "blend"
sys.path.insert(0, str(ROOT))
from motions import transfer

# Use source scene playback ranges. The shark and kaiju actions have extra
# working keys outside the loop. Bird and snake contain more than one slot.
CREATURES = {
    "fox": ("Walk", 0, 23, 24),
    "horse": ("Trot", 0, 21, 30),
    "bird": ("Flap", 0, 14, 24),
    "dragon": ("Fly Flap", 0, 32, 24),
    "iguana": ("Walk", 0, 50, 24),
    "kaiju": ("Walk", 0, 92, 24),
    "shark": ("Swim Horizontal", 1, 33, 24),
    "snake": ("Side winding", 0, 45, 30),
    "spider": ("Walk", 0, 24, 24),
}


def verify():
    records = json.loads((SRC / "sources.json").read_text(encoding="utf8"))["files"]
    for name, record in records.items():
        if hashlib.sha256((SRC / name).read_bytes()).hexdigest() != record["sha256"]:
            raise ValueError("Changed source file: " + name)
    print("Verified", len(records), "source checksums", flush=True)


def select(arm, meshes):
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.object.select_all(action='DESELECT')
    for obj in [arm, *meshes]:
        obj.hide_set(False)
        obj.hide_select = False
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm


def save_scene(name):
    # Frame a usable first view in the saved file, without changing user defaults.
    graph = bpy.context.evaluated_depsgraph_get()
    corners = []
    for obj in bpy.context.scene.objects:
        if obj.type == 'MESH' and obj.visible_get() and obj.find_armature():
            evaluated = obj.evaluated_get(graph)
            corners.extend(evaluated.matrix_world @ Vector(p) for p in evaluated.bound_box)
    low = Vector(tuple(min(p[i] for p in corners) for i in range(3)))
    high = Vector(tuple(max(p[i] for p in corners) for i in range(3)))
    extent = high - low
    front = Vector((0.36, -1.0, 0.16) if name in ("male", "female") else (-1.0, -0.68, 0.41))
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            space = area.spaces.active
            space.region_3d.view_location = (low + high) * 0.5
            space.region_3d.view_rotation = front.to_track_quat('Z', 'Y')
            space.region_3d.view_distance = max(extent.x, extent.y, 1.8 * extent.z)
            space.region_3d.view_perspective = 'ORTHO'
            space.shading.type = 'MATERIAL'
            space.overlay.show_floor = False
            space.overlay.show_axis_x = space.overlay.show_axis_y = False
            space.overlay.show_relationship_lines = False
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND / (name + ".blend")), check_existing=False,
                               compress=True, relative_remap=True)


def export(key, arm, meshes, creature=False):
    select(arm, meshes)
    print("Exporting", key, len(meshes), "meshes", flush=True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUT / (key + ".glb")), export_format='GLB', use_selection=True,
        export_apply=True, export_def_bones=creature, export_influence_nb=8,
        export_skins=True, export_rest_position_armature=True, export_animations=True,
        export_animation_mode='ACTIVE_ACTIONS' if creature else 'ACTIONS',
        export_anim_single_armature=True, export_frame_range=creature,
        export_force_sampling=creature, export_anim_slide_to_zero=creature,
        export_nla_strips_merged_animation_name=CREATURES[key][0] if creature else "Motion")
    if 'FINISHED' not in result:
        raise RuntimeError("Export failed: " + key)


def creature(key):
    label, first, last, fps = CREATURES[key]
    src = M2M / "rigs"
    path = src / f"rig-{key}.blend"
    if key == "iguana":
        # Repair missing targets before the dependency graph evaluates this rig.
        bpy.ops.wm.read_factory_settings(use_empty=True)
        with bpy.data.libraries.load(str(path), link=False) as (available, added):
            added.collections = ["Rig", "Bone Shapes"]
        for collection in added.collections:
            bpy.context.scene.collection.children.link(collection)
        bpy.context.view_layer.layer_collection.children["Bone Shapes"].exclude = True
    else:
        bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    sc = bpy.context.scene
    arm = next(o for o in sc.objects if o.type == 'ARMATURE')
    meshes = [o for o in sc.objects if o.type == 'MESH' and o.find_armature() == arm]
    if key == "iguana":
        # The iguana has no rear ankle bone. Both feet already copy the tip
        # of the correct shin. Drop only the obsolete fox-template constraint.
        for side in ("l", "r"):
            foot = arm.pose.bones["DRV_back_leg_foot_" + side]
            assert any(c.type == 'COPY_LOCATION' and c.subtarget == "DRV_back_leg_lower_" + side
                       and c.head_tail == 1 and not c.mute for c in foot.constraints)
            for c in list(foot.constraints):
                if c.type == 'COPY_LOCATION' and c.subtarget == "DRV_back_leg_ankle_" + side:
                    foot.constraints.remove(c)
        # The unreferenced packed image belongs to the fox. This mesh has
        # no colour map. Give the sample a plain green clay material instead.
        for image in list(bpy.data.images):
            if image.packed_file and hashlib.sha256(image.packed_file.data).hexdigest() == (
                "61c8b109ee7f8bf262791933380fafb1465f7b51cbe6472c2d21eff0b31f83a1"
            ):
                bpy.data.images.remove(image, do_unlink=True)
        mat = meshes[0].data.materials[0]
        mat.diffuse_color = (0.135, 0.38, 0.20, 1)
        mat.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = mat.diffuse_color
    for mesh in meshes:
        mesh.data.validate()
    # Resolve the external texture references from this snapshot only.
    for image in bpy.data.images:
        if image.source == 'FILE' and not image.packed_file:
            texture = M2M / "3d-models" / Path(image.filepath).name
            if not texture.is_file():
                raise ValueError(image.filepath)
            image.filepath = str(texture)
            image.reload()
            image.pack()
            image.filepath_raw = bpy.path.relpath(str(texture), start=str(BLEND))
            for packed in image.packed_files:
                packed.filepath = image.filepath_raw
    # Do not follow absolute library links in the upstream animation projects.
    motion, = (src / key).glob("animation-*.blend")
    with bpy.data.libraries.load(str(motion), link=False) as (available, added):
        if label not in available.actions:
            raise ValueError(str(available.actions))
        added.actions = [label]
    act = added.actions[0]
    act.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = act
    arm.animation_data.action_slot = max(act.slots, key=lambda s: sum(
        len(b.fcurves) for layer in act.layers for strip in layer.strips
        for b in strip.channelbags if b.slot == s))
    sc.frame_start, sc.frame_end, sc.render.fps = first, last, fps
    sc.frame_set(first)
    select(arm, meshes)
    save_scene(key)
    export(key, arm, meshes, True)


def load_part(path, master=None):
    old = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(path), bone_heuristic='BLENDER', import_pack_images=False)
    added = [o for o in bpy.context.scene.objects if o not in old]
    arm, = [o for o in added if o.type == 'ARMATURE']
    pieces = [o for o in added if o.type == 'MESH' and o.find_armature() == arm]
    if len(arm.data.bones) != 65 or not pieces:
        raise ValueError("Unexpected skin at " + str(path))
    if master is None:
        return arm, pieces
    for bone in arm.data.bones:
        dest = master.data.bones[bone.name]
        delta = bone.matrix_local - dest.matrix_local
        if max(abs(val) for row in delta for val in row) > 0.0001:
            raise ValueError("Bind mismatch: " + bone.name)
    for mesh in pieces:
        mesh.parent = master
        for mod in mesh.modifiers:
            if mod.type == 'ARMATURE':
                mod.object = master
    bpy.data.objects.remove(arm, do_unlink=True)
    return master, pieces


def group(name, objects, hidden=False):
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    for o in objects:
        for prior in list(o.users_collection):
            prior.objects.unlink(o)
        collection.objects.link(o)
    if hidden:
        bpy.context.view_layer.layer_collection.children[name].exclude = True


def human(key):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.fps = 36
    arm, peasant = load_part(SRC / "outfits" / (key.title() + "_Peasant.gltf"))
    _, ranger = load_part(SRC / "outfits" / (key.title() + "_Ranger.gltf"), arm)
    _, face = load_part(SRC / "heads" / (key + ".glb"), arm)
    _, hair = load_part(SRC / "heads" / (key + "-hair.glb"), arm)
    # A mesh and a bone both called Head prompt Godot to invent Head_2.
    # Keep the 65 shared joint names identical to the training rig.
    next(o for o in face if o.name == "Head").name = "Face"
    arm.data.bones["Head"].name = "head"
    if any(o.vertex_groups.get("Head") for o in [*peasant, *ranger, *face, *hair]):
        raise ValueError("Head vertex group was not renamed with its bone")
    chosen = "Hair_Man_SidePart" if key == "male" else "Hair_Knot"
    style = next(h for h in hair if h.name == chosen)
    for h in hair:
        if h != style:
            bpy.data.objects.remove(h, do_unlink=True)
    # Only imported render meshes belong in this sample, no importer helper shapes.
    for o in list(bpy.data.objects):
        if o.type == 'MESH' and not o.find_armature():
            bpy.data.objects.remove(o, do_unlink=True)
    for col in list(bpy.data.collections):
        if col.name.startswith("glTF_not_exported") and not col.objects:
            bpy.data.collections.remove(col)
    arm.data.display_type = 'STICK'
    moves = transfer(arm, ROOT.parent / "godot/assets/runner.glb")
    arm.animation_data_create()
    arm.animation_data.action = moves["walk"]
    arm.animation_data.action_slot = moves["walk"].slots[0]
    sc.frame_start, sc.frame_end = 0, round(moves["walk"].frame_range[1])
    sc.frame_set(0)
    export(key + "-peasant", arm, [*face, style, *peasant])
    export(key + "-ranger", arm, [*face, *ranger])
    group("01  Shared", [arm, *face])
    group("02  Peasant + hair", [*peasant, style])
    group("03  Ranger + hood", ranger, hidden=True)
    select(arm, [])
    # Clothing maps are shared by both projects. Keep their relative paths.
    for image in bpy.data.images:
        if image.source == 'FILE' and not image.packed_file:
            image.filepath = bpy.path.relpath(image.filepath, start=str(BLEND))
    sc.frame_set(0)
    save_scene(key)


if __name__ == "__main__":
    verify()
    for path in (BLEND, OUT):
        path.mkdir(exist_ok=True)
    requested = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    for key in requested or [*CREATURES, "male", "female"]:
        if key in ("male", "female"):
            human(key)
        else:
            creature(key)
