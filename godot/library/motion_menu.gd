extends CanvasLayer
## Modal input belongs here, outside the runner, the inspector and the HUD.
## The underlying physics clock pauses while choices are being compared.
const Choices=preload("res://library/motion_choices.gd")
const INK:=Color("0e1c2e")
const PANEL:=Color("13263c")
const SOFT:=Color("aabed1")
const MINT:=Color("61e1cb")
const LIME:=Color("bcf657")
const WHITE:=Color("f3f8ff")
const FRAME:=Vector2(1352,780)
const VIEW:=Rect2(850,85,474,494)
var preview:=preload("res://library/motion_preview.gd").new()
var _drag:=false
var _old_time_scale:=1.
var _signature:Array=[]
const CELL_PAGE:=3
const PART_PAGE:=4
var parts:=preload("res://library/cells/assembly_panel.gd").new()
var cell_panel:=preload("res://library/std_cell_panel.gd").new()
const HEADER:=164.
const ROW:=54.
var screen:=Control.new()
var hud
var actor
var studio
var page:=1
var focus:=0
var draft:Dictionary={}
var points:Array=[]
var _hover:=-1
var _scale:=1.
var _offset:=Vector2.ZERO
var _boxes:={}
var _grab:=false
var _prior_pause:=false

func setup(lab) -> void:
    parts.book=cell_panel.book
    layer=30
    process_mode=Node.PROCESS_MODE_ALWAYS
    hud=lab.get_node("HUD")
    actor=lab.get_node("Runner")
    studio=lab.get_node("Studio")
    screen.mouse_filter=Control.MOUSE_FILTER_STOP
    add_child(preview)
    add_child(screen)
    screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    screen.draw.connect(_paint)
    screen.resized.connect(screen.queue_redraw)
    hide()

func open() -> void:
    if visible or studio.finder.opened:
        return
    if cell_panel.actions.is_empty() and page==CELL_PAGE:page=0
    draft=actor.choices.selected.duplicate()
    cell_panel.book.restore(actor.choices.cells.disabled)
    cell_panel.book.restore_sources(actor.choices.cells.sources)
    _prior_pause=get_tree().paused
    _grab=actor.has_mouse_look()
    actor.release_mouse_look()
    actor._key=0
    _hover=-1
    _old_time_scale=Engine.time_scale
    Engine.time_scale=1.
    _drag=false
    _signature=[]
    show()
    get_tree().paused=true
    preview.begin(actor._model.get_meta("profile"))
    preview.runner.fit.apply(preview.runner,actor.fit.override_m)
    _sync()
    screen.queue_redraw()

func close(commit:bool) -> void:
    if not visible:
        return
    if commit:
        actor.choices.apply(draft)
        actor.choices.cells.restore(cell_panel.book.disabled)
        actor.choices.cells.restore_sources(cell_panel.book.sources)
        if actor.choices.save_local():
            hud.notice("已应用动作搭配   ·   F4 再调整")
        else:
            hud.notice("本次已应用，无法写入本机设置")
    preview.end()
    _drag=false
    hide()
    Engine.time_scale=_old_time_scale
    get_tree().paused=_prior_pause
    if _grab and not studio.active:
        actor._capture_mouse()

func _sync() -> void:
    if not visible:return
    var key:String=parts.family() if page==PART_PAGE else cell_panel.family() if page==CELL_PAGE else Choices.PAGES[page][focus][0]
    var which:=parts.signature(draft) if page==PART_PAGE else [key,draft.duplicate(),cell_panel.book.disabled.duplicate(),cell_panel.book.sources.duplicate()]
    if _signature!=which:
        _signature=which
        preview.runner.choices.cells.restore(cell_panel.book.disabled)
        preview.runner.choices.cells.restore_sources(cell_panel.book.sources)
        if page==PART_PAGE:parts.sync(preview,draft)
        else:preview.select(key,draft)

func _physics_process(delta:float) -> void:
    if not visible or not preview.live:return
    preview.advance(delta)
    screen.queue_redraw()

