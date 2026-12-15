extends SceneTree

# Run with Godot --headless --path Godot --script <absolute path to this file>.
# The output belongs to the REF02 root, outside the runtime resource tree.
const NAMES = preload("res://library/base/names_zh.gd")

func _initialize() -> void:
    var profile = load("res://library/profiles/humanoid.tres")
    var base = load("res://library/base/humanoid.tres")
    var links = load("res://library/links/humanoid.tres")
    var presets = load("res://library/base/height_presets.tres")
    var items := []
    for key in NAMES.LABELS:
        if not profile.supports(key):
            push_error("Missing action " + key)
            quit(1)
            return
        var clip_name: StringName = profile.actions[key]
        var clip: Animation = profile.motions.get_animation(clip_name)
        var keys := 0
        var channels := {}
        for i in clip.get_track_count():
            var t := str(clip.track_get_type(i))
            match clip.track_get_type(i):
                Animation.TYPE_POSITION_3D: t = "位移"
                Animation.TYPE_ROTATION_3D: t = "旋转"
                Animation.TYPE_SCALE_3D: t = "缩放"
            channels[t] = channels.get(t, 0) + 1
            keys += clip.track_get_key_count(i)
        var loop := clip.loop_mode != Animation.LOOP_NONE
        var per_height := {}
        for cm in presets.rows:
            var row: Dictionary = presets.rows[cm]
            per_height[cm] = [row.bindings.get(key, clip_name), row.rates.get(key, 1.0)]
        var data := {
            "名称": NAMES.LABELS[key].replace("  ", " "), "动作键": key,
            "主库片段": clip_name, "时长秒": snappedf(clip.length, .000001),
            "循环": loop, "轨道数": clip.get_track_count(), "轨道分类": channels,
            "关键帧总数": keys, "默认参数": base.defaults.get(key, {}),
            "身高厘米对应的绑定和倍率": per_height,
            "源状态组": links.groups.get(key, ""),
            "进入条件": links.entries.get(key, {}), "收尾条件": links.finishes.get(key, {}),
        }
        if links.air_flips.has(key):
            data["空中切入"] = links.air_flips[key]
        items.append(data)
    var index := {
        "主库": profile.motions.resource_path, "动作数": items.size(),
        "说明": "按动作编号排列。每档身高的数组依次为绑定、基准倍率。静态配置不包含玩家临时调参。运行中还需通过衔接、路径和落点检查。",
        "动作": items, "助跑库片段": profile.flow.get_animation_list()
    }
    var file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join("../动作索引.json"), FileAccess.WRITE)
    if file == null:
        push_error("Cannot write index")
        quit(1)
        return
    file.store_string(JSON.stringify(index, "  ", false) + "\n")
    file.close()
    print("ACTIONS ", items.size(), " FLOW ", profile.flow.get_animation_list())
    quit()
