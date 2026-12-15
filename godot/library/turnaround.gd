extends SubViewport
## A reference sheet and three clean orthographic renders from the same rig.
## Each view owns its camera. The live model, input and selected take stay put.
const Avatar=preload("res://library/avatar.gd")
const SIZE:=Vector2i(2400,1440)
const CELL:=Vector2i(960,960)
const SCALE:=480.
const FLOOR:=1160.
const BELOW:=.045
const CENTERS:=[459.,1200.,1941.]
const VIEWS:=["front","side","back"]
const INK:=Color("12243a")
const SKY:=Color("263f5c")
const MUTED:=Color("afc5da")
const WHITE:=Color("edf5ff")
const LIME:=Color("baf46d")
const RINGS:=[Color("78e6ff"),Color("c2f680"),Color("ffc777")]
const SECTIONS:=["chest","waist","seat"]

var _data: Dictionary
var _full:=false
var _views: Array[SubViewport]=[]
var _font:=SystemFont.new()
var _bold:=SystemFont.new()
var _paper:=Control.new()
var _labels:=Control.new()
var _bottom:=0.
var _offset:=0.

func _init() -> void:
    size=SIZE
    disable_3d=true
    render_target_update_mode=SubViewport.UPDATE_DISABLED
    _font.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    _bold.font_names=_font.font_names
    _bold.font_weight=720

func _view(source: Node3D,index: int) -> void:
    var view:=SubViewport.new()
    view.own_world_3d=true
    view.transparent_bg=true
    view.size=CELL
    view.msaa_3d=Viewport.MSAA_4X
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(view)
    _views.append(view)
    view.add_child(source)
    # The side camera in the studio looks from +X (Blender keypad 3).
    source.rotation.y=-index*PI*.5
    Avatar.reference_pose(source.find_children("*","AnimationPlayer",true,false)[0],_full)
    var x: float=_offset if index==1 else 0.
    var camera:=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=CELL.y/SCALE
    camera.position=Vector3(x,_bottom-BELOW+.5*camera.size,4.)
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color(0.,0.,0.,0.)
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("d2deff")
    env.ambient_light_energy=.61
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.tonemap_white=4.7
    env.ssao_enabled=true
    env.ssao_radius=.195
    env.ssao_intensity=1.95
    camera.environment=env
    view.add_child(camera)
    for side in 2:
        var light:=DirectionalLight3D.new()
        view.add_child(light)
        light.position=Vector3(3.,5.,4.) if not side else Vector3(-4.,3.,-3.)
        light.look_at(Vector3.ZERO)
        light.light_color=Color("fff6f2") if not side else Color("aec5fc")
        light.light_energy=1.18 if not side else .45
        light.shadow_enabled=not side
        light.directional_shadow_max_distance=9.
        light.shadow_normal_bias=.53
        light.shadow_bias=.02
    var photo:=TextureRect.new()
    photo.texture=view.get_texture()
    photo.position=Vector2(CENTERS[index]-.5*CELL.x,FLOOR+BELOW*SCALE-CELL.y)
    photo.size=CELL
    add_child(photo)

func _line(node: Control,a: Vector2,b: Vector2,tint: Color,width:=1.) -> void:
    node.draw_line(a,b,tint,width,true)

func _background() -> void:
    _paper.draw_rect(Rect2(Vector2.ZERO,SIZE),INK)
    _paper.draw_rect(Rect2(0,172,SIZE.x,1044),SKY)
    var fine:=Color("cee6ff10")
    var major:=Color("cee6ff29")
    for i in 21:
        var y:=FLOOR-i*SCALE*.10
        _line(_paper,Vector2(108,y),Vector2(SIZE.x-52,y),major if i%5==0 else fine)
        _line(_paper,Vector2(95 if i%5==0 else 101,y),Vector2(123,y),MUTED,1.5)
    for column in CENTERS:
        for i in range(-7,8):
            var x: float=column+i*SCALE*.1
            _line(_paper,Vector2(x,200),Vector2(x,FLOOR),major if i==0 else fine)
    _line(_paper,Vector2(108,FLOOR),Vector2(SIZE.x-52,FLOOR),MUTED,1.6)

func _text(x: float,y: float,s: String,px: int,tint:=WHITE,weight:=false,align: float=0.) -> void:
    var font:=_bold if weight else _font
    var span:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    _labels.draw_string(font,Vector2(roundf(x-span*align),roundf(y)),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,tint)

func _mark(index: int,section: int) -> void:
    var data: Dictionary=_data.sections[SECTIONS[section]]
    var y:=FLOOR-(float(data.height_m)-_bottom)*SCALE
    var a:=INF
    var b:=-INF
    for p in data.hull_xz:
        var w: float=p[0] if index==0 else -p[1]-_offset if index==1 else -p[0]
        a=minf(a,CENTERS[index]+w*SCALE)
        b=maxf(b,CENTERS[index]+w*SCALE)
    _line(_labels,Vector2(a,y),Vector2(b,y),Color(RINGS[section],.79),2.4)
    for x in [a,b]:
        _labels.draw_circle(Vector2(x,y),5.,RINGS[section],true,-1.,true)