func _set_page(n:int) -> void:
    page=posmod(n,CELL_PAGE if cell_panel.actions.is_empty() else PART_PAGE+1)
    focus=0
    _hover=-1

func _choice(line:Array) -> int:
    for i in range(3,line.size()):
        if draft[line[0]]==line[i][0]:
            return i
    return 3

func _click(action:Array) -> void:
    match action[0]:
        "tab": _set_page(action[1])
        "cell_use","cell_master","cell_focus":cell_panel.click(action)
        "part_tab","part_source","part_focus","part_browse","part_type","part_view","part_restore":parts.click(action)
        "select":
            focus=action[1]
            var line:Array=Choices.PAGES[page][focus]
            draft[line[0]]=line[action[2]][0]
        "reset":
            var reset:=Choices.new()
            reset.company()
            draft=reset.selected.duplicate()
            cell_panel.book.restore({})
            cell_panel.book.restore_sources({})
        "classic":
            draft=Choices.new().selected.duplicate()
            cell_panel.book.restore({})
            cell_panel.book.restore_sources({})
        "apply": close(true)
        "cancel": close(false)
        "row": focus=action[1]
        "mode": preview.select(preview.family,draft,action[1])
        "pause": preview.paused=not preview.paused
        "slow": preview.slow=not preview.slow
        "replay": preview.replay()
        "view": preview.reset_view()
    _sync()
    screen.queue_redraw()

func _hit(pos:Vector2) -> int:
    var at:=(pos-_offset)/_scale
    for i in points.size():
        if points[i][0].has_point(at):
            return i
    return -1

func _input(event:InputEvent) -> void:
    if not visible:
        if event is InputEventKey and event.pressed and not event.echo and not studio.finder.opened:
            var key:int=event.physical_keycode if event.physical_keycode else event.keycode
            if key==KEY_F4 and not event.alt_pressed:
                get_viewport().set_input_as_handled()
                open()
        return
    get_viewport().set_input_as_handled()
    if event is InputEventMouseMotion:
        if _drag:
            if event.button_mask&MOUSE_BUTTON_MASK_LEFT:
                preview.yaw=wrapf(preview.yaw-event.relative.x*.009/_scale,-PI,PI)
                preview.pitch=clampf(preview.pitch+event.relative.y*.007/_scale,-.18,1.28)
                preview._frame(0.)
                screen.queue_redraw()
                return
            _drag=false
        var h:=_hit(event.position)
        if h!=_hover:
            _hover=h
            screen.queue_redraw()
    elif event is InputEventMouseButton:
        if event.button_index==MOUSE_BUTTON_LEFT:
            _drag=false
        if not event.pressed:return
        if VIEW.has_point((event.position-_offset)/_scale):
            match event.button_index:
                MOUSE_BUTTON_LEFT:
                    if event.double_click:preview.reset_view()
                    else:_drag=true
                MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP:
                    var factor:=1.10 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./1.10
                    preview.zoom=clampf(preview.zoom*factor,.70,2.20)
                    preview._frame(0.)
            screen.queue_redraw()
        elif event.button_index==MOUSE_BUTTON_LEFT:
            var hit:=_hit(event.position)
            if hit>=0:_click(points[hit][1])
    elif event is InputEventKey and event.pressed:
        var key:int=event.physical_keycode if event.physical_keycode else event.keycode
        if event.echo and key not in [KEY_DOWN,KEY_UP,KEY_LEFT,KEY_RIGHT]:
            return
        _hover=-1
        if (page==CELL_PAGE and cell_panel.input(key)) or (page==PART_PAGE and parts.key(key)):
            _sync()
            screen.queue_redraw()
            return
        var lines:Array=[] if page>=CELL_PAGE else Choices.PAGES[page]
        match key:
            KEY_TAB: _set_page(page+(-1 if event.shift_pressed else 1))
            KEY_1, KEY_2, KEY_3, KEY_4, KEY_5: _set_page(key-KEY_1)
            KEY_UP, KEY_DOWN: focus=posmod(focus+(-1 if key==KEY_UP else 1),lines.size())
            KEY_LEFT, KEY_RIGHT:
                var line:Array=lines[focus]
                var i:=posmod(_choice(line)-3+(-1 if key==KEY_LEFT else 1),line.size()-3)
                _click(["select",focus,i+3])
            KEY_ENTER, KEY_KP_ENTER, KEY_F4: close(true)
            KEY_ESCAPE: close(false)
            KEY_SPACE: _click(["pause"])
            KEY_R: _click(["replay"])
            KEY_P: _click(["slow"])
            KEY_V:
                if preview.options.size()>1:_click(["mode",(preview.mode+1)%preview.options.size()])
        _sync()
        screen.queue_redraw()

