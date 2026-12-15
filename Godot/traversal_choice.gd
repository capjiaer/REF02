extends CanvasLayer
# Only the choice overlay keeps taking input during a traversal decision.
# The chosen route is validated on the next real physics tick.
var actor:CharacterBody3D
var options:Array=[]
var panel:Panel
var header:Label
var buttons:Array[Button]=[]
var captions:Array[Label]=[]
var badges:Array[Label]=[]
var footer:Label
var reason:Label
var font:=SystemFont.new()
var previous_pause:=false
var old_mouse:=Input.MOUSE_MODE_CAPTURED
const INK:=Color("f1fafb")
const DIM:=Color("bad1d6")
const SELECT:=Color("77ead6")

func attach(a:CharacterBody3D):
    actor=a
    name="TraversalChoice"
    process_mode=Node.PROCESS_MODE_ALWAYS
    layer=9
    visible=false
    a.add_child(self)

func style(color:Color,radius:=9,border:=Color.TRANSPARENT) -> StyleBoxFlat:
    var result:=StyleBoxFlat.new()
    result.set_corner_radius_all(radius)
    result.bg_color=color
    result.set_border_width_all(1)
    result.border_color=border
    return result

func label(parent:Control,text:String,x:int,y:int,w:int,h:int,px:int,color:Color) -> Label:
    var item:=Label.new()
    item.position=Vector2(x,y)
    item.size=Vector2(w,h)
    item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    item.mouse_filter=Control.MOUSE_FILTER_IGNORE
    item.text=text
    item.add_theme_font_override("font",font)
    item.add_theme_font_size_override("font_size",px)
    item.add_theme_color_override("font_color",color)
    parent.add_child(item)
    return item

func build():
    font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
    font.font_weight=560
    panel=Panel.new()
    panel.add_theme_stylebox_override("panel",style(Color("0b202bf8"),14,Color("476772")))
    add_child(panel)
    header=label(panel,"",20,12,262,34,20,INK)
    label(panel,"已暂停",351,12,65,34,14,DIM)
    reason=label(panel,"",20,46,388,24,14,DIM)
    for i in 3:
        var b:=Button.new()
        b.focus_mode=Control.FOCUS_NONE
        b.position=Vector2(16,82+56*i)
        b.size=Vector2(394,49)
        b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        b.add_theme_stylebox_override("normal",style(Color("194941") if i==0 else Color("1a3441"),8,SELECT if i==0 else Color.TRANSPARENT))
        b.add_theme_stylebox_override("hover",style(Color("265669"),8,SELECT))
        b.add_theme_stylebox_override("pressed",style(Color("257465"),8))
        panel.add_child(b)
        b.pressed.connect(choose.bind(i))
        var n:=label(b,str(i+1),7,0,37,49,19,SELECT)
        n.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        captions.append(label(b,"",53,0,168,49,17,INK))
        badges.append(label(b,"",217,0,169,49,14,DIM))
        if i==0:label(b,"推荐",335,0,53,49,14,SELECT)
        buttons.append(b)
    footer=label(panel,"",21,0,388,38,14,DIM)

func _process(_dt:float):
    if not visible:return
    var screen:=get_viewport().get_visible_rect().size
    var zoom:=minf(1.,minf(screen.x/870.,screen.y/480.))
    panel.scale=Vector2.ONE*zoom
    var size:=panel.size*zoom
    panel.position=Vector2(clampf(screen.x*.56,12.,maxf(12.,screen.x-size.x-16.)),(screen.y-size.y)*.52).round()

func open(routes:Array,why:String):
    if visible or routes.size()<2:return
    if not panel:build()
    options=routes.duplicate(true)
    var total:=options.size()
    panel.size=Vector2(426,128+56*total)
    header.text="选择动作    ·    %d 厘米" % roundi(actor.terrain.rise*100.)
    reason.text=why
    for i in buttons.size():
        buttons[i].visible=i<total
        if i>=total:continue
        captions[i].text=options[i].name
        badges[i].text=options[i].where
    footer.position.y=78+56*total
    footer.text=("1 / 2 / 3" if total==3 else "1 / 2")+"   选择        E   用推荐项        Esc   取消"
    previous_pause=get_tree().paused
    old_mouse=Input.mouse_mode
    actor.menu_open=true
    if not actor._is_test:Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
    visible=true
    _process(0.)
    get_tree().paused=true

func choose(index:int):
    if not visible or index>=options.size():return
    if index>=0:actor.queued_surface=options[index].duplicate(true)
    else:actor.queued_surface={"cancel":true}
    visible=false
    options.clear()
    get_tree().paused=previous_pause
    actor.menu_open=false
    if not actor._is_test:Input.mouse_mode=old_mouse

func _input(event:InputEvent):
    if not visible:return
    get_viewport().set_input_as_handled()
    if event is InputEventKey and event.pressed and not event.echo:
        var key:int=event.physical_keycode if event.physical_keycode else event.keycode
        match key:
            KEY_1,KEY_KP_1:choose(0)
            KEY_2,KEY_KP_2:choose(1)
            KEY_3,KEY_KP_3:choose(2)
            KEY_E,KEY_ENTER,KEY_KP_ENTER:choose(0)
            KEY_ESCAPE:choose(-1)
    elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
        for i in options.size():
            if buttons[i].get_global_rect().has_point(event.position):
                choose(i)
                return
    elif event is InputEventAction and event.action==&"vault" and event.pressed:choose(0)
