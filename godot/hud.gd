extends CanvasLayer
## Keep the readout separate from the runner and its physical collision shape.
const INK := Color("112338ed")
const DIM := Color("b9cadd")
const LIME := Color("bcf657")
const KEYS := [
    ["WASD", "移动"], ["Shift", "冲刺"], ["空格", "跳跃"], ["C", "蹲下"],
    ["Z", "匍匐"], ["F", "攀越 / 缓降"], ["Q", "前空翻"], ["E", "后空翻"],
    ["X", "侧翻"], ["J", "闪步"], ["V", "翻滚"], ["U", "连翻"], ["I", "特技"], ["R", "复位"]
]
var panel := Control.new()
var font := SystemFont.new()
var heavy := SystemFont.new()
var runner: CharacterBody3D
var skeleton: Skeleton3D
var show_help := true
var show_motion := false
var _notice := ""
var _notice_until := 0
var bones := false
var profile_label := ""
var styles := {}
var studio
var review = preload("res://studio_hud.gd").new()


func setup(actor: CharacterBody3D, rig: Skeleton3D) -> void:
    runner = actor
    skeleton = rig
    font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans SC", "Arial"])
    heavy.font_names = font.font_names
    heavy.font_weight = 740
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    panel.draw.connect(_paint)


func toggle_help() -> void:
    show_help = not show_help


func show_bones(on: bool) -> void:
    bones = on


func _process(_dt: float) -> void:
    if runner:
        panel.queue_redraw()


func _plate(x: float, y: float, w: float, h: float, tint := INK, corner := 10) -> void:
    var key := [tint, corner]
    if not styles.has(key):
        var style := StyleBoxFlat.new()
        style.bg_color = tint
        style.set_corner_radius_all(corner)
        style.anti_aliasing = true
        styles[key] = style
    panel.draw_style_box(styles[key], Rect2(x, y, w, h))