func _box(r:Rect2,tint:Color,radius:=8) -> void:
    var key:=[tint,radius]
    if not _boxes.has(key):
        var material:=StyleBoxFlat.new()
        material.set_corner_radius_all(radius)
        material.bg_color=tint
        _boxes[key]=material
    screen.draw_style_box(_boxes[key],r)

func _text(x:float,y:float,txt:String,size:=16,tint:=WHITE,bold:=false,w:=-1.,center:=false) -> void:
    screen.draw_string(hud.heavy if bold else hud.font,Vector2(x,y),txt,
        HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT,w,size,tint)

func _button(r:Rect2,label:String,action:Array,selected:bool,accent:=MINT) -> void:
    var hover:=points.size()==_hover
    points.append([r,action])
    var tint:=accent if selected else (Color("395770") if hover else Color("223a53"))
    _box(r,tint,7)
    _text(r.position.x,r.get_center().y+6,label,16,INK if selected else WHITE,selected,r.size.x,true)

func _preview(info:Array) -> void:
    _box(Rect2(832,15,510,750),PANEL,14)
    var title:String=info[1]+"   /   "+info[_choice(info)][1]
    if page==PART_PAGE:
        title="源片段   /   区间循环" if not preview.isolated.is_empty() else "装配预览   /   "+cell_panel.book.actions[parts.action()].title
    _text(852,58,title,22,WHITE,true,359)
    _text(1212,56,preview.Avatar.title(preview.profile),15,SOFT,false,111,true)
    screen.draw_texture_rect(preview.get_texture(),VIEW,false)
    # The player can hold the last pose with an empty current_animation.
    # Keep the source title visible for the entire isolated interval.
    var shown:String=preview.isolated.get("clip",preview.runner._anim.current_animation)
    var meta:Dictionary=studio.records.get(shown,{})
    var label:String=meta.get("code","")+"   "+meta.get("title","")
    if meta.is_empty():label="过渡   /   "+preview.runner.action_label
    elif meta.code=="R010":label="R010   公司冲刺"
    _box(Rect2(867,100,60,27),INK,6)
    _text(867,119,"暂停" if preview.paused else ("0.5 ×" if preview.slow else "1 ×"),15,LIME,true,60,true)
    _box(Rect2(1206,100,101,27),INK,6)
    _text(1206,119,"%.2f m/s"%preview.runner.speed_mps,15,WHITE,true,101,true)
    if not preview.runner.assembly.current.is_empty() and not meta.is_empty():
        label="轨迹与计时  "+meta.code+"   /   姿势  "+preview.runner.assembly.current.id.get_slice("/",0)
    _text(854,608,label,17,MINT,true,304)
    _text(1152,608,"拖动旋转   滚轮缩放",15,SOFT,false,178,true)
    var options:Array=preview.options
    if page==PART_PAGE:
        if parts.browse():
            _text(854,653,"只看源片段   ·   不执行角色位移",16,SOFT)
        else:
            _button(Rect2(850,626,232,39),"完整组合",["part_view",false],not parts.solo)
            _button(Rect2(1090,626,234,39),"只看选中段",["part_view",true],parts.solo)
    elif options.size()>1:
        var width:=(VIEW.size.x-8.*(options.size()-1))/options.size()
        for k in options.size():
            _button(Rect2(VIEW.position.x+k*(width+8),626,width,39),options[k],["mode",k],k==preview.mode)
    else:
        _text(852,652,"自动循环    ·    切换选项即可预览",16,SOFT)
    _button(Rect2(850,692,128,45),"继续  空格" if preview.paused else "暂停  空格",["pause"],preview.paused)
    _button(Rect2(986,692,98,45),"重播  R",["replay"],false)
    _button(Rect2(1092,692,108,45),"半速  P",["slow"],preview.slow)
    _button(Rect2(1208,692,116,45),"重置视角",["view"],false)

