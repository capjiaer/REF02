extends Control
## Standalone selector for inspecting deformation, proportions and outfit layers.
const Models = preload("res://models.gd")
const Stage = preload("res://stage.gd")
const INK := Color("173038")
const DARK := Color("15292f")
const MUTE := Color("829ea3")
const PAPER := Color("f5f9f8")
const JADE := Color("a8ebce")
const ACCENT := Color("147861")
const SIDEBAR := 232
const BASE := 106

var font := SystemFont.new()
var bold := SystemFont.new()
var stage := Stage.new()
var surface := SubViewportContainer.new()
var view := SubViewport.new()
var overlay := Control.new()
var buttons := {}
var badge := {}
var labels := {}
var clips := OptionButton.new()
var timeline := HSlider.new()
var show_rig := false
var scrubbing := false
var resume := true
var busy := false
var dragging := 0
var ids := Models.NAMES.keys()


func _ready() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC"])
	bold.font_names = font.font_names
	bold.font_weight = 720
	var ui := Theme.new()
	ui.default_font = font
	ui.default_font_size = 16
	theme = ui
	add_child(surface)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.stretch = true
	surface.add_child(view)
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(stage)
	add_child(overlay)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = true
	overlay.draw.connect(_bones)
	_sidebar()
	_instruments()
	_layout()
	resized.connect(_layout)
	_select("male")


