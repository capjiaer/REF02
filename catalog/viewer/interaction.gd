extends SceneTree
## Exercise the same GUI path as the user, not a second implementation of dressing.

var app
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(test: bool, message: String) -> void:
	if not test:
		failures.append(message)


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _click(point: Vector2, index := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = index
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _button(name: String) -> void:
	await _click(app.buttons[name].get_global_rect().get_center())
	await process_frame


func _visible(part: String) -> int:
	var count := 0
	for item in app.stage.current.find_children("*", "MeshInstance3D", true, false):
		if part in item.name and item.is_visible_in_tree():
			_expect(item.get_node(item.skeleton) == app.stage.skeleton, "wrong skeleton: " + item.name)
			count += 1
	return count


func _run() -> void:
	app = load("res://main.tscn").instantiate()
	root.add_child(app)
	for i in 5:
		await process_frame
	var stage = app.stage
	if not stage.current:
		push_error("startup failed")
		quit(1)
		return
	_expect(stage.current_id == "male" and stage.motion == "walk" and stage.playing, "initial model")
	await _key(KEY_SPACE)
	_expect(not stage.playing, "pause")
	for id in ["male", "female"]:
		if id == "female":
			var previous: float = stage.normalized_time()
			await _button("female")
			_expect(absf(stage.normalized_time() - previous) < 0.0001, "body swap changed time")
		_expect(stage.current_id == id and _visible("_Peasant_") == 4 and _visible("Hair_") == 1, id + " peasant")
		var bar: Rect2 = app.timeline.get_global_rect()
		await _click(bar.position + bar.size * Vector2(0.42, 0.5))
		var phase: float = stage.normalized_time()
		_expect(not stage.playing and absf(phase - 0.42) < 0.02, "timeline seek")
		var rig: Skeleton3D = stage.skeleton
		var wrist: Transform3D = rig.get_bone_global_pose(rig.find_bone("hand_l"))
		await _button("ranger_legs")
		_expect(_visible("_Ranger_") == 2 and _visible("_Peasant_") == 2 and _visible("Hair_") == 1, "mixed plain top")
		await _button("ranger")
		await _button("plain_legs")
		_expect(_visible("_Ranger_") == 7 and _visible("_Peasant_") == 2 and _visible("Hair_") == 0, "mixed ranger top")
		await _button("ranger_legs")
		_expect(_visible("_Peasant_") == 0 and _visible("_Ranger_") == 9 and _visible("Hair_") == 0, id + " ranger")
		_expect(stage.skeleton == rig and wrist.is_equal_approx(rig.get_bone_global_pose(rig.find_bone("hand_l"))), "pose reset during outfit swap")
		_expect(absf(phase - stage.normalized_time()) < 0.0001, "outfit changed time")
		await _button("hood")
		await _button("pauldrons")
		_expect(_visible("Hair_") == 1 and _visible("_Head_Hood") == 0 and _visible("_Acc_Pauldron") == 0 and _visible("_Ranger_") == 7, "attachment visibility")
		await _button("hood")
		await _button("pauldrons")
		await _key(KEY_T)
		_expect(_visible("_Peasant_") == 4 and _visible("_Ranger_") == 0, "T swap")
		await _key(KEY_RIGHT)
		_expect(stage.motion == "run", "next clip")
		await _key(KEY_LEFT)
		_expect(stage.motion == "walk", "previous clip")
	await _key(KEY_B)
	_expect(app.show_rig, "bone overlay")
	await _key(KEY_TAB)
	_expect(stage.slow, "slow motion")
	await _click(app.surface.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_UP)
	_expect(stage.zoom < 1, "zoom")
	await _key(KEY_R)
	_expect(is_equal_approx(stage.zoom, 1.0), "reset view")
	for id in ["fox", "horse", "iguana", "bird", "dragon", "kaiju", "shark", "snake", "spider"]:
		await _key(KEY_DOWN)
		_expect(stage.current_id == id and not app.buttons.peasant.visible, "selection " + id)
		_expect(stage.player.get_animation_list().size() == 1, "creature clip " + id)
	await _key(KEY_DOWN)
	_expect(stage.current_id=="ref02_fox" and app.clips.item_count==3 and not app.clips.disabled, "REF02 fox")
	var sampled:={}
	for i in 3:
		sampled[stage.motion]=true
		await _key(KEY_RIGHT)
	_expect(sampled.size()==3, "REF02 fox clips")
	await _key(KEY_DOWN)
	_expect(stage.current_id == "male" and not stage.playing, "wrap to male")
	await _button("play")
	await process_frame
	_expect(stage.playing and stage.normalized_time() > 0, "resume")
	if not failures.is_empty():
		for error in failures:
			push_error(error)
		quit(1)
		return
	print("PASS 12 selections, 8 clothing combinations, same-frame swaps, accessories, timeline, keys, camera")
	quit(0)
