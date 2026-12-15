extends SceneTree
# Run via godot --headless --path . --script res://library/tools/extract.gd
# Regenerates the library from the exchange GLBs. The profiles are hand-authored.
const SOURCES := {
    "humanoid": "res://REF02.glb",
    "quadruped": "res://library/sources/Fox.glb",
}
const DIR := "res://library/"
var errors := 0

func _initialize() -> void:
    for subdir in ["motions","rigs","skins"]:
        DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR+subdir))
    for family in SOURCES:
        _extract(family, SOURCES[family])
    quit(errors)

func _save(what: Resource, file: String, flags := 0) -> void:
    var err := ResourceSaver.save(what, DIR+file, flags)
    if err != OK:
        errors += 1
        push_error("Cannot write "+file+" "+error_string(err))

func _extract(family: String, path: String) -> void:
    var source := (load(path) as PackedScene).instantiate()
    root.add_child(source)
    var arm := source.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
    var player := source.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
    var skeleton := Skeleton3D.new()
    skeleton.name = "Skeleton3D"
    for i in arm.get_bone_count():
        var index := skeleton.add_bone(arm.get_bone_name(i))
        skeleton.set_bone_parent(index,arm.get_bone_parent(i))
        skeleton.set_bone_rest(index,arm.get_bone_rest(i))
    skeleton.reset_bone_poses()
    var raw_rig := PackedScene.new()
    assert(raw_rig.pack(skeleton)==OK)
    _save(raw_rig,"rigs/"+family+".tscn")
    var lib := AnimationLibrary.new()
    var old_path := String(player.get_node(player.root_node).get_path_to(arm))
    for clip in player.get_animation_list():
        var anim := player.get_animation(clip).duplicate(true) as Animation
        if family=="quadruped": anim.loop_mode = Animation.LOOP_LINEAR
        # Retain native names after the importer removes the _Loop suffix.
        if family=="humanoid" and clip==&"Slide": anim.loop_mode = Animation.LOOP_LINEAR
        for i in anim.get_track_count():
            var previous := anim.track_get_path(i)
            var sub := String(previous.get_concatenated_subnames())
            if String(previous.get_concatenated_names())!=old_path or skeleton.find_bone(sub)<0:
                push_error("Incompatible track "+String(previous))
                errors+=1
                continue
            anim.track_set_path(i,NodePath("Skeleton3D:"+sub))
        lib.add_animation(clip,anim)
    _save(lib,"motions/"+family+".res",ResourceSaver.FLAG_COMPRESS)
    if family=="humanoid":
        _save(preload("res://library/links/flow_clips.gd").make(lib),"motions/flow.res",ResourceSaver.FLAG_COMPRESS)
    var body := Node3D.new()
    body.name = "Skin"
    for source_mesh in arm.find_children("*","MeshInstance3D",true,false):
        var mi := MeshInstance3D.new()
        mi.name = source_mesh.name
        mi.mesh = source_mesh.mesh.duplicate(true)
        mi.skin = source_mesh.skin.duplicate(true)
        mi.transform = source_mesh.transform
        body.add_child(mi)
        mi.skeleton = NodePath("../..")
        mi.owner = body
    var skin_package := PackedScene.new()
    assert(skin_package.pack(body)==OK)
    _save(skin_package,"skins/"+family+".scn",ResourceSaver.FLAG_COMPRESS)
    print("Extracted ",family,"  joints=",skeleton.get_bone_count(),"  clips=",lib.get_animation_list().size(),"  meshes=",body.get_child_count())
    body.free()
    skeleton.free()
    source.free()
