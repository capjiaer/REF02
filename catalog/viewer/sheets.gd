extends SceneTree
## Render contact sheets from the same geometry, camera and materials as the viewer.
## Run with the normal graphics driver. No screen or desktop capture is used.
const Stage = preload("res://stage.gd")
const Models = preload("res://models.gd")
const INK := Color("162e34")
const PAPER := Color("f3f7f6")
const GREEN := Color("226652")
const DIM := Color("566e70")
var stage := Stage.new()
var font := SystemFont.new()
var heavy := SystemFont.new()
var model_view := SubViewport.new()
var sheet := SubViewport.new()
var output := ProjectSettings.globalize_path("res://../preview").simplify_path()


func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC"])
	heavy.font_names = font.font_names
	heavy.font_weight = 720
	DirAccess.make_dir_recursive_absolute(output)
	model_view.own_world_3d = true
	model_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	model_view.msaa_3d = Viewport.MSAA_4X
	root.add_child(model_view)
	model_view.add_child(stage)
	stage.playing = false
	root.add_child(sheet)
	sheet.disable_3d = true
	sheet.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for people in [true, false]:
		var tile := Vector2i(384, 530) if people else Vector2i(512, 320)
		var width := 4 if people else 3
		var rows := 1 if people else 3
		var size := Vector2i(64 + (tile.x + 16) * width - 16, 138 + (tile.y + 76) * rows)
		sheet.size = size
		model_view.size = tile * 2
		var base := ColorRect.new()
		base.color = PAPER
		base.size = size
		sheet.add_child(base)
		_label(base, Vector2i(32, 28), "人形骨架与服装" if people else "生物骨架", 36, INK, true)
		_label(base, Vector2i(34, 81), "Quaternius    /    每套 65 根骨骼，共用 15 段动作" if people else "Mesh2Motion    /    每种生物各有一套骨架与一段示例动作", 19, DIM)
		_label(base, Vector2i(size.x - 292, 52), "2 种体型    ×    2 套服装" if people else "9 种生物    /    独立骨架", 21, GREEN, true)
		var ids := ["male", "male", "female", "female"] if people else [
			"fox", "horse", "iguana", "bird", "dragon", "kaiju", "shark", "snake", "spider"]
		for i in ids.size():
			var id: String = ids[i]
			if not stage.choose(id):
				quit(1)
				return
			var at := Vector2i(32 + (i % width) * (tile.x + 16), 128 + floori(float(i) / width) * (tile.y + 76))
			var title: String = Models.NAMES[id]
			var detail: String
			if people:
				stage.ranger = i % 2 == 1
				stage.ranger_legs = stage.ranger
				stage.dress()
				stage.play_clip("walk", 0.60 if stage.ranger else 0.10)
				stage.yaw = deg_to_rad(-24.0 if stage.ranger else 24.0)
				stage.update_view()
				title = ("男性" if id == "male" else "女性") + ("  ·  游侠装" if stage.ranger else "  ·  平民装")
				detail = "12 个网格" if stage.ranger else "8 个网格"
			else:
				stage.seek({"bird": 0.92, "dragon": 0.41, "snake": 0.42}.get(id, 0.14))
				if id in ["bird", "dragon"]:
					stage.zoom = 0.90 if id == "bird" else 0.79
					stage.pitch = deg_to_rad(24)
					stage.update_view()
				detail = "%d 骨   /   %s" % [Models.COUNTS[id], Models.SPECIES[stage.motion]]
			for frame in 5:
				await RenderingServer.frame_post_draw
			var image := model_view.get_texture().get_image()
			image.resize(tile.x, tile.y, Image.INTERPOLATE_LANCZOS)
			var tile_node := TextureRect.new()
			tile_node.position = at
			tile_node.texture = ImageTexture.create_from_image(image)
			base.add_child(tile_node)
			_label(base, at + Vector2i(3, tile.y + 12), title, 23, INK, true)
			var tag := _label(base, at + Vector2i(tile.x - 210, tile.y + 17), detail, 18, DIM)
			tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			tag.size.x = 204
		for frame in 3:
			await RenderingServer.frame_post_draw
		var path := output.path_join("outfits.png" if people else "creatures.png")
		if sheet.get_texture().get_image().save_png(path) != OK:
			quit(1)
			return
		print("Rendered ", path)
		base.free()
	quit(0)


func _label(node: Control, pos: Vector2i, text: String, px: int, tint: Color, strong := false) -> Label:
	var label := Label.new()
	label.position = pos
	label.text = text
	label.add_theme_font_override("font", heavy if strong else font)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tint)
	node.add_child(label)
	return label
