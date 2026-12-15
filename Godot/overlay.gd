extends Control

@onready var actor = $"../../Character"
@onready var bones: Skeleton3D = actor.skeleton
@onready var camera: Camera3D = actor.camera
var font := SystemFont.new()
const INK := Color("102737ee")
const BRIGHT := Color("73e9d4")
const NOTE := Color("d1e1e8")
const Names=preload("res://library/base/names_zh.gd")
const STATIONS := ["起点","翻越","攀墙","蹲行","匍匐","斜坡","左墙","右墙","高台"]
const HELP := [
    ["Shift + W","跑酷冲刺"],["J / P","自然跑 / 旧跑姿"],
    ["空格","跳后 F 前翻 / G 后翻"],["E","跨越 / 登台 / 抓墙"],["F / G","前翻 / 后翻"],
    ["A D + F","撑手侧翻"],["A D + G","腾空侧翻"],["K","切换前翻 A / B"],
    ["X / Ctrl","翻滚上阶 / 滑铲"],["A D + X","左右闪身"],
    ["C / Z","蹲下 / 趴下"],["Q / T","转身 / 舞步"],
    ["Y / U","身高 / 臂长"],["M / N","选帧 / 惯性"],["B / V","骨架 / 碰撞体"],
    ["F4 / F5","潜行台 / 匍匐台外侧"],["F6 / F7 / F8","楼梯 / 高台 / 箱子"],["F9 / F10","背向楼梯 / 高阶"],["F11","楼梯侧面抓沿"]
]
func _ready() -> void:
    process_mode=Node.PROCESS_MODE_ALWAYS
    font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
    font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
    font.font_weight = 500

func _process(_dt: float) -> void:
    queue_redraw()

func _text(x: float, y: float, message: String, px := 16, color := Color.WHITE) -> void:
    draw_string(font,Vector2(x,y),message,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _panel(x:float,y:float,w:float,h:float) -> void:
    var box := StyleBoxFlat.new()
    box.bg_color = INK
    box.set_corner_radius_all(8)
    draw_style_box(box,Rect2(x,y,w,h))

func _draw() -> void:
    if actor.menu_open:return
    if actor.show_bones: _draw_rig()
    if actor.show_help:
        _panel(22,22,424,81)
        draw_circle(Vector2(43,47),4.4,BRIGHT,true,-1,true)
        var title: String=Names.text(actor.clip)
        if actor.clip==&"Run" and actor.compare_jog:title="对照   旧版慢跑"
        if actor.action==&"Pivot":title="折返  ·  "+title
        _text(57,54,title,19)
        _text(345,53,"%.1f m/s" % actor.speed,15,BRIGHT)
        var state: String="%.2f m    臂长 %d%%     前翻 %s     %s" % [actor.fit.height,roundi(100*actor.fit.reach_ratio),"A" if actor.tuning.choice==0 else "B","自动选帧" if actor.use_matching else "直接混合"]
        state+=("    助跑" if actor.use_momentum else "    定距")
        _text(39,83,state,14,NOTE)
        var sx:=size.x-644
        _panel(sx,22,622,49)
        for i in 9:
            var xx:=sx+14+i*67.1
            _text(xx,52,str(i+1),15,BRIGHT)
            _text(xx+16,52,STATIONS[i],14,NOTE)
        var x:=size.x-269
        _panel(x,84,247,525)
        _text(x+16,112,"F2     动作库与调参",17,BRIGHT)
        draw_line(Vector2(x+16,126),Vector2(x+229,126),Color("417180"),1)
        for i in HELP.size():
            _text(x+16,148+i*25,HELP[i][0],15,BRIGHT)
            _text(x+106,148+i*25,HELP[i][1],14,NOTE)
        if actor.show_timing:
            _panel(22,115,424,110 if actor.last_exit else 79)
            var f:=1+floori(actor.animator.current_animation_position*30+.001)
            _text(39,143,"第 %02d 帧    %s" % [f, "右侧镜像" if actor._mirror and actor.action else "原始方向"],15,BRIGHT)
            _text(39,174,"等待衔接" if actor.last_link=="" else actor.last_link,14,NOTE)
            if actor.last_exit:_text(39,205,actor.last_exit,14,BRIGHT)
            if actor.decision_options!="":
                var row:=238 if actor.last_exit else 207
                _panel(22,row,468,76)
                _text(39,row+28,actor.decision_options,14,NOTE)
                _text(39,row+55,actor.decision_reason,14,BRIGHT)
        var hints:="WASD  移动     鼠标  转向      Alt  环视      0  重试     R  复位     I  帧信息     H  隐藏     Esc  释放鼠标"
        _center_bar(hints,size.y-64,NOTE)
    var tip: String=actor.hint
    if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and not actor._is_test:tip="单击场景，继续用鼠标转向"
    if not tip.is_empty():
        var y:=size.y-(119 if actor.show_help else 64)
        # Keep the jump and its landing in view, including the extended
        # feet of the scissor. Leave space for the optional timing panel.
        var in_air:bool=actor.jump_flip.active or (actor._jump_can_vault and not actor.is_on_floor())
        if in_air:
            var half_width:=font.get_string_size(tip,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x*.5+21.
            if not actor.show_help:y=22.
            elif half_width+456.<size.x*.5:y=84. if not actor.show_timing else 115.
        _center_bar(tip,y,BRIGHT)

func _center_bar(msg:String,y:float,tint:Color) -> void:
    var width := font.get_string_size(msg,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+42
    var x := floorf((size.x-width)/2)
    _panel(x,y,width,44)
    _text(x+21,y+28,msg,16,tint)

func _draw_rig() -> void:
    var pts := PackedVector2Array()
    for idx in bones.get_bone_count():
        var world := bones.global_transform * bones.get_bone_global_pose(idx).origin
        pts.append(camera.unproject_position(world))
    for idx in bones.get_bone_count():
        var par := bones.get_bone_parent(idx)
        if par < 0 or bones.get_bone_name(par)==&"root": continue
        var minor := pts[idx].distance_to(pts[par]) < 15.0
        draw_line(pts[par],pts[idx],INK,2.4 if minor else 5.0,true)
        draw_line(pts[par],pts[idx],BRIGHT,1.0 if minor else 2.1,true)
        if not minor:
            draw_circle(pts[idx],4.2,INK,true,-1,true)
            draw_circle(pts[idx],2.2,Color("ffc46e"),true,-1,true)