func _text(x: float, y: float, message: String, size := 17, color := Color.WHITE, bold := false) -> void:
    panel.draw_string(heavy if bold else font, Vector2(roundf(x),roundf(y)), message,
        HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _width(message: String, size := 17, bold := false) -> float:
    return (heavy if bold else font).get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func notice(value: String) -> void:
    _notice=value
    _notice_until=Time.get_ticks_msec()+3000
    panel.queue_redraw()


func _paint() -> void:
    _controls()
    if not _notice.is_empty() and Time.get_ticks_msec()<_notice_until:
        var width:=_width(_notice,17,true)
        var x:=(panel.size.x-width)*.5
        var y:=panel.size.y-213.
        _plate(x-21,y,width+42,46,INK,9)
        _text(x,y+31,_notice,17,LIME,true)


func _controls() -> void:
    var w := panel.size.x
    var h := panel.size.y
    if bones:
        _draw_skeleton()
    if studio and studio.active:
        review.paint(self,studio,w,h)
        return
    var sample: Dictionary=runner.recent.current()
    if show_motion:_foot_marks(runner.recent.movement())
    _plate(28, 26, 420, 62)
    for i in 2:
        var p := Vector2(44 + i * 11, 69)
        panel.draw_colored_polygon(PackedVector2Array([p,p+Vector2(8,0),p+Vector2(19,-24),p+Vector2(11,-24)]), LIME)
    _text(88, 65, "动作训练场", 22, Color.WHITE, true)
    panel.draw_line(Vector2(216,44), Vector2(216,70), Color("586b7e"))
    var action:String=sample.get("action",runner.action_label)
    var point:=18
    while point>12 and _width(action,point,true)>113:
        point-=1
    _text(232,64,action,point,LIME,true)
    _text(355, 63, "%.1f" % sample.get("speed",runner.speed_mps), 18, Color.WHITE, true)
    _text(399, 63, "m/s", 15, DIM)
    _plate(28, 98, 420, 38, INK, 7)
    var body_label:=profile_label
    if runner.office:
        body_label=profile_label.get_slice("  ·  ",0)+"   "+runner.fit.label()+"   PgUp / Dn"
    _text(43, 124, body_label, 15 if runner.office else 16, Color.WHITE, true)
    var gait:String={&"run":"常规奔跑",&"parkour_run":"跑酷冲刺",&"ref_010":"公司冲刺"}[runner.sprint_clip()]
    _text(290,124,"F2   "+gait,16,LIME,true)
    _plate(458,26,157,62,LIME,9)
    _text(475,64,"F4   动作搭配",18,INK,true)
    if sample.get("facing_mode",runner.footwork.enabled):
        _plate(458,98,137,38,LIME,7)
        _text(471,124,"L   保持朝向",16,Color("112338"),true)
    if runner.frozen:
        _plate(28,145,437,91,LIME,8)
        var anim: AnimationPlayer=runner._anim
        var clip: String=sample.get("clip",anim.current_animation)
        var label: String=("%s    %.3f 秒"%[clip,sample.at if sample else anim.current_animation_position]) if clip else "片段结束"
        var heading: String=("回看  −%.2f 秒"%runner.recent.age()) if sample else "实机定格"
        _text(43,171,heading+"    "+label,16,Color("112338"),true)
        _text(43,197,",  .   逐帧     ←  →   快移     Home   回到定格帧",16,Color("112338"))
        _text(43,221,"鼠标环视     K   保存画面     P   从定格帧继续",16,Color("112338"))
    elif Engine.time_scale != 1.0:
        _plate(28, 145, 144, 38, LIME, 7)
        _text(43, 171, "慢动作   ×0.35", 17, Color("112338"), true)
    if show_motion and not runner.recent.frames.is_empty():
        var y:=246. if runner.frozen else 193. if Engine.time_scale!=1. else 146.
        _movement(y)
    if show_help and runner.mountain:
        _plate(w-468,26,440,306)
        var terrain_name:String=runner.mountain.names[runner.station-1]
        _text(w-449,60,"山地训练场   /   "+terrain_name,20,LIME,true)
        _text(w-153,59,"F12   返回",16,DIM,true)
        var stride:=Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_S)
        stride=stride or Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_D)
        if Input.is_physical_key_pressed(KEY_SHIFT) and not stride:
            _text(w-449,94,"按住 Shift 再按下列键，松开返回站点表",16,LIME,true)
            _text(w-449,124,"1  平地左墙     6  山地左墙     4  贴紧右墙",16,Color.WHITE,true)
            _text(w-449,157,"9  斜对平角     7  斜对山地内角",16,Color.WHITE,true)
            _text(w-449,188,"2  背对平角     3  背对山地内角",16,DIM)
            _text(w-449,218,"8  迎向近角     0  背向近角     5  斜对外角",16,DIM)
            _text(w-449,248,"F7  贴紧山地内角     F9  贴紧平地内角",16,DIM)
            _text(w-449,278,"F6  斜离右墙     F8  斜向右墙     ]  台沿站姿",16,DIM)
            _text(w-449,307,"F1  观察双脚     P  定格     K  记录",16,LIME,true)
        else:
            _text(w-449,94,"1  上行      2  下行      3  横切      4  斜穿浅沟",16,Color.WHITE,true)
            _text(w-449,124,"5  起伏     6  贴墙     7  山地角     8  坡道     9  平地角",16,Color.WHITE,true)
            _text(w-449,157,"F6  平地     F7  贴墙     F8  面墙     F9  下坡",16,DIM)
            _text(w-449,188,"F10  斜地转角      F11  山脊      0  重试",16,DIM)
            _text(w-449,218,"F1  左右脚间隙      P  定格      K  记录",16,DIM)
            _text(w-449,248,"[  山腰矮台      ]  山腰高沿      F  攀爬",16,DIM)
            _text(w-449,278,"Shift + ]  台沿站姿     按住 Shift  查看角度",16,Color.WHITE,true)
            _text(w-449,307,"N  滑铲     Y  侧手翻     F5  公司庭院",16,LIME,true)
        _help_keys(w,h)
    elif show_help and runner.office:
        _plate(w-468,26,440,306)
        _text(w-449,60,"REF02   公司庭院",20,LIME,true)
        _text(w-198,59,"F5   本地训练场",16,DIM,true)
        _text(w-449,94,"1  中央    2  翻越    3  攀爬墙    4 / 5  低通道",16,Color.WHITE,true)
        _text(w-449,124,"6  坡道    7 / 8  踏墙跑    9  墙顶    0  重试",16,Color.WHITE,true)
        _text(w-449,157,"F6–F11  台阶    Shift+F10  绿顶    [  ]  通道",16,DIM)
        _text(w-449,188,"Shift+F6 楼梯侧沿   Shift+F8 绿台角   Shift+[ ] 夹缝",16,DIM)
        _text(w-449,218,"Shift+F7  面墙跳    Shift+F9  坡侧    Shift+F11  抓墙",16,DIM)
        _text(w-449,248,"Shift+4 / 5  绿台     Shift+6 / 7  下落抓取",16,DIM)
        _text(w-449,278,"Shift+8 / 9 / 0  坡侧上台、沿坡、贴墙侧翻",16,DIM)
        _text(w-449,308,"F12  山地训练场     N  滑铲     Y  侧手翻     /  搜索",16,LIME,true)
        _help_keys(w,h)
    elif show_help:
        _plate(w-425, 26, 397, 62)
        _text(w-407, 63, "F12 山地", 16, DIM)
        _plate(w-425,217,184,38,INK,7)
        _text(w-407,243,"F5   公司庭院",16,LIME,true)
        for i in 3:
            var x := w - 324 + i * 97
            var color: Color = [Color("56e4cf"), Color("ff994e"), Color("87baff")][i]
            _plate(x, 42, 30, 30, color, 6)
            _text(x+9, 64, str(i+1), 18, Color("102036"), true)
            _text(x+39, 64, ["绿台","翻越","高墙"][i], 17, Color.WHITE, true)
        _plate(w-425,98,397,38,INK,7)
        _text(w-407,124,"I  踢月转体 / 蹬墙后翻",16,Color.WHITE,true)
        _text(w-176,124,"4  绿台",16,Color("56e4cf"),true)
        _text(w-104,124,"5  墙顶",16,Color("87baff"),true)
        _plate(w-425,144,397,65,INK,7)
        _text(w-407,170,"6  攀爬墙     7 / 8  踏墙跑     9  低台",16,Color.WHITE,true)
        _text(w-407,195,"N  滑铲    Y  侧手翻    F3  公司动作    /  搜索",16,LIME,true)
        _help_keys(w, h)
    else:
        _plate(w-154, 26, 126, 42)
        _text(w-138, 53, "H   显示按键", 16)
    if runner.hint != "" and not sample:
        var label: String = runner.hint
        var length := _width(label,20,true) + 50
        var y := h - (181 if show_help else 95)
        # Keep the mountain's high-wall prompt away from the feet.
        if runner.mountain and (length<w-946. or not show_help):y=148.
        _plate((w-length)/2, y, length, 48, LIME, 10)
        _text((w-length)/2+25, y+32, label, 20, Color("142538"), true)


