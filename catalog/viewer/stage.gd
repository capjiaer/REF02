extends Node3D
## A review stage, isolated from the controller and collision in the training project.
const Models = preload("res://models.gd")
const FRAMING := {
	# centre, vertical span, yaw, elevation, floor y
	"male": [Vector3(0, 0.93, 0), 2.32, 23, 9, -0.023],
	"female": [Vector3(0, 0.93, 0), 2.32, 23, 9, -0.024],
	"ref02_fox": [Vector3(0,.37,-.105),1.66,-51,12,-.027],
	"fox": [Vector3(0, 0.8, -0.30), 2.63, -56, 15, -0.015],
	"horse": [Vector3(0, 1.02, 0.12), 2.92, -56, 12, -0.012],
	"iguana": [Vector3(0, 0.28, -0.70), 2.48, -62, 26, -0.012],
	"bird": [Vector3(0, 1.50, 0), 3.88, -35, 15, -0.05],
	"dragon": [Vector3(0, 2.60, -0.66), 6.93, -38, 16, -0.04],
	"kaiju": [Vector3(0, 1.00, -0.97), 3.48, -54, 14, -0.025],
	"shark": [Vector3(0, 0.18, -0.90), 4.30, -56, 20, -1.48],
	"snake": [Vector3(-0.43, 0.1, -0.20), 2.94, -42, 45, -0.039],
	"spider": [Vector3(-0.06, 0.42, -0.04), 2.65, -30, 26, -0.055],
}

var camera := Camera3D.new()
var ground := MeshInstance3D.new()
var studio := ShaderMaterial.new()
var current_id: String
var current: Node3D
var skeleton: Skeleton3D
var player: AnimationPlayer
var motion := ""
var ranger := false
var ranger_legs := false
var hood := true
var pauldrons := true
var playing := true
var slow := false
var yaw := 0.0
var pitch := 0.0
var zoom := 1.0
var shift := Vector3.ZERO
var _models := {}


func _ready() -> void:
	var ambient := Environment.new()
	ambient.background_mode = Environment.BG_COLOR
	ambient.background_color = Color("9cabb2")
	ambient.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.ambient_light_color = Color("ecf4ff")
	ambient.ambient_light_energy = 0.59
	ambient.tonemap_mode = Environment.TONE_MAPPER_ACES
	ambient.tonemap_white = 2.25
	ambient.ssao_enabled = true
	ambient.ssao_radius = 0.32
	ambient.ssao_intensity = 1.25
	ambient.ssao_detail = 0.6
	var world := WorldEnvironment.new()
	world.environment = ambient
	add_child(world)
	_light(Vector3(-4.2, 7, 4.5), Color("fff0df"), 1.68, true)
	_light(Vector3(4.5, 2.0, 1.4), Color("d3e6ff"), 0.39)
	_light(Vector3(2.6, 3.4, -4.7), Color("fff9ea"), 0.99)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 110
	add_child(camera)
	camera.current = true
	var plane := PlaneMesh.new()
	plane.size = Vector2(240, 240)
	studio.shader = preload("res://studio.gdshader")
	plane.material = studio
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)


func _light(at: Vector3, tint: Color, energy: float, shadow := false) -> void:
	var light := DirectionalLight3D.new()
	add_child(light)
	light.position = at
	light.look_at(Vector3.ZERO)
	light.light_color = tint
	light.light_energy = energy
	light.shadow_enabled = shadow
	light.directional_shadow_max_distance = 36
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.shadow_opacity = 0.86
	light.shadow_blur = 2.1
	light.shadow_bias = 0.025
	light.shadow_normal_bias = 0.65
	light.light_angular_distance = 0.0


