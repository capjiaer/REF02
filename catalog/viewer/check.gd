extends SceneTree
## Headless test of the actual game skins. Check joint transforms and evaluate
## sampled vertices on the CPU, including in headless builds with no renderer.

const Models = preload("res://models.gd")
var errors: Array[String] = []
var report := {}
var base_joints := {}
var clip_lengths := {}
var wardrobe_rests := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var runner := Models.load_model("../../godot/assets/runner")
	if runner == null:
		quit(1)
		return
	var skeleton: Skeleton3D = runner.find_children("*", "Skeleton3D", true, false)[0]
	for i in skeleton.get_bone_count():
		var parent := skeleton.get_bone_parent(i)
		base_joints[skeleton.get_bone_name(i)] = skeleton.get_bone_name(parent) if parent >= 0 else ""
	var original: AnimationPlayer = runner.find_children("*", "AnimationPlayer", true, false)[0]
	for key in original.get_animation_list():
		clip_lengths[key] = original.get_animation(key).length
	runner.free()
	for id in Models.NAMES:
		for suffix in (["-peasant", "-ranger"] if Models.is_human(id) else [""]):
			var key: String = id + suffix
			var model := Models.load_model(key)
			if model == null:
				errors.append(key + " failed to load")
				continue
			root.add_child(model)
			var error := _inspect(id, key, model)
			if not error.is_empty():
				errors.append(key + " " + error)
			model.free()
			await process_frame
	if not errors.is_empty() or report.size() != Models.NAMES.size()+2:
		for error in errors:
			push_error(error)
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var out := FileAccess.open(args[0], FileAccess.WRITE)
		if not out:
			push_error("Cannot write " + args[0])
			quit(1)
			return
		out.store_string(JSON.stringify(report, "\t") + "\n")
		out.close()
	var total:=0
	for item in report.values():
		total+=item.clips.size()
	print("PASS ",report.size()," models / ",total," clip instances")
	quit(0)


