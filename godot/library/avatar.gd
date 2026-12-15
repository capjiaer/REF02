extends RefCounted
## An animation library is addressed from its skeleton. Character names never enter tracks.
const FOLDER := "res://library/"
static var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER+"creatures/index.json"))
static var people: Array = registry.order

static func title(id: String) -> String:
    return registry.profiles[id].name

const CLAY = preload("res://library/clay.gdshader")

const INK = preload("res://library/ink.gdshader")
const IRIS = preload("res://library/iris.gdshader")
const TRIM := [&"Hair", &"Brows", &"Lashes"]
static var with_tail:="--tail" in OS.get_cmdline_user_args()
static var detailed := "--detailed" in OS.get_cmdline_user_args()

static func _plain(model: Node3D) -> void:
    # Keep the smooth volume behind the lids so the sockets stay filled.
    # Use a single matte finish on the mannequin and the dragon anatomy.
    var clay:=ShaderMaterial.new()
    clay.shader=CLAY
    clay.set_shader_parameter("tone",Color("c4c5c7"))
    clay.set_shader_parameter("edge",.30)
    for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        if mesh.name in TRIM:
            mesh.hide()
            continue
        for surface in mesh.mesh.get_surface_count():
            var mat:=clay
            if mesh.name in [&"Tail",&"Horns"]:
                var src:=mesh.mesh.surface_get_material(surface) as BaseMaterial3D
                if src and src.normal_enabled and src.normal_texture:
                    mat=clay.duplicate() as ShaderMaterial
                    mat.set_shader_parameter("relief",src.normal_texture)
                    mat.set_shader_parameter("strength",src.normal_scale)
            mesh.set_surface_override_material(surface,mat)

static func shade(model: Node3D) -> void:
    if not detailed:
        _plain(model)
        return
    var eye := ShaderMaterial.new()
    eye.shader = IRIS
    var winged := model.find_child("Wings",true,false)!=null
    if winged:
        eye.set_shader_parameter("iris_color",Color("998fc3"))
        eye.set_shader_parameter("pupil_scale",Vector2(.238,.408))
    else:
        eye.set_shader_parameter("iris_color",Color("878999"))
        eye.set_shader_parameter("deep_color",Color("363744"))
    var outline := ShaderMaterial.new()
    outline.shader = INK
    outline.set_shader_parameter("line", Color("4e516e"))
    for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        for surface in mesh.mesh.get_surface_count():
            if mesh.name==&"Eyes":
                mesh.set_surface_override_material(surface,eye)
                continue
            var src := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
            var clay := ShaderMaterial.new()
            clay.shader = CLAY
            if src:
                clay.set_shader_parameter("tone",src.albedo_color)
                if src.normal_enabled and src.normal_texture:
                    clay.set_shader_parameter("relief",src.normal_texture)
                    clay.set_shader_parameter("strength",src.normal_scale)
                if mesh.name == &"Tail" and src.albedo_texture:
                    clay.set_shader_parameter("tone",Color("e3e0ef"))
                    clay.set_shader_parameter("scale_tint",src.albedo_texture)
                    clay.set_shader_parameter("engraving",0.57)
            if mesh.name in [&"Brows", &"Lashes"]:
                clay.set_shader_parameter("edge",0.12)
            if mesh.name in [&"Mannequin", &"Horns", &"Hair", &"Tail"]:
                clay.next_pass = outline
            mesh.set_surface_override_material(surface,clay)

## Use identical, reproducible landmarks in both the fitting room and PNGs.
## The tail would point directly into the rear camera in the raw bind pose.
static func reference_pose(animation: AnimationPlayer,show_extensions: bool) -> void:
    var sk:=animation.get_parent() as Skeleton3D
    var rotations: Dictionary={}
    if with_tail and show_extensions and sk.find_bone(&"tail_tip")>=0:
        animation.play(&"idle",0.)
        animation.seek(0.,true)
        for i in sk.get_bone_count():
            if sk.get_bone_name(i).begins_with("tail_"):
                rotations[i]=sk.get_bone_pose_rotation(i)
    animation.stop()
    sk.reset_bone_poses()
    for i in rotations:
        sk.set_bone_pose_rotation(i,rotations[i])

static func make(id: String) -> Node3D:
    if id not in people:
        push_error("生物库中没有 "+id)
        return null
    var path := FOLDER+"creatures/humanoid/"+id+".glb"
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    if document.append_from_file(path,state)!=OK:
        push_error("无法打开生物模型 "+path)
        return null
    var model := document.generate_scene(state)
    shade(model)
    var tail:=model.find_child("Tail",true,false) as MeshInstance3D
    if tail:tail.visible=with_tail
    var sk: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
    var clips := load(FOLDER+"motions/"+id+".res") as AnimationLibrary
    if not clips or clips.get_meta("expected_bones")!=sk.get_bone_count() or clips.get_meta("profile","")!=id or clips.get_meta("body_sha256","")!=FileAccess.get_sha256(path) or clips.get_meta("catalog_sha256","") != FileAccess.get_sha256(FOLDER+"motions/humanoid.json"):
        model.free()
        push_error("动作绑定与骨架不符 "+id)
        return null
    var player := AnimationPlayer.new()
    player.name = "Performance"
    player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
    sk.add_child(player)
    player.root_node = ^".."
    player.add_animation_library(&"",clips)
    model.set_meta("profile",id)
    model.set_meta("expression",preload("res://library/expression.gd").new(model,detailed))
    return model