func _foreground() -> void:
    var name:=Avatar.title(_data.profile)
    var kind:=("小翼与鳞尾" if Avatar.with_tail else "龙角与小翼") if _full else "人体基准"
    _labels.draw_rect(Rect2(62,48,8,80),LIME)
    _text(100,76,"动 作 训 练 场     /     体 型 资 料",23,LIME,true)
    _text(98,139,name+"    ·    "+kind,46,WHITE,true)
    _text(2336,76,"正交三视图     /     中立体，尾部取待机帧" if _full and Avatar.with_tail else "正交三视图     /     中立姿势",32,WHITE,true,1.)
    _text(2336,130,"单位  cm        每格  10 cm        原图  480 px / m",24,MUTED,false,1.)
    for i in range(0,21,5):
        _text(80,FLOOR-i*SCALE*.10+7,str(i*10),22,MUTED,false,1.)
    for i in 3:
        for j in 3:
            _mark(i,j)
        _text(CENTERS[i],1200,["正面","侧面","背面"][i],25,WHITE,true,.5)
    var fields:=["净身高","肩关节间距","胸围","腰围","臀围","上肢骨长","下肢骨长"]
    var values: Array=[_data.body_height_m,_data.shoulder_joints_m]
    for key in SECTIONS:
        values.append(_data.sections[key].length_m)
    values.append_array([_data.arm_joints_m,_data.leg_joints_m])
    for i in fields.size():
        var cx:=192.+i*336.
        var tint: Color=RINGS[i-2] if i>=2 and i<=4 else MUTED
        _text(cx,1274,fields[i],25,tint,true,.5)
        _text(cx,1335,"%.1f"%(float(values[i])*100.),44,WHITE,true,.5)
        if i:
            _line(_labels,Vector2(cx-168,1252),Vector2(cx-168,1338),SKY,2.)
    _text(65,1400,"围度取躯干外轮廓，净身高不含头发和角。上肢量肩至腕，下肢量髋至踝。",23,MUTED)
    _text(2336,1400,"模型编号   "+String(_data.body_sha256).left(10).to_upper(),21,MUTED,false,1.)

func _prepare(id: String,full: bool) -> bool:
    var model:=Avatar.make(id)
    if not model:
        return false
    _data=JSON.parse_string(FileAccess.get_file_as_string("res://library/creatures/measurements/"+id+".json"))
    var player: AnimationPlayer=model.find_children("*","AnimationPlayer",true,false)[0]
    if _data.profile!=id or _data.body_sha256!=player.get_animation_library(&"").get_meta("body_sha256"):
        model.free()
        return false
    _full=full and model.find_child("Wings",true,false)!=null
    _offset=.365 if _full and Avatar.with_tail else 0.
    for m: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        if m.name==&"Mannequin":
            _bottom=m.mesh.get_aabb().position.y
        if not _full and m.name in [&"Hair",&"Horns",&"Tail",&"Wings"]:
            m.visible=false
    _paper.size=SIZE
    add_child(_paper)
    _paper.draw.connect(_background)
    var models: Array[Node3D]=[model,model.duplicate(),model.duplicate()]
    for i in 3:
        _view(models[i],i)
    _labels.size=SIZE
    add_child(_labels)
    _labels.draw.connect(_foreground)
    render_target_update_mode=SubViewport.UPDATE_ALWAYS
    return true

func save_views(id: String,full: bool,folder: String) -> bool:
    if DisplayServer.get_name()=="headless" or not _prepare(id,full):
        return false
    for i in 5:
        await RenderingServer.frame_post_draw
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:
        return false
    var info:={"profile":id,"body_sha256":_data.body_sha256,"extensions":_full,
        "tail_pose":"idle:0" if _full and Avatar.with_tail else "",
        "pixels_per_metre":SCALE,"viewport_px":[CELL.x,CELL.y],"pose":"rest","views":{}}
    for i in 3:
        var view:=_views[i]
        var pixels:=view.get_texture().get_image()
        if not pixels or pixels.is_empty():
            return false
        var rect:=pixels.get_used_rect()
        if rect.size.y<.8*CELL.y or rect.position.x<=0 or rect.end.x>=CELL.x or rect.end.y>=CELL.y or rect.position.y<=0:
            push_error("三视图超出范围或模型为空 "+id+" "+VIEWS[i]+" "+str(rect))
            return false
        if pixels.save_png(folder.path_join(VIEWS[i]+".png"))!=OK:
            return false
        var center: Vector3=view.get_camera_3d().position
        info.views[VIEWS[i]]={"yaw_degrees":-90*i,"center_x_m":center.x,"center_height_m":center.y}
    var page:=get_texture().get_image()
    if not page or page.is_empty() or page.save_png(folder.path_join("sheet.png"))!=OK:
        return false
    var file:=FileAccess.open(folder.path_join("reference.json"),FileAccess.WRITE)
    if not file:
        return false
    file.store_string(JSON.stringify(info,"  ")+"\n")
    file.close()
    return true
