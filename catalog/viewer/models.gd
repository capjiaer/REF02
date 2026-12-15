extends RefCounted

const NAMES := {
	"male": "男性人形", "female": "女性人形",
	"fox": "狐狸", "horse": "马", "iguana": "鬣蜥", "bird": "鸟",
	"dragon": "飞龙", "kaiju": "巨兽", "shark": "鲨鱼", "snake": "蛇", "spider": "蜘蛛", "ref02_fox": "赤狐 · REF",
}
const COUNTS := {
	"male": 65, "female": 65, "fox": 53, "horse": 56, "iguana": 49, "bird": 55,
	"dragon": 99, "kaiju": 58, "shark": 33, "snake": 28, "spider": 56, "ref02_fox": 24,
}
const MOTION := {
	"idle": "站立", "walk": "行走", "run": "奔跑", "wave": "挥手",
	"crouch_idle": "蹲姿", "crouch_walk": "蹲行", "crawl": "匍匐",
	"jump_start": "起跳", "jump_air": "腾空", "jump_land": "落地",
	"vault": "翻越", "wall": "攀墙", "roll": "翻滚", "frontflip": "前空翻", "backflip": "后空翻",
}
const SPECIES := {
	"Run": "奔跑", "Survey": "观察", "Walk": "行走", "Flap": "扇翅", "Fly Flap": "振翅飞行", "Trot": "小跑",
	"Swim Horizontal": "水平游动", "Side winding": "侧向蜿蜒",
}

static func load_model(id: String) -> Node3D:
	var path := ProjectSettings.globalize_path("res://../models/" + id + ".glb").simplify_path()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_error("无法载入 " + path)
		return null
	var model:=doc.generate_scene(state)
	if id=="ref02_fox" and model:
		model.scale=Vector3.ONE*.01
	return model

static func is_human(id: String) -> bool:
	return id in ["male", "female"]