func _tile(tint: Color, corner := 7, padding := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = tint
	s.set_corner_radius_all(corner)
	s.content_margin_left = padding
	s.content_margin_right = padding
	return s


func _label(key: String, caption: String, size_px: int, color: Color, strong := false) -> Label:
	var l := Label.new()
	l.text = caption
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_font_override("font", bold if strong else font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	labels[key] = l
	return l


func _button(key: String, caption: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.pressed.connect(callback)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_font_override("font", bold)
	buttons[key] = b
	add_child(b)
	_style(key, false)
	return b


func _style(key: String, active: bool, nav := false) -> void:
	var b: Button = buttons[key]
	var back := Color("ffffffb9") if not nav else Color.TRANSPARENT
	var hover := Color("ffffff") if not nav else Color("284148")
	var fg := INK if not nav else Color("e3eeee")
	if active:
		back = JADE if nav else INK
		hover = back.lightened(0.08)
		fg = DARK if nav else PAPER
	for state in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(state, _tile(back if state == "normal" else hover, 7, 14 if nav else 0))
		b.add_theme_color_override("font_" + ("color" if state == "normal" else state + "_color"), fg)
	if nav:
		badge[key].add_theme_color_override("font_color", Color("34665a") if active else MUTE)


func _sidebar() -> void:
	_label("brand", "骨架样本库", 21, PAPER, true)
	_label("people", "人形   /   02", 14, MUTE, true)
	_label("creatures", "生物   /   %02d" % (ids.size()-2), 14, MUTE, true)
	for id in ids:
		var b := _button(id, Models.NAMES[id], _select.bind(id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 16)
		var number := _label("count_" + id, str(Models.COUNTS[id]) + " 骨", 13, MUTE)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge[id] = number
		_style(id, false, true)
	var files := _button("open", "查看 Blender 文件", _reveal)
	files.add_theme_stylebox_override("normal", _tile(Color("263f45")))
	files.add_theme_stylebox_override("hover", _tile(Color("33535a")))
	files.add_theme_color_override("font_color", PAPER)
	files.add_theme_color_override("font_hover_color", PAPER)
	_label("keys", "↑ ↓  切换样本       ← →  动作", 13, Color("a4bcc0"))


func _instruments() -> void:
	_label("title", "", 29, DARK, true)
	_label("desc", "", 15, Color("3b565d"))
	_label("upper", "上装", 15, INK, true)
	_label("lower", "下装", 15, INK, true)
	_label("extras", "配饰", 15, INK, true)
	_button("swap", "切换整套    T", _swap)
	_button("peasant", "平民", _top.bind(false))
	_button("ranger", "游侠", _top.bind(true))
	_button("plain_legs", "平民", _legs.bind(false)).tooltip_text = "平民裤装与靴子"
	_button("ranger_legs", "游侠", _legs.bind(true)).tooltip_text = "游侠裤装与靴子"
	_button("hood", "兜帽", _gear.bind("hood"))
	_button("pauldrons", "肩甲", _gear.bind("pauldrons"))
	_button("rig", "骨架   B", _rig)
	_button("reset", "视角复位   R", _reset)
	_label("reading", "左键旋转     右键平移     滚轮缩放", 14, Color("314950"))
	var loading := _label("wait", "", 17, DARK, true)
	loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading.add_theme_stylebox_override("normal", _tile(Color("f2fbfaee")))
	_button("play", "暂停", _pause)
	_button("prev", "上一个", _step_clip.bind(-1))
	_button("next", "下一个", _step_clip.bind(1))
	_button("slow", "慢放   0.35×", _slow)
	_label("counter", "", 15, Color("425e63"))
	labels.counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label("toggle", "空格  播放 / 暂停", 14, Color("567075"))
	clips.focus_mode = FOCUS_NONE
	clips.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clips.fit_to_longest_item = false
	clips.add_theme_stylebox_override("normal", _tile(Color("e2eceb"), 7, 14))
	clips.add_theme_stylebox_override("hover", _tile(Color("d9e7e4"), 7, 14))
	clips.add_theme_color_override("font_color", INK)
	clips.add_theme_color_override("font_hover_color", INK)
	clips.add_theme_color_override("font_disabled_color", INK)
	clips.add_theme_stylebox_override("disabled", _tile(Color("e2eceb"), 7, 14))
	clips.get_popup().add_theme_font_override("font", font)
	clips.get_popup().add_theme_font_size_override("font_size", 16)
	clips.item_selected.connect(_set_clip)
	add_child(clips)
	timeline.max_value = 1.0
	timeline.step = 0.0001
	timeline.focus_mode = FOCUS_NONE
	timeline.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	timeline.scrollable = false
	for key in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := _tile(Color("d3e0df") if key == "slider" else ACCENT, 4)
		track.content_margin_top = 4
		track.content_margin_bottom = 4
		timeline.add_theme_stylebox_override(key, track)
	timeline.value_changed.connect(_seek)
	timeline.drag_started.connect(_scrub.bind(true))
	timeline.drag_ended.connect(func(_changed: bool): _scrub(false))
	add_child(timeline)


func _place(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.position = Vector2(x, y)
	c.size = Vector2(w, h)


func _layout() -> void:
	var w := size.x
	var h := size.y
	var x := float(SIDEBAR + 31)
	var y := h - BASE
	_place(surface, SIDEBAR, 0, w - SIDEBAR, y)
	_place(overlay, SIDEBAR, 0, w - SIDEBAR, y)
	_place(labels.brand, 66, 24, 153, 38)
	_place(labels.people, 28, 92, 176, 25)
	_place(labels.creatures, 28, 231, 176, 25)
	for i in ids.size():
		var j: float = 125 + i * 44 if i < 2 else 260 + (i - 2) * 41
		_place(buttons[ids[i]], 14, j, SIDEBAR - 28, 40)
		_place(badge[ids[i]], 137, j, 66, 40)
	_place(buttons.open, 18, h - 99, SIDEBAR - 36, 40)
	_place(labels.keys, 25, h - 48, 200, 25)
	_place(labels.title, x, 25, 260, 42)
	_place(labels.desc, x, 72, 350, 24)
	_place(buttons.swap, x, 128, 200, 38)
	_place(labels.upper, x, 181, 48, 36)
	_place(buttons.peasant, x + 48, 181, 72, 36)
	_place(buttons.ranger, x + 128, 181, 72, 36)
	_place(labels.lower, x, 225, 48, 36)
	_place(buttons.plain_legs, x + 48, 225, 72, 36)
	_place(buttons.ranger_legs, x + 128, 225, 72, 36)
	_place(labels.extras, x, 269, 48, 36)
	_place(buttons.hood, x + 48, 269, 72, 36)
	_place(buttons.pauldrons, x + 128, 269, 72, 36)
	_place(buttons.rig, w - 246, 32, 90, 39)
	_place(buttons.reset, w - 146, 32, 116, 39)
	_place(labels.reading, w - 266, y - 42, 242, 25)
	_place(labels.wait, SIDEBAR + (w - SIDEBAR) / 2 - 138, y / 2 - 30, 276, 60)
	_place(timeline, x - 6, y + 10, w - x - 20, 25)
	_place(buttons.play, x, y + 45, 80, 40)
	_place(buttons.prev, x + 94, y + 45, 75, 40)
	_layout_clip_selector()
	_place(buttons.next, x + 387, y + 45, 75, 40)
	_place(buttons.slow, x + 479, y + 45, 116, 40)
	_place(labels.toggle, x + 622, y + 45, 150, 40)
	_place(labels.counter, w - 204, y + 45, 170, 40)
	queue_redraw()


func _layout_clip_selector() -> void:
	var humanoid := stage.current == null or Models.is_human(stage.current_id)
	var left := SIDEBAR + 31 + (176 if humanoid else 94)
	_place(clips, left, size.y - BASE + 45, 204 if humanoid else 368, 40)


func _draw() -> void:
	draw_rect(Rect2(0, 0, SIDEBAR, size.y), DARK)
	draw_rect(Rect2(SIDEBAR, size.y - BASE, size.x - SIDEBAR, BASE), PAPER)
	draw_line(Vector2(20, 79), Vector2(SIDEBAR - 20, 79), Color("30474e"))
	draw_line(Vector2(20, size.y - 123), Vector2(SIDEBAR - 20, size.y - 123), Color("30474e"))
	# Articulated mark.
	var joints := PackedVector2Array([Vector2(26, 52), Vector2(39, 33), Vector2(51, 47)])
	draw_polyline(joints, JADE, 3.5, true)
	for p in joints:
		draw_circle(p, 5.5, JADE, true, -1, true)
		draw_circle(p, 2.2, DARK, true, -1, true)


func _select(id: String) -> void:
	if busy or id == stage.current_id:
		return
	busy = true
	labels.wait.text = "正在载入  ·  " + Models.NAMES[id]
	labels.wait.visible = true
	await get_tree().process_frame
	if not stage.choose(id):
		labels.wait.text = "载入失败，请检查 models 目录"
		busy = false
		return
	labels.wait.visible = false
	busy = false
	var human := Models.is_human(id)
	labels.title.text = Models.NAMES[id]
	var source := "Quaternius" if human else ("REF02 · Khronos" if id=="ref02_fox" else "Mesh2Motion")
	labels.desc.text = "%s    /    %d 根骨骼" % [source, stage.skeleton.get_bone_count()]
	for key in ids:
		_style(key, id == key, true)
	clips.clear()
	if human:
		for clip in Models.MOTION:
			clips.add_item(Models.MOTION[clip] + "   ·   " + clip)
		clips.select(Models.MOTION.keys().find(stage.motion))
	else:
		for clip in stage.player.get_animation_list():
			clips.add_item(Models.SPECIES[clip]+"   ·   "+clip)
		clips.select(stage.player.get_animation_list().find(stage.motion))
	clips.disabled = clips.item_count<2
	labels.upper.visible = human
	labels.lower.visible = human
	for key in ["swap", "peasant", "ranger", "plain_legs", "ranger_legs", "prev", "next"]:
		buttons[key].visible = human
	_layout_clip_selector()
	_refresh()


func _refresh() -> void:
	if not stage.current:
		return
	_style("rig", show_rig)
	_style("play", true)
	_style("slow", stage.slow)
	_style("peasant", not stage.ranger)
	_style("ranger", stage.ranger)
	_style("plain_legs", not stage.ranger_legs)
	_style("ranger_legs", stage.ranger_legs)
	_style("hood", stage.hood)
	_style("pauldrons", stage.pauldrons)
	buttons.play.text = "暂停" if stage.playing else "播放"
	for key in ["hood", "pauldrons"]:
		buttons[key].visible = Models.is_human(stage.current_id) and stage.ranger
	labels.extras.visible = buttons.hood.visible
	overlay.queue_redraw()


func _swap() -> void:
	if Models.is_human(stage.current_id):
		stage.ranger_legs = not stage.ranger
		_top(not stage.ranger)


func _top(ranger: bool) -> void:
	stage.ranger = ranger
	stage.dress()
	_refresh()


func _legs(ranger: bool) -> void:
	stage.ranger_legs = ranger
	stage.dress()
	_refresh()


func _gear(key: String) -> void:
	stage.set(key, not stage.get(key))
	stage.dress()
	_refresh()


func _rig() -> void:
	show_rig = not show_rig
	_refresh()


func _reset() -> void:
	if stage.current:
		stage.reset_view()


func _reveal() -> void:
	if stage.current:
		var path := ProjectSettings.globalize_path("res://../blend/" + stage.current_id + ".blend")
		OS.shell_show_in_file_manager(path.simplify_path())


func _pause() -> void:
	stage.playing = not stage.playing
	_refresh()


func _slow() -> void:
	stage.slow = not stage.slow
	_refresh()


func _step_clip(delta: int) -> void:
	if not busy and clips.item_count>1:
		_set_clip(posmod(clips.selected + delta, clips.item_count))


func _set_clip(index: int) -> void:
	clips.select(index)
	stage.play_clip(Models.MOTION.keys()[index] if Models.is_human(stage.current_id) else stage.player.get_animation_list()[index])


func _scrub(active: bool) -> void:
	if active:
		resume = stage.playing
		stage.playing = false
	else:
		stage.playing = resume
	scrubbing = active
	_refresh()


func _seek(value: float) -> void:
	if stage.player:
		stage.seek(value)


func _process(_delta: float) -> void:
	if not stage.player:
		return
	if not scrubbing:
		timeline.set_value_no_signal(stage.normalized_time())
	labels.counter.text = "%.2f   /   %.2f 秒" % [stage.player.current_animation_position, stage.player.current_animation_length]
	if show_rig:
		overlay.queue_redraw()


func _bones() -> void:
	if not stage.skeleton or not show_rig:
		return
	var sk := stage.skeleton
	var points := PackedVector2Array()
	for i in sk.get_bone_count():
		var p := sk.global_transform * sk.get_bone_global_pose(i).origin
		points.append(stage.camera.unproject_position(p) * overlay.size / Vector2(view.size))
	for i in points.size():
		var parent := sk.get_bone_parent(i)
		if parent >= 0:
			overlay.draw_line(points[parent], points[i], Color("112638d3"), 4.6, true)
			overlay.draw_line(points[parent], points[i], Color("92ffe2"), 2, true)
	for point in points:
		overlay.draw_circle(point, 3.2, Color("163e48"), true, -1, true)
		overlay.draw_circle(point, 1.8, Color("ffde83"), true, -1, true)


func _unhandled_input(event: InputEvent) -> void:
	if busy or not stage.current:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode if event.physical_keycode else event.keycode:
			KEY_ESCAPE: get_tree().quit()
			KEY_SPACE: _pause()
			KEY_B: _rig()
			KEY_R: _reset()
			KEY_T: _swap()
			KEY_TAB: _slow()
			KEY_UP: _select(ids[posmod(ids.find(stage.current_id) - 1, ids.size())])
			KEY_DOWN: _select(ids[posmod(ids.find(stage.current_id) + 1, ids.size())])
			KEY_LEFT: _step_clip(-1)
			KEY_RIGHT: _step_clip(1)


func _gui_input(event: InputEvent) -> void:
	if busy or not stage.current:
		return
	if event is InputEventMouseButton:
		if not event.pressed:
			dragging = 0
			return
		if not surface.get_rect().has_point(event.position):
			return
		match event.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT: dragging = event.button_index
			MOUSE_BUTTON_WHEEL_UP: stage.zoom = maxf(0.25, stage.zoom / 1.115)
			MOUSE_BUTTON_WHEEL_DOWN: stage.zoom = minf(2.3, stage.zoom * 1.115)
		stage.update_view()
	if event is InputEventMouseMotion and dragging != 0:
		if dragging == MOUSE_BUTTON_LEFT and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			stage.yaw -= event.relative.x * 0.009
			stage.pitch = clampf(stage.pitch + event.relative.y * 0.007, 0.04, 1.45)
		elif dragging == MOUSE_BUTTON_RIGHT and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var screen := Vector3(-event.relative.x, event.relative.y, 0)
			stage.shift += stage.camera.global_basis * screen * stage.camera.size / surface.size.y
		else:
			dragging = 0
		stage.update_view()