func _actor(id: String) -> Node3D:
	if _models.has(id):
		return _models[id]
	var human := Models.is_human(id)
	var model := Models.load_model(id + ("-peasant" if human else ""))
	if model == null:
		return null
	if human:
		# Both source files are standalone. Only borrow the second costume's
		# meshes. All pieces must use the same rest pose and joint ordering.
		var other := Models.load_model(id + "-ranger")
		if other == null:
			model.free()
			return null
		var dest: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		var src: Skeleton3D = other.find_children("*", "Skeleton3D", true, false)[0]
		for i in dest.get_bone_count():
			if dest.get_bone_name(i) != src.get_bone_name(i) or not dest.get_bone_rest(i).is_equal_approx(src.get_bone_rest(i)):
				push_error("服装骨架不一致 " + id)
				other.free()
				model.free()
				return null
		for item: MeshInstance3D in other.find_children("*", "MeshInstance3D", true, false):
			if "_Ranger_" in item.name:
				item.owner = null
				item.reparent(dest, false)
				item.owner = model
				item.skeleton = NodePath("..")
		other.free()
		# These hair atlases are grayscale. Tint just the viewer's material.
		for item: MeshInstance3D in model.find_children("Hair_*", "MeshInstance3D", true, false):
			var hair := item.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
			hair.albedo_color = Color("614239") if id == "male" else Color("603628")
			item.set_surface_override_material(0, hair)
	_models[id] = model
	add_child(model)
	return model


func choose(id: String) -> bool:
	var next := _actor(id)
	if not next:
		return false
	var preserve := Models.is_human(current_id) and Models.is_human(id)
	var phase := normalized_time() if preserve else 0.0
	if current:
		current.visible = false
	current = next
	current.visible = true
	current_id = id
	skeleton = current.find_children("*", "Skeleton3D", true, false)[0]
	player = current.find_children("*", "AnimationPlayer", true, false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	dress()
	var clip := "walk" if Models.is_human(id) else str(player.get_animation_list()[0])
	play_clip(motion if preserve else clip, phase)
	if not preserve:
		reset_view()
	return true


func dress() -> void:
	if not Models.is_human(current_id):
		return
	for item: MeshInstance3D in current.find_children("*", "MeshInstance3D", true, false):
		var key := str(item.name)
		# Keep each trouser hem with its matching boot and each sleeve with
		# its shoulder. The two kits have different cuts at those seams.
		if "_Legs" in key or "_Feet" in key:
			item.visible = ("_Ranger_" in key) == ranger_legs
		elif "_Peasant_" in key:
			item.visible = not ranger
		elif "_Ranger_" in key:
			item.visible = ranger
			if "_Head_Hood" in key:
				item.visible = ranger and hood
			elif "_Acc_Pauldron" in key:
				item.visible = ranger and pauldrons
		elif key.begins_with("Hair_"):
			item.visible = not (ranger and hood)


func play_clip(key: String, phase := 0.0) -> void:
	motion = key
	player.stop()
	skeleton.reset_bone_poses()
	player.get_animation(key).loop_mode = Animation.LOOP_LINEAR
	player.play(key, 0)
	player.advance(0)
	seek(phase)
	update_view()


func seek(t: float) -> void:
	player.seek(clampf(t, 0, 0.99999) * player.current_animation_length, true)


func normalized_time() -> float:
	return player.current_animation_position / player.current_animation_length if player else 0.0


func _process(delta: float) -> void:
	if player and playing:
		player.advance(minf(delta, 0.05) * (0.35 if slow else 1.0))


func reset_view() -> void:
	yaw = deg_to_rad(FRAMING[current_id][2])
	pitch = deg_to_rad(FRAMING[current_id][3])
	zoom = 1.0
	shift = Vector3.ZERO
	update_view()


func update_view() -> void:
	var setup: Array = FRAMING[current_id]
	var focus: Vector3 = setup[0]
	var span: float = setup[1]
	ground.position.y = setup[4]
	if Models.is_human(current_id):
		match motion:
			"crouch_idle", "crouch_walk":
				focus.y = 0.58
				span = 1.82
			"crawl":
				focus.y = 0.38
				span = 1.95
			"wall":
				ground.position.y = -0.43
				span = 3.15
			"jump_start", "jump_air", "jump_land", "vault", "backflip", "frontflip", "roll":
				ground.position.y = -0.245
				span = 2.82
	studio.set_shader_parameter("center", Vector2(focus.x, focus.z))
	studio.set_shader_parameter("radius", 0.87 if Models.is_human(current_id) else span * 0.63)
	studio.set_shader_parameter("softness", 0.4 if current_id in ["bird", "shark", "dragon"] else 1.0)
	focus += shift
	camera.size = span * zoom
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.position = focus + direction * 12.0
	camera.look_at(focus)
