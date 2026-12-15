extends CanvasLayer
# Isolated inspection viewport. The actor, its camera and live physics are
# paused while the preview can play, scrub or inspect a specific key.
const Names=preload("res://library/base/names_zh.gd")
const C_BG=Color("0d202b")
const C_PANEL=Color("162e3a")
const C_FIELD=Color("203e4a")
const C_TEXT=Color("f0f6f6")
const C_SUB=Color("aac4ca")
const C_HI=Color("77ead6")
const FIELDS={"rate":"播放倍率","speed":"移动速度","duration":"基准时长","distance":"位移距离","height":"腾空高度","retention":"助跑保速","max_wall":"墙高上限","step_height":"自动上阶高度","blend":"混合时长"}
const UNITS={"rate":"×","speed":"米/秒","distance":"米","duration":"秒","height":"米","retention":"×","max_wall":"米","step_height":"米","blend":"秒"}
@onready var actor=$"../Character"
var canvas: Control
var view: SubViewport
var list: ItemList
var search: LineEdit
var head: Label
var key_info: Label
var dimensions: Label
var detail: Label
var fields: Control
var clip: StringName = &"Run"
var current: AnimationPlayer
var inspect_model: Node3D
var params
var seeking:=false
var bar:HSlider
var frame_label:Label
var play_btn:Button
var form_btn:Button
var preview_pos:=0.0
var playing:=true
var hint:Label
var turn:=false
var rig:Skeleton3D
var labels:Dictionary={}
var controls:Dictionary={}
var font:=SystemFont.new()
var height_btn: OptionButton
var arm_btn: OptionButton
var options: Array=[]
var rows:=0
var actual_length:=1.
var frame_total:=1
var native: StringName
var effective:=1.
var view_cam:Camera3D
var previous_pause:=false

func _ready():
    layer=5
    process_mode=Node.PROCESS_MODE_ALWAYS
    visible=false
    font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
    font.font_weight=500

func _box(bg: Color,radius:=8) -> StyleBoxFlat:
    var style:=StyleBoxFlat.new()
    style.bg_color=bg
    style.set_corner_radius_all(radius)
    style.content_margin_left=10
    style.content_margin_right=10
    return style

func _add(root:Node,item:Control,x:float,y:float,w:float,h:float):
    root.add_child(item)
    item.position=Vector2(x,y)
    item.size=Vector2(w,h)
    item.add_theme_font_override("font",font)
    item.add_theme_font_size_override("font_size",15)
    return item

func _label(root:Node,t:String,x:float,y:float,w:float,h:float,px:=15,color:=C_TEXT) -> Label:
    var item:Label=_add(root,Label.new(),x,y,w,h)
    item.text=t
    item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    item.add_theme_font_size_override("font_size",px)
    item.add_theme_color_override("font_color",color)
    return item

func _button(root:Node,t:String,x:float,y:float,w:float,cb:Callable,primary:=false) -> Button:
    var b:Button=_add(root,Button.new(),x,y,w,36)
    b.text=t
    b.add_theme_stylebox_override("normal",_box(C_HI if primary else C_FIELD,7))
    b.add_theme_stylebox_override("hover",_box(Color("aefff1") if primary else Color("335664"),7))
    b.add_theme_stylebox_override("pressed",_box(Color("499c98"),7))
    b.add_theme_color_override("font_color",C_BG if primary else C_TEXT)
    b.add_theme_color_override("font_hover_color",C_BG if primary else C_TEXT)
    b.pressed.connect(cb)
    return b

func _panel(x,y,w,h):
    var p=_add(canvas,Panel.new(),x,y,w,h)
    p.add_theme_stylebox_override("panel",_box(C_PANEL,12))
    return p

