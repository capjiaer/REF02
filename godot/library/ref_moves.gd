extends RefCounted
## Extra actions are selected by intent or support area. One common controller.
const Pick=preload("res://library/motion_choices.gd")
const SideFlip=preload("res://library/side_flip.gd")
const FLIPS := SideFlip.COMPANY+Pick.FRONT+Pick.BACK
const LOW := [&"ref_065",&"ref_slide",&"ref_045"]
const DODGE := [&"ref_053",&"ref_054",&"step_left",&"step_right"]
const GROUND := [&"ref_056",&"ref_057"]+DODGE+LOW
const LABELS := {
    &"ref_056":"左侧手翻", &"ref_057":"右侧手翻", &"ref_058":"左侧腾空翻", &"ref_059":"右侧腾空翻",
    &"ref_065":"潜行翻滚", &"ref_slide":"滑铲", &"ref_055":"舞步"
}

static func label(move: StringName, fallback: String) -> String:
    if move in Pick.FRONT:
        return "剪式前翻" if move.begins_with("ref_061") else "团身前翻"
    if move in Pick.BACK:
        return "分腿后翻"
    return LABELS.get(move,fallback.trim_suffix(" · 公司版"))
