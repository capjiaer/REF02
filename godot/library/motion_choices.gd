extends RefCounted
## One preference per player intent. Support feet, transitions and clip IDs
## remain a controller detail. Stored values are stable names, never indices.
const StdCells=preload("res://library/std_cells.gd")
const PATH := "user://motion_choices_v2.json"
const TABS := ["移动","翻腾与闪避","低姿与转身"]
# id, control label, trigger, [persistent id, label, concrete clips / explanation]
const PAGES := [
    [
        ["response","操控响应","WASD",
            ["classic","保留惯性","沿录制的入弯轨迹移动，保留完整转向时间。"],
            ["quick","快速响应","松键优先刹停，反向立即减速。转身动画跟随方向。"]],
        ["direction","步行朝向","WASD",
            ["free","跟随移动","面朝移动方向。按 L 可临时启用保持朝向。"],
            ["camera","公司八向","步行时面向镜头前方，A / D 横移，S 倒走。冲刺时面向跑动方向。"]],
        ["run","奔跑","Shift + W",
            ["parkour","跑酷","A009 · 跑酷 119，取飞越前的助跑。"],
            ["regular","常规","A008 · ACCAD 平地奔跑。"],
            ["company","公司版","R010 · REF02 冲刺。三种跑姿速度相同，可用 F2 轮换。"]],
        ["starts","起跑和急停","冲刺起停",
            ["local","动捕","A007 / A010 / A011 · 根据支撑脚匹配收步。"],
            ["company","公司版","R011 / R012 · 俯身起跑和急停收步。松开方向即可中断。"]],
        ["jog","慢跑","Alt + W",
            ["cmu","公司慢跑","R060 · 公司现用 CMU 09_01，向前慢跑。"],
            ["old","公司旧版","R060J · REF02 早期慢跑。"]],
        ["walk","步行","W",
            ["local","动捕","A003 · ACCAD 行走和迈步。"],
            ["company","公司版","R002 · REF02 向前步行。"]],
        ["strafe","横移和倒走","八向 / L",
            ["local","动捕","A024 – A026 · 左右并步、向后退步。斜向移动共用 R006 – R009。"],
            ["company","公司版","R003 – R005 · 侧移和倒走。斜向移动共用 R006 – R009。"]],
        ["idle","站立待机","松开方向",
            ["local","自然呼吸","A001 · ACCAD 站立呼吸。"],
            ["company","公司版","R001 · REF02 呼吸待机。"]]
    ],
    [
        ["front","前空翻","Q",
            ["local","跑酷","A070 / A071 · 跑酷 148。原地保留垫步，冲刺保留助跑。"],
            ["tuck","公司团身","R043 / B / F / G · REF02 团身。按速度和支撑脚自动接助跑版。"],
            ["scissor","公司剪式","R061 / B / F / G · CMU 85_06。自动匹配剪式摆腿和助跑。"]],
        ["back","后空翻","E",
            ["local","动捕","A072 / A073 · 原地后翻，冲刺时先刹停再向后闪避。"],
            ["company","公司分腿","R044 / R044B · 分腿后翻。自动换脚，向后退避。"]],
        ["side","侧空翻","X · A/D 选边",
            ["auto","随朝向","默认跑酷，L 保持朝向且未冲刺时用公司版。"],
            ["local","跑酷","跑酷 144 · 左右和助跑分别选片，横向受阻可原地翻。"],
            ["company","公司腾空","R058 / R059 · CMU 90_08，松键记住左右。快速响应缩短起跳，腾空对齐后翻，窄处可短翻或原地翻。"]],
        ["roll","前滚翻","V",
            ["local","动捕","CMU 127_23 · 自动匹配冲刺。低姿翻滚和前空翻接滚翻另有支撑段。"],
            ["company","公司肩滚","R045 · 向前肩滚。蹲下时仍用 R065 潜行翻滚。"]],
        ["dodge","左右闪避","J / 右键",
            ["local","闪步","按住 A 向左，其余情况向右。"],
            ["company","公司闪身","R053 / R054 · REF02 左右闪身。"]],
        ["jump","原地跳跃","空格",
            ["local","动捕","CMU 16_03 · 纵跳。跨跳、跑跳仍按速度和当前支撑脚匹配。"],
            ["company","公司版","R017 – R019 · 配合公司或即时衔接，缩短蹬地等待，按身高计算跳高。"]],
        ["air","跳起后接翻","空格 → Q / E",
            ["original","剪式 / 后翻","Q 接 R061 剪式飞跃，E 接动捕后翻。"],
            ["company","团身 / 分腿","Q 接 R043 团身飞跃，平地约远 20%。E 接 R044 分腿。"]],
        ["links","动作衔接","连续输入",
            ["direct","按片段播放","保留完整收势。使用切换前的短按键缓冲。"],
            ["company","公司衔接","按支撑脚切入。落地按住方向续跑，松开方向收步，收势前可预输入下一招。"],
            ["instant","即时衔接","按键立即切入最接近的支撑脚。保留公司版的续跑、收步和连招。"]]
    ],
    [
        ["duck","蹲下和起立","C",
            ["local","动捕","站定时蹲下或起立。行进时自动衔接对应步态。"],
            ["company","公司版","R020 – R022 · 低蹲待机与起立。移动中保持步相。"]],
        ["sneak","蹲姿移动","C + 方向",
            ["local","潜行","CMU 屈膝前行、侧移和后退。"],
            ["company","公司版","R023 – R026 · 蹲姿前后左右移动。"]],
        ["prone","趴下和起身","Z / Ctrl",
            ["local","本地版","站立和俯卧之间切换。蹲趴互转保留专用过渡。"],
            ["company","公司版","R032 / R033 · REF02 俯身趴下和俯卧起身。"]],
        ["crawl","匍匐前进和后退","趴下 + W / S",
            ["local","贴地匍匐","前臂交替支撑。按 L 后可向侧面匍匐。"],
            ["company","公司版","R028 / R029 · REF02 匍匐。两版共用左右匍匐。"]],
        ["turn","折返和原地转身","反向 / L",
            ["local","动捕","步行或冲刺折返，L 保持朝向时原地转身。"],
            ["company","公司版","R013 – R016 · 折返与原地转身。用跟随移动步行时可触发折返。"]]
    ]
]
# Same-time replacements use the destination rig and its own support data.
# Translation and collision tests stay on the controller's physical clock.
const CHANNELS := {
    "idle":{&"idle":&"ref_001"},
    "walk":{&"walk":&"ref_002"},
    "strafe":{&"strafe_left":&"ref_003",&"strafe_right":&"ref_004",&"walk_back":&"ref_005"},
    "starts":{&"run_start":&"ref_011",&"run_stop":&"ref_012",&"run_stop_mirror":&"ref_012"},
    "turn":{&"pivot_left":&"ref_015",&"pivot_right":&"ref_016"},
    "jump":{&"jump_start":&"ref_017",&"jump_air":&"ref_018",&"jump_land":&"ref_019"},
    "duck":{&"crouch_idle":&"ref_020"},
    "sneak":{&"crouch_walk":&"ref_023",&"crouch_back":&"ref_024",&"crouch_left":&"ref_025",&"crouch_right":&"ref_026"},
    "crawl":{&"crawl":&"ref_028",&"crawl_back":&"ref_029"},
    "jog":{&"ref_060":&"ref_060_old"}
}
const ACTIONS := {
    "duck":{&"crouch_enter":&"ref_021",&"crouch_exit":&"ref_022"},
    "prone":{&"crawl_enter":&"ref_032",&"crawl_exit":&"ref_033"},
    "dodge":{&"step_left":&"ref_053",&"step_right":&"ref_054"},
    "roll":{&"roll":&"ref_045",&"run_roll":&"ref_045"}
}
const RUN := [&"parkour_run",&"run",&"ref_010"]
const FRONT := [&"ref_043",&"ref_043_r",&"ref_043_flow",&"ref_043_flow_r",
                &"ref_061",&"ref_061_r",&"ref_061_flow",&"ref_061_flow_r"]