func _build():
    var dim:=ColorRect.new()
    add_child(dim)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    dim.color=Color("07151de9")
    canvas=_add(dim,Control.new(),0,0,1280,720)
    var backdrop=_add(canvas,Panel.new(),15,14,1250,692)
    backdrop.add_theme_stylebox_override("panel",_box(C_BG,16))
    _label(canvas,"动作库",45,26,144,44,26)
    dimensions=_label(canvas,"",155,34,280,32,15,C_SUB)
    _label(canvas,"身高",480,34,46,32,14,C_SUB)
    height_btn=_add(canvas,OptionButton.new(),531,32,132,36)
    for h in [1.20,1.35,1.50,1.65,1.80,1.68]:
        height_btn.add_item("%.2f 米" % h if h!=1.68 else "基准 1.68 米")
    height_btn.item_selected.connect(_change_body)
    _label(canvas,"臂长",688,33,46,32,14,C_SUB)
    arm_btn=_add(canvas,OptionButton.new(),733,32,96,36)
    for r in ["90%","100%","110%"]:arm_btn.add_item(r)
    arm_btn.item_selected.connect(_change_body)
    form_btn=_button(canvas,"前翻 A",851,32,144,_change_form)
    _button(canvas,"保存并返回   F2",1059,32,174,close_menu,true)
    var library=_panel(36,85,282,568)
    _label(library,"动作目录",18,12,130,28,16)
    _label(library,"%d   项" % Names.LABELS.size(),199,12,70,28,14,C_HI)
    search=_add(library,LineEdit.new(),14,51,254,38)
    search.placeholder_text="搜索中文名或编号"
    search.clear_button_enabled=true
    search.add_theme_stylebox_override("normal",_box(C_BG,7))
    search.text_changed.connect(_filter)
    list=_add(library,ItemList.new(),12,100,260,454)
    list.add_theme_stylebox_override("panel",_box(C_PANEL))
    list.add_theme_stylebox_override("selected",_box(Color("295662")))
    list.add_theme_stylebox_override("selected_focus",_box(Color("295662")))
    list.add_theme_color_override("font_color",C_SUB)
    list.add_theme_color_override("font_selected_color",C_HI)
    list.add_theme_constant_override("v_separation",11)
    list.item_selected.connect(func(i):select_key(options[i]))
    var stage=_panel(331,85,491,568)
    var rect=_add(stage,SubViewportContainer.new(),9,10,473,427)
    view=SubViewport.new()
    view.size=Vector2i(473,427)
    view.own_world_3d=true
    rect.add_child(view)
    rect.gui_input.connect(_orbit)
    rect.mouse_default_cursor_shape=Control.CURSOR_MOVE
    view.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
    view.msaa_3d=Viewport.MSAA_2X
    _build_view()
    _label(stage,"拖动模型旋转视角",24,438,180,26,13,C_SUB)
    frame_label=_label(stage,"",228,438,240,26,14,C_HI)
    frame_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    bar=_add(stage,HSlider.new(),20,469,448,26)
    bar.step=.0001
    bar.value_changed.connect(_scrub)
    _button(stage,"上一帧",20,511,94,func():_step(-1))
    play_btn=_button(stage,"暂停",126,511,110,_toggle)
    _button(stage,"下一帧",248,511,94,func():_step(1))
    _button(stage,"重播",354,511,114,_restart)
    var edit=_panel(835,85,409,568)
    head=_label(edit,"",20,13,370,40,20)
    key_info=_label(edit,"",20,53,379,24,13,C_SUB)
    detail=_label(edit,"",20,84,375,28,15,C_HI)
    fields=_add(edit,Control.new(),0,120,409,365)
    hint=_label(edit,"",20,468,388,29,13,C_SUB)
    _button(edit,"恢复当前动作",20,510,168,_reset_clip)
    _button(edit,"恢复这套体型",199,510,186,_reset_all)
    _label(canvas,"体型决定初始手感，玩家可逐项调整     ·     每套体型独立保存     ·     落地时机由场景决定",46,662,976,28,14,C_SUB)
    _label(canvas,"Esc   返回试跑",1097,662,144,28,14,C_HI)