func _foot_color(data:Dictionary,i:int) -> Color:
    if data.feet_mm[i]==null:return Color("ffae62")
    var pressed:bool=data.plant_weights[i]>.75
    if data.feet_mm[i]<-3. or (pressed and data.feet_mm[i]>24.):return Color("ffae62")
    return LIME if pressed else Color.WHITE


func _foot_marks(data:Dictionary) -> void:
    if not data.has("foot_ground_m"):return
    var cam:=get_viewport().get_camera_3d()
    if not cam:return
    for i in 2:
        # A normal swing foot may be far from the ground. Only draw
        # its projection near contact, or during frame inspection.
        if data.feet_mm[i]==null:continue
        var gap:float=data.feet_mm[i]*.001
        if gap>.25 and data.plant_weights[i]<=.75 and not runner.frozen:continue
        var p:Array=data.foot_ground_m[i]
        var floor_at:=Vector3(p[0],p[1],p[2])
        var foot:=floor_at+Vector3.UP*gap
        if cam.is_position_behind(floor_at) or cam.is_position_behind(foot):continue
        var base:=cam.unproject_position(floor_at)
        var sole:=cam.unproject_position(foot)
        var tint:=_foot_color(data,i)
        if base.distance_to(sole)>5.:
            panel.draw_line(base,sole,INK,4.,true)
            panel.draw_line(base,sole,tint,1.6,true)
            panel.draw_circle(sole,3.,tint,true,-1.,true)
        panel.draw_circle(base,5.,INK,true,-1.,true)
        panel.draw_circle(base,3.,tint,true,-1.,true)