const BACK := [&"ref_044",&"ref_044_r"]
# V1 was a mixed experiment. Keep that file intact and give V2 its own
# full REF02 baseline. Jog is the current REF02 CMU take, not the older one.
const MIXED := {"response":"quick","direction":"camera","front":"tuck","back":"company"}
const COMPANY := {
    "response":"quick","direction":"camera","front":"tuck","jog":"cmu",
    "run":"company","starts":"company","walk":"company","strafe":"company","idle":"company",
    "back":"company","side":"company","roll":"company","dodge":"company","jump":"company",
    "links":"company","air":"company","duck":"company","sneak":"company","prone":"company",
    "crawl":"company","turn":"company"
}
var cells:=StdCells.new()
var _sprint_bound:=false
var selected := {}
var loops := {}
var base := {}
var actions := {}
var quick := false
var camera_walk := false
var chained:=false
var persistent := false
var _local_path:=PATH

func _init() -> void:
    for family in CHANNELS.values():
        for original in family:
            base[family[original]]=original
    base[&"ref_010"]=&"run"
    base[&"parkour_run"]=&"run"
    base[&"ref_013"]=&"walk_turn"
    base[&"ref_014"]=&"walk_turn"
    apply({})

func apply(data:Dictionary) -> void:
    selected.clear()
    for page in PAGES:
        for line in page:
            var k:String=line[0]
            selected[k]=line[3][0]
            for n in range(3,line.size()):
                if typeof(data.get(k))==TYPE_STRING and data[k]==line[n][0]:
                    selected[k]=line[n][0]
                    break
    _sprint_bound=cells.binding("run",[sprint()])
    loops.clear()
    actions.clear()
    for k in CHANNELS:
        if selected[k] in ["company","old"]:
            loops.merge(CHANNELS[k])
    for k in ACTIONS:
        if selected[k]=="company":
            actions.merge(ACTIONS[k])
    quick=selected.response=="quick"
    camera_walk=selected.direction=="camera"
    chained=selected.links in ["company","instant"]