func _build_view():
    view_cam=Camera3D.new()
    view.add_child(view_cam)
    view_cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    view_cam.size=2.50
    view_cam.position=Vector3(0,1.46,5)
    view_cam.look_at(Vector3(0,.96,0))
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("173641")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("ecf6ff")
    env.ambient_light_energy=.65
    view_cam.environment=env
    for r in [Vector3(-50,-33,0),Vector3(-14,142,0)]:
        var lamp:=DirectionalLight3D.new()
        view.add_child(lamp)
        lamp.rotation_degrees=r
        lamp.light_color=Color("fff4e7") if r.y<0 else Color("aadff5")
        lamp.light_energy=1.1 if r.y<0 else .86
    inspect_model=actor.profile.new_model()
    view.add_child(inspect_model)
    rig=inspect_model.get_node("Skeleton3D")
    for part in rig.get_node("Skin").get_children():
        var mat:=StandardMaterial3D.new()
        mat.albedo_color=Color("b7c6d2") if part.name==&"Body" else Color("364758")
        mat.roughness=.90
        part.material_override=mat
    inspect_model.rotation.y=.78
    current=inspect_model.get_node("AnimationPlayer")
    current.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
    var floor_mesh:=CylinderMesh.new()
    floor_mesh.height=.023
    floor_mesh.top_radius=1.13
    floor_mesh.bottom_radius=1.14
    var p:=MeshInstance3D.new()
    p.mesh=floor_mesh
    p.position.y=-.015
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=Color("307074")
    p.material_override=mat
    view.add_child(p)

func _orbit(ev):
    if ev is InputEventMouseButton and ev.button_index==MOUSE_BUTTON_LEFT:turn=ev.pressed
    elif turn and ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT:
        inspect_model.rotation.y+=ev.relative.x*.011

func _filter(query:String):
    list.clear()
    options.clear()
    for key in Names.LABELS:
        var label:String=Names.LABELS[key]
        if not query.strip_edges().is_empty() and label.findn(query.strip_edges())<0:continue
        var i:=list.add_item(label)
        options.append(StringName(key))
        if key==clip:list.select(i)
    list.ensure_current_is_visible()

func _input(ev):
    if actor.chooser.visible:return
    if ev is InputEventKey and ev.pressed and not ev.echo:
        if ev.physical_keycode==KEY_F2 or (visible and ev.physical_keycode==KEY_ESCAPE):
            if visible:close_menu()
            else:open_menu()
            get_viewport().set_input_as_handled()

func open_menu():
    if visible:return
    actor.menu_open=true
    Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
    params=actor.tuning
    previous_pause=get_tree().paused
    get_tree().paused=true
    visible=true
    if not canvas:_build()
    _sync_size()
    if actor.clip not in [&"Idle",&"RunOut"]:clip=actor.clip
    search.text=""
    _filter("")
    select_key(clip)
    _place()

func close_menu():
    if not visible:return
    if params.save_settings()!=OK:
        hint.text="写入配置失败，调整仍保留在本次试跑中"
        actor._say(hint.text,3.0)
    visible=false
    actor.menu_open=false
    get_tree().paused=previous_pause
    actor.call_deferred("_capture_mouse")

func _sync_size():
    height_btn.select(5 if is_equal_approx(actor.fit.height,1.68) else actor._height_index)
    arm_btn.select(actor._arm_index)
    dimensions.text="人形    %.2f 米    ·    臂长 %d%%" % [actor.fit.height,roundi(actor.fit.reach_ratio*100)]
    form_btn.text="当前前翻  %s   ⇆" % ("A" if params.choice==0 else "B")
    inspect_model.scale=actor.model.scale
    for s in ["l","r"]:
        var length_scale:float=actor.fit.reach_ratio
        for n in ["lowerarm_","hand_"]:
            var i:=rig.find_bone(n+s)
            rig.set_bone_pose_position(i,actor.skeleton.get_bone_rest(i).origin)
        for n in ["upperarm_","lowerarm_"]:
            rig.set_bone_skin_scale(rig.find_bone(n+s),Vector3(1,length_scale,1))