func _inspect(id: String, key: String, model: Node3D) -> String:
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if rigs.size() != 1 or players.size() != 1 or meshes.is_empty():
		return "missing or redundant skeleton, player or meshes"
	var sk: Skeleton3D = rigs[0]
	var player: AnimationPlayer = players[0]
	if sk.get_bone_count() != Models.COUNTS[id]:
		return "unexpected bone count"
	var clips := player.get_animation_list()
	if Models.is_human(id):
		if clips.size() != 15 or meshes.size() != (8 if key.ends_with("peasant") else 12):
			return "incomplete wardrobe or clip set"
		for label in Models.MOTION:
			if not label in clips or abs(player.get_animation(label).length - clip_lengths[label]) > 0.001:
				return "mismatched clip " + label
		var rests := {}
		for i in sk.get_bone_count():
			var name := sk.get_bone_name(i)
			var parent := sk.get_bone_parent(i)
			var pname := sk.get_bone_name(parent) if parent >= 0 else ""
			if base_joints.get(name, null) != pname:
				return "mismatched joint " + name
			rests[name] = sk.get_bone_global_rest(i)
			if wardrobe_rests.has(id) and not rests[name].is_equal_approx(wardrobe_rests[id][name]):
				return "outfit changed rest " + name
		wardrobe_rests[id] = rests
	elif id=="ref02_fox":
		if clips.size()!=3 or not ("Walk" in clips and "Run" in clips and "Survey" in clips):
			return "missing REF02 fox clip"
	elif clips.size() != 1 or not Models.SPECIES.has(clips[0]):
		return "missing demonstration clip"
	var samples := []
	var total_vertices := 0
	var total_triangles := 0
	var sampled_meshes := {}
	for inst: MeshInstance3D in meshes:
		if inst.skin == null or inst.get_node(inst.skeleton) != sk:
			return "unbound mesh " + str(inst.name)
		var binds := []
		for b in inst.skin.get_bind_count():
			var joint := inst.skin.get_bind_bone(b)
			if joint < 0:
				joint = sk.find_bone(inst.skin.get_bind_name(b))
			if joint < 0 or joint >= sk.get_bone_count():
				return "invalid joint index"
			binds.append([joint, inst.skin.get_bind_pose(b)])
		for s in inst.mesh.get_surface_count():
			var a := inst.mesh.surface_get_arrays(s)
			var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			if a[Mesh.ARRAY_WEIGHTS] == null or a[Mesh.ARRAY_BONES] == null or vertices.is_empty():
				return "missing skin data"
			var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var width := int(weights.size() / float(vertices.size()))
			total_vertices += vertices.size()
			total_triangles += int((a[Mesh.ARRAY_INDEX].size() if a[Mesh.ARRAY_INDEX] != null else vertices.size()) / 3.0)
			if width not in [4, 8]:
				return "invalid weight count"
			for i in vertices.size():
				var total := 0.0
				for j in width:
					var slot := i * width + j
					if weights[slot] < 0 or not is_finite(weights[slot]) or bones[slot] < 0 or bones[slot] >= binds.size():
						return "invalid weight or bone"
					total += weights[slot]
				if abs(total - 1.0) > 0.002 or not vertices[i].is_finite():
					return "bad weight sum or position in %s vertex %d (%f)" % [inst.name, i, total]
				if i % maxi(1, floori(vertices.size() / 90.0)) != 0:
					continue
				var influences := []
				for j in width:
					var slot := i * width + j
					if weights[slot] > 0.00001:
						var bind: Array = binds[bones[slot]]
						influences.append([bind[0], bind[1] * vertices[i], weights[slot]])
				samples.append([inst.name, influences])
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var results := {}
	for clip in clips:
		var start := PackedVector3Array()
		var movement := 0.0
		var bounds := AABB()
		player.play(clip, 0)
		player.advance(0)
		for step in 9:
			player.seek(player.current_animation_length * (step / 9.0), true)
			if Models.is_human(id):
				var origin := sk.get_bone_global_pose(sk.find_bone("root"))
				if not origin.is_equal_approx(sk.get_bone_global_rest(sk.find_bone("root"))):
					return "root must remain at rest across clip switches"
				if clip in ["idle", "walk", "wave", "run"]:
					var head := sk.get_bone_global_pose(sk.find_bone("head")).origin
					if head.y < 1.1 or head.y > 1.95:
						return "unexpected standing head height in " + clip
			var poses: Array[Transform3D] = []
			for i in sk.get_bone_count():
				var pose := sk.get_bone_global_pose(i)
				if not pose.is_finite() or absf(pose.basis.determinant()) < 0.001:
					return "invalid transform in " + clip
				poses.append(pose)
			for v in samples.size():
				var point := Vector3.ZERO
				for weight in samples[v][1]:
					point += poses[weight[0]] * weight[1] * weight[2]
				if not point.is_finite():
					return "invalid skinned position"
				bounds = AABB(point, Vector3.ZERO) if step == 0 and v == 0 else bounds.expand(point)
				if step == 0:
					start.append(point)
				else:
					var shift := point.distance_to(start[v])
					movement = maxf(movement, shift)
					if shift > 0.0001:
						sampled_meshes[samples[v][0]] = true
		if movement < 0.0001:
			return "static skin in " + clip
		results[clip] = {"length": snappedf(player.current_animation_length, 0.001),
			"max_delta": snappedf(movement, 0.0001), "min": _coords(bounds.position), "max": _coords(bounds.end)}
	if sampled_meshes.size() < meshes.size():
		return "a mesh is frozen"
	report[key] = {"joints": sk.get_bone_count(), "meshes": meshes.size(), "vertices": total_vertices,
		"triangles": total_triangles, "sample_count": samples.size(), "clips": results}
	print("PASS ", key, "  joints=", sk.get_bone_count(), " meshes=", meshes.size(), " clips=", clips.size())
	return ""


func _coords(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