func mixed() -> void:
    apply(MIXED)

func company() -> void:
    cells.restore({})
    apply(COMPANY)

func set_one(k:String,value:String) -> void:
    var data:=selected.duplicate()
    data[k]=value
    apply(data)

func read_local(path:=PATH) -> void:
    _local_path=path
    persistent=true
    company()
    if not FileAccess.file_exists(_local_path):
        return
    var json:=JSON.new()
    if json.parse(FileAccess.get_file_as_string(_local_path))==OK and json.data is Dictionary:
        var data:Dictionary=json.data
        if data.get("version")==2 and data.get("choices") is Dictionary:
            var values:=COMPANY.duplicate()
            values.merge(data.choices,true)
            apply(values)
            if data.get("disabled_cells") is Dictionary:cells.restore(data.disabled_cells)

func save_local() -> bool:
    if not persistent:
        return true
    var file:=FileAccess.open(_local_path,FileAccess.WRITE)
    if file==null:
        return false
    file.store_string(JSON.stringify({"version":2,"choices":selected,"disabled_cells":cells.disabled},"  "))
    file.flush()
    var ok:=file.get_error()==OK
    file.close()
    return ok

func original(key:StringName) -> StringName:
    return base.get(key,key)

func run_available() -> bool:
    return cells.run_enabled and _sprint_bound

func sprint() -> StringName:
    return RUN[["parkour","regular","company"].find(selected.run)]

func cycle_run() -> void:
    var names:=["parkour","regular","company"]
    set_one("run",names[(names.find(selected.run)+1)%names.size()])
    save_local()

func action(move:StringName,running:bool,left:bool) -> StringName:
    if move in [&"frontflip",&"run_frontflip"] and selected.front!="local":
        var index:=(4 if selected.front=="scissor" else 0)+(2 if running else 0)+(0 if left else 1)
        return FRONT[index]
    if move in [&"backflip",&"run_backflip"] and selected.back=="company":
        return BACK[0 if left else 1]
    if move in [&"sideflip",&"sideflip_left",&"run_sideflip",&"run_sideflip_left"] and selected.side=="company":
        return &"ref_058" if move.ends_with("_left") else &"ref_059"
    return actions.get(move,move)