func _change_body(_id):
    var h:float=[1.20,1.35,1.50,1.65,1.80,1.68][height_btn.selected]
    var r:float=[.90,1.0,1.1][arm_btn.selected]
    if params.save_settings()!=OK:
        hint.text="当前设置保存失败，请检查配置目录"
        _sync_size()
        return
    var ok:bool=actor.set_dimensions(h,r)
    _sync_size()
    select_key(clip)
    if not ok:hint.text="调整体型前需要站稳，周围空间要足够"

func _change_form():
    params.choice=1-params.choice
    _sync_size()
    select_key(params.variant(&"FrontFlip"))
    search.text=""
    _filter("")

func _reset_clip():
    params.changes.erase(clip)
    select_key(clip)

func _reset_all():
    params.changes.clear()
    params.choice=int(params.baseline.front_form)
    _sync_size()
    select_key(clip)

func select_key(key:StringName):
    clip=key
    var index:=options.find(key)
    if index>=0:
        list.select(index)
        list.ensure_current_is_visible()
    head.text=Names.text(clip)
    native=params.base_asset(key,actor.profile.resolve(key))
    if not current.has_animation(native):native=actor.profile.resolve(key)
    current.play(native,0)
    current.advance(0)
    actual_length=current.get_animation(native).length
    var looping:=current.get_animation(native).loop_mode!=Animation.LOOP_NONE
    frame_total=roundi(actual_length*30)+(0 if looping else 1)
    key_info.text=("%s    ·    %d 帧    ·    %s" % [native,frame_total,"循环" if looping else "单次"])
    bar.max_value=actual_length
    labels.clear()
    controls.clear()
    for node in fields.get_children():
        fields.remove_child(node)
        node.queue_free()
    rows=0
    for prop in FIELDS:
        if params.defaults[key].has(prop):_field(prop)
    _summary()
    _restart()

func _field(prop:String):
    var narrow:bool=params.defaults[clip].has("retention")
    var y:=rows*(49 if narrow else 63)
    var bounds:Vector3=params.bounds(clip,prop)
    var base:float=params.base_value(clip,prop)
    var v:float=params.get_value(clip,prop)
    var suffix:String="%.2f" % base if base>=0 else "自动"
    var title:String="原地前跃" if prop=="distance" and params.defaults[clip].has("retention") else FIELDS[prop]
    if prop in ["max_wall","step_height"]:suffix="%.3f" % base
    _label(fields,title,20,y,155,24)
    _label(fields,"基准 "+suffix,172,y,115,24,13,C_SUB)
    labels[prop]=_label(fields,"",284,y,100,24,14,C_HI)
    labels[prop].horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var slide:HSlider=_add(fields,HSlider.new(),20,y+(22 if narrow else 28),363,23)
    slide.min_value=bounds.x
    slide.max_value=bounds.y
    slide.step=bounds.z
    slide.value=v if v>=0 else .12
    controls[prop]=slide
    slide.value_changed.connect(func(value):
        params.put(clip,prop,value)
        _summary())
    rows+=1