func _movement(y:float) -> void:
    var history=runner.recent
    var sample:Dictionary=history.frames[-1-history.offset]
    var data:Dictionary=sample.motion
    _plate(28,y,390,222 if data.has("feet_mm") else 158,INK,9)
    _text(44,y+28,"运动观察",18,LIME,true)
    if not data.cell.is_empty():
        var part:String=runner.choices.cells.title(data.cell.cell)
        if data.has("assembly"):
            var state:Dictionary=data.assembly
            if state.has("playing"):part+=" · "+state.playing.id.get_slice("/",0)
            elif state.has("fallback"):part+=" · 原片"
        _text(151,y+27,part,15,DIM)
    _text(313,y+27,"F1   收起",15,DIM)
    for i in 3:
        _text(44,y+57+i*28,["物理","感知","动作"][i],16,DIM)
    _text(101,y+57,"高度  %.2f m      垂直  %+.2f m/s" % [sample.origin.y,data.vertical_mps],16,Color.WHITE,true)
    _text(101,y+85,data.surface,16,Color.WHITE,true)
    _text(101,y+113,"%s    %.3f s" % [sample.clip,sample.at],16,Color.WHITE,true)
    _text(44,y+141,"本帧探测     射线  %d       形状  %d       扫掠  %d" % [data.rays,data.shapes,data.sweeps],14,DIM)

    if data.has("feet_mm"):
        _text(44,y+174,"脚底间隙",16,DIM)
        for i in 2:
            var pressed:bool=data.plant_weights[i]>.75
            var color:=_foot_color(data,i)
            var value:="无落点" if data.feet_mm[i]==null else "%.1f mm"%data.feet_mm[i]
            _text(125+i*134,y+174,("左  " if i==0 else "右  ")+value,16,color,pressed)
        var ground:="台沿站姿" if data.has("ledge_stance") else "坡面  %.1f°"%data.slope_deg
        _text(44,y+203,ground,15,DIM)
        _text(162,y+203,"绿  支撑脚",15,LIME)
        _text(270,y+203,"橙  检查落脚",15,Color("ffae62"))


func _help_keys(w: float, h: float) -> void:
    var total := 14.0
    for pair in KEYS:
        total += _width(pair[0],16,true) + _width(pair[1],17) + 42.0
    var left := (w-total)/2.0
    _plate(left, h-128, total, 102)
    var x := left + 18
    for pair in KEYS:
        var length := _width(pair[0],16,true) + 16
        _plate(x, h-112, length, 30, Color("354961"), 5)
        _text(x+8, h-91, pair[0], 16, Color.WHITE, true)
        var label:String=pair[1]
        if pair[0]=="X":label="左翻" if runner._side_preference<0 else "右翻"
        _text(x+length+8, h-90, label)
        x += length + _width(pair[1]) + 26
    var mouse_text := "移动鼠标  环视" if runner.has_mouse_look() else "左键  恢复环视"
    var esc_text := "释放鼠标" if runner.has_mouse_look() else "退出"
    var note := "A/D 选边  X 记住方向    " + mouse_text + "    滚轮  远近    L  保持朝向    G  挥手    B  骨架    T  模特    M  检视与量体    Tab  慢动作    P  定格回看    K  保存    F1  运动观察    H  隐藏    Esc  " + esc_text
    _text((w-_width(note,16))/2.0, h-48, note, 16, DIM)


func _draw_skeleton() -> void:
    var cam := get_viewport().get_camera_3d()
    for i in skeleton.get_bone_count():
        if not runner.Avatar.with_tail and skeleton.get_bone_name(i).begins_with("tail"):continue
        var parent := skeleton.get_bone_parent(i)
        if parent <= 0:
            continue
        var p := skeleton.to_global(skeleton.get_bone_global_pose(parent).origin)
        var q := skeleton.to_global(skeleton.get_bone_global_pose(i).origin)
        if cam.is_position_behind(p) or cam.is_position_behind(q):
            continue
        var a := cam.unproject_position(p)
        var b := cam.unproject_position(q)
        panel.draw_line(a,b,INK,5.0,true)
        panel.draw_line(a,b,LIME,2.4,true)
        panel.draw_circle(b,3.0,Color.WHITE,true,-1,true)
