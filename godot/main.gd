extends Node3D

const Avatar = preload("res://library/avatar.gd")
const VIEWS := ["灰模","灰模＋骨架"]
var skeleton: Skeleton3D
var body: Node3D
var profile := 0
var view := 0
var feedback := preload("res://library/feedback.gd").new()
var motion_menu:=preload("res://library/motion_menu.gd").new()

func _title() -> void:
    get_window().title = "动作训练场 · %s · %d 段 · F4 动作搭配与预览" % [("原外观" if Avatar.detailed else "统一灰模")+(" · 鳞尾" if Avatar.with_tail else " · 无尾"), $Studio.names.size()]
    if $Arena.mountain:
        get_window().title="REF02  ·  山地训练场   |   1–9 选点   ·   0 重试   ·   F1 落脚   ·   K 反馈   ·   F12 返回"
    elif $Arena.office:get_window().title="REF02 公司庭院 · 运动框架版 · 侧翻上台 · 下落抓墙 · "+get_window().title

func switch_course(hills:=false) -> void:
    if $Studio.active or motion_menu.visible:return
    $Runner._restore_panels()
    $Runner._panels.clear()
    $Arena.swap(hills)
    $Runner.mountain=$Arena.mountain
    $Runner.office=$Arena.office
    if not $Runner.office:$Runner.fit.apply($Runner,0.)
    $Runner._cache_panels()
    $Runner.reset_player()
    _title()
    $HUD.notice("山地训练场    ·    1–9 换点    ·    F1 查看落脚" if $Arena.mountain else "REF02 公司庭院" if $Arena.office else "本地训练场")

func _ready() -> void:
    _title()
    if not choose(0):
        get_tree().quit(1)
        return
    add_child(motion_menu)
    motion_menu.setup(self)
    var options:=OS.get_cmdline_user_args()
    if $Runner.office:
        for arg in options:
            if arg.begins_with("--station="):
                var lane:=arg.trim_prefix("--station=")
                var count:int=$Arena.mountain.starts.size() if $Arena.mountain else $Runner.Office.ORIGINS.size()
                if lane.is_valid_int() and int(lane) in range(1,count+1):
                    $Runner.reset_player(int(lane))
                    if $Runner.mountain and int(lane)==$Runner.mountain.edge_station:$HUD.show_motion=true
    if "--cells" in options:
        motion_menu.page=motion_menu.CELL_PAGE
        motion_menu.open.call_deferred()
    elif "--moves" in options:
        motion_menu.page=0
        motion_menu.focus=2
        motion_menu.open.call_deferred()
    if "--studio" in options or "--company" in options:
        if not $Studio.enter($Runner,$HUD,Avatar.people[profile]):
            get_tree().quit(1)
            return
        if "--company" in options:
            $Studio.toggle_company()
            $Studio.select_clip("ref_056",0.,true)

func choose(index: int) -> bool:
    if index < 0 or index >= Avatar.people.size():
        return false
    var next := Avatar.make(Avatar.people[index])
    if not next:
        return false
    var previous := body
    body = next
    profile = index
    $Runner.add_child(body)
    skeleton = body.find_children("*","Skeleton3D",true,false)[0]
    var player: AnimationPlayer = body.find_children("*","AnimationPlayer",true,false)[0]
    if previous:
        $Runner.change_model(body,player)
        $HUD.skeleton = skeleton
        $Runner.remove_child(previous)
        previous.free()
    else:
        $Runner.setup(body,player)
        $HUD.setup($Runner,skeleton)
    if $Studio.active and not $Studio.set_profile(Avatar.people[index]):
        return false
    refresh()
    return true

func refresh() -> void:
    $HUD.show_bones(view==1)
    $HUD.profile_label = "%s  ·  %s  ·  %d 骨" % [Avatar.title(Avatar.people[profile]),VIEWS[view],skeleton.get_bone_count()]

func _unhandled_input(event: InputEvent) -> void:
    if $Studio.active and $Studio.finder.opened:
        if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
            $Studio.finder.close(true)
        get_viewport().set_input_as_handled()
        return
    if event is InputEventKey and event.pressed and not event.echo:
        var code:int=event.physical_keycode if event.physical_keycode else event.keycode
        if code==KEY_F3 and not $Studio.active:
            if $Studio.enter($Runner,$HUD,Avatar.people[profile]):
                $Studio.toggle_company()
            get_viewport().set_input_as_handled()
            return
        if code==KEY_SLASH or ($Studio.active and event.ctrl_pressed and code==KEY_F):
            if not $Studio.active:
                $Studio.enter($Runner,$HUD,Avatar.people[profile])
            if $Studio.active:
                $Studio.finder.open($Studio)
            get_viewport().set_input_as_handled()
            return
    if event is InputEventKey and event.pressed and not event.echo:
        match event.physical_keycode if event.physical_keycode else event.keycode:
            KEY_ESCAPE:
                if $Studio.active:
                    $Studio.leave()
                elif $Runner.has_mouse_look():
                    $Runner.release_mouse_look()
                else:
                    get_tree().quit()
            KEY_F5: switch_course.call_deferred()
            KEY_F12: switch_course.call_deferred(true)
            KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME:
                if not $Studio.active and not $Runner.frozen and $Runner.office:
                    var button:int=event.physical_keycode if event.physical_keycode else event.keycode
                    var direction:=1 if button==KEY_PAGEUP else -1 if button==KEY_PAGEDOWN else 0
                    if $Runner.fit.cycle($Runner,direction):
                        $HUD.notice("身高   "+$Runner.fit.label()+"    ·    Home 恢复原始身高")
                    else:
                        $HUD.notice("请在空旷处站稳后切换身高")
            KEY_M:
                if $Studio.active:
                    $Studio.leave()
                else:
                    $Studio.enter($Runner,$HUD,Avatar.people[profile])
            KEY_K: feedback.save(self)
            KEY_O: feedback.export_views(self)
            KEY_F1:
                if not $Studio.active:$HUD.show_motion=not $HUD.show_motion
            KEY_H: $HUD.toggle_help()
            KEY_TAB: Engine.time_scale = 0.35 if Engine.time_scale == 1.0 else 1.0
            KEY_B:
                view = 1-view
                refresh()
            KEY_T:
                choose((profile+1)%Avatar.people.size())
    if $Studio.active:
        $Studio.handle(event)