func _summary():
    for prop in labels:
        var v:float=params.get_value(clip,prop)
        labels[prop].text="%.2f %s" % [v,UNITS[prop]] if v>=0 else "自动"
        if prop in ["max_wall","step_height"]:labels[prop].text="%.3f 米" % v
    var rate:float=params.get_value(clip,"rate")
    var duration:float=params.get_value(clip,"duration",actual_length)
    effective=rate*actual_length/duration
    if clip in [&"Run",&"Jog"]:
        effective*=actor.Motion.rate(clip,params.get_value(clip,"speed")/actor.fit.factor)
    elif clip in [&"WallLeft",&"WallRight"]:
        effective=rate*params.get_value(clip,"speed")/(5.22*actor.fit.factor)
    elif clip in [&"RunIn",&"RunOut",&"CrouchIn",&"CrouchOut"]:
        effective=rate*actual_length/{"RunIn":.36,"RunOut":.5,"CrouchIn":.32,"CrouchOut":.32}[clip]
    elif clip in [&"Jump",&"Fall",&"Land",&"TurnSmallL",&"TurnSmallR"]:
        effective=rate*{"Jump":1.62,"Fall":.81,"Land":2.1,"TurnSmallL":2.95,"TurnSmallR":2.95}[clip]
    elif actor.Motion.NATIVE.has(clip):
        effective*=actor.Motion.rate(clip,params.get_value(clip,"speed")/actor.fit.factor)
    detail.text="预览   %.1f 帧/秒      片段时长   %.2f 秒" % [30*effective,actual_length/effective]
    var flip:=clip in [&"FrontFlip",&"FrontFlipB"]
    if flip:
        var sp:float=params.get_value("Run","speed")
        hint.text="越障上限 %.1f 厘米    ·    冲刺后腾空约 %.2f 米/秒" % [100.*params.get_value(clip,"max_wall"),sp*params.get_value(clip,"retention")]
    elif clip in [&"CartwheelLeft",&"CartwheelRight"]:
        var metres:float=params.get_value(clip,"distance")*actor.fit.factor
        hint.text="当前身高横移 %.2f 米    ·    %.2f 秒    ·    双手撑地" % [metres,params.seconds(clip)]
    elif params.defaults[clip].has("max_wall"):
        hint.text="本体型上限 %.1f 厘米    ·    需有安全落脚面" % (100.*params.get_value(clip,"max_wall"))
    elif clip==&"SneakRoll":hint.text="蹲下按 X，沿输入方向翻滚，结束后保持潜行"
    elif clip in [&"Run",&"Jog"]:hint.text="步频随移动速度与身高调整，倍率只影响本动作"
    else:hint.text="原地预览，接触与路径以试跑场为准"

func _scrub(v:float):
    if seeking:return
    playing=false
    preview_pos=v
    play_btn.text="播放"
    _sample()

func _step(direction:int):
    _scrub(clampi(roundi(preview_pos*30)+direction,0,frame_total-1)/30.0)

func _restart():
    preview_pos=0
    playing=true
    play_btn.text="暂停"
    _sample()

func _toggle():
    playing=not playing
    play_btn.text="暂停" if playing else "播放"

func _place():
    var sz:=get_viewport().get_visible_rect().size
    var factor:=minf(sz.x/1280.,sz.y/720.)
    canvas.scale=Vector2.ONE*factor
    canvas.position=(sz-Vector2(1280,720)*factor)*.5

func _process(dt:float):
    if not visible or not current:return
    _place()
    if playing:
        preview_pos=fposmod(preview_pos+dt*effective,actual_length)
        _sample()

func _sample():
    current.seek(preview_pos,true)
    var p:=preview_pos/actual_length
    var y:=0.
    if params.defaults[clip].has("height"):
        var phase:=clampf(inverse_lerp(params.get_value(clip,"takeoff"),params.get_value(clip,"touchdown"),p),0.,1.)
        y=4*phase*(1-phase)*params.get_value(clip,"height")*actor.fit.factor
    elif clip==&"Vault":y=actor.Course.point(&"Vault",Vector3.ZERO,Vector3.ZERO,.80,p).y
    elif clip==&"Mantle":y=.26
    inspect_model.position.y=y
    view_cam.size=3.16 if params.defaults[clip].has("height") else 2.55
    view_cam.position.y=1.74 if view_cam.size>3 else 1.46
    frame_label.text="第 %02d 帧      %.2f / %.2f 秒" % [mini(frame_total,floori(preview_pos*30+.001)+1),preview_pos/effective,actual_length/effective]
    seeking=true
    bar.value=preview_pos
    seeking=false