func _active_line() -> Array:
    if page<CELL_PAGE:return Choices.PAGES[page][focus]
    var key:=cell_panel.family() if page==CELL_PAGE else parts.family()
    for tab in Choices.PAGES:
        for line in tab:
            if line[0]==key:return line
    return Choices.PAGES[0][2]

func _draw_choices() -> void:
    _text(44,152,"动作",14,SOFT,true)
    _text(207,152,"触发",14,SOFT,true)
    _text(357,152,"当前选择",14,SOFT,true)
    var lines:Array=Choices.PAGES[page]
    for i in lines.size():
        var line:Array=lines[i]
        var y:=HEADER+i*ROW
        var current:=_choice(line)
        if focus==i:
            _box(Rect2(28,y,786,50),Color("1b344b"))
            _box(Rect2(28,y+10,4,30),LIME,2)
        if _hover==points.size():
            _box(Rect2(38,y+6,308,38),Color("29435b"))
        points.append([Rect2(36,y,315,50),["row",i]])
        _text(44,y+32,line[1],18,WHITE,focus==i)
        _text(207,y+31,line[2],16,SOFT)
        var count:=line.size()-3
        var width:=(451.-8.*(count-1))/count
        for j in count:
            _button(Rect2(355+j*(width+8),y+6,width,38),line[j+3][1],["select",i,j+3],current==j+3)
    var info:Array=lines[focus]
    _box(Rect2(30,604,776,62),PANEL)
    _text(44,642,info[_choice(info)][2],16,MINT,false,750)

func _paint() -> void:
    if not visible or draft.is_empty() or not preview.live:
        return
    var size:=screen.size
    _scale=minf(1.24,minf((size.x-24.)/FRAME.x,(size.y-24.)/FRAME.y))
    _offset=((size-FRAME*_scale)*.5).round()
    screen.draw_rect(Rect2(Vector2.ZERO,size),Color("07101edb"))
    screen.draw_set_transform(_offset,0.,Vector2.ONE*_scale)
    points.clear()
    _box(Rect2(0,0,FRAME.x,FRAME.y),INK,18)
    _box(Rect2(30,30,6,30),LIME,3)
    _text(52,56,"动作搭配",27,WHITE,true)
    _text(199,54,"训练暂停   /   预览中",16,SOFT)
    _text(529,54,"三套灰模共用   ·   保存在本机",16,SOFT)
    var tabs:=CELL_PAGE if cell_panel.actions.is_empty() else PART_PAGE+1
    for i in tabs:
        var label:String="子动作库" if i==PART_PAGE else "动作单元" if i==CELL_PAGE else Choices.TABS[i]
        _button(Rect2(30+153*i,80,144,44),str(i+1)+"    "+label,["tab",i],i==page)
    if page==PART_PAGE:parts.paint(self)
    elif page==CELL_PAGE:cell_panel.paint(self)
    else:_draw_choices()
    _button(Rect2(30,692,130,45),"公司全套",["reset"],false)
    _button(Rect2(172,692,133,45),"本地全套",["classic"],false)
    _button(Rect2(431,692,128,45),"取消   Esc",["cancel"],false)
    _button(Rect2(570,692,236,45),"应用并返回    Enter",["apply"],true,LIME)
    _preview(_active_line())
    if page==CELL_PAGE:cell_panel.overlay(self)
    if page==PART_PAGE:parts.overlay(self)
