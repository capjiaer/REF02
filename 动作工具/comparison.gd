extends SceneTree
const TRACK_X:=224
const TRACK_W:=1024
const TRACK_H:=264
const H:=3.20
const EDGE:=1.04
const PRESS:=35
const LAST:=128
const BG:=Color("0a1923")
const BASE:=Color("132c3b")
const INK:=Color("f3f8fb")
const PALE:=Color("b4cdd5")
const OLD:=Color("ffbc7c")
const NEW:=Color("65ecd2")
const START:=6.5
var output: String
var actors:=[]
var lines:=[]
var font=SystemFont.new()
var title:Label
var timer:Label
var f_tag:Label
var f_bg:Panel
var f_help:Label
var holder:Control
var counter:=0
var went_air:=[false,false]
var crossed:=[false,false]
var smoke:=false

func _initialize():call_deferred("run")

func fill(c:Color,r:=0):
    var s:=StyleBoxFlat.new()
    s.bg_color=c
    s.set_corner_radius_all(r)
    return s

func box(x,y,w,h,c,r:=0):
    var p:=Panel.new()
    p.position=Vector2(x,y)
    p.size=Vector2(w,h)
    p.add_theme_stylebox_override("panel",fill(c,r))
    holder.add_child(p)
    return p

func label(value,x,y,w,h,px,ink:=INK):
    var l:=Label.new()
    l.position=Vector2(x,y)
    l.size=Vector2(w,h)
    l.text=value
    l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    l.add_theme_font_override("font",font)
    l.add_theme_font_size_override("font_size",px)
    l.add_theme_color_override("font_color",ink)
    holder.add_child(l)
    return l

func slab(parent,at,dims,tint):
    var mi:=MeshInstance3D.new()
    var mesh:=BoxMesh.new()
    mesh.size=dims
    var material:=StandardMaterial3D.new()
    material.albedo_color=tint
    material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    mesh.material=material
    mi.mesh=mesh
    mi.position=at
    mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(mi)
    return mi

func lane(index:int):
    var y:=84+index*278
    var tint:=NEW if index==1 else OLD
    box(32,y,1216,TRACK_H,BASE,8)
    box(32,y+26,4,37,tint,2)
    label("助跑前翻" if index else "固定距离",55,y+22,166,40,24,tint)
    var phase=label("起跑",55,y+65,163,32,17,PALE)
    var speed=label("0.00",55,y+103,124,59,42)
    label("米/秒",55,y+165,134,26,16,PALE)
    box(55,y+204,139,1,Color("31505c"))
    var dist=label("前进 0.00 米",55,y+211,164,38,18,tint)
    lines.append([phase,speed,dist])
    var area:=SubViewportContainer.new()
    area.position=Vector2(TRACK_X,y)
    area.size=Vector2(TRACK_W,TRACK_H)
    holder.add_child(area)
    var view:=SubViewport.new()
    view.own_world_3d=true
    view.size=Vector2i(TRACK_W,TRACK_H)
    view.msaa_3d=Viewport.MSAA_2X
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    area.add_child(view)
    var universe:=Node3D.new()
    view.add_child(universe)
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("1a3948")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("d4e2ff")
    env.ambient_light_energy=.53
    for j in 2:
        var lamp:=DirectionalLight3D.new()
        lamp.rotation_degrees=Vector3(-36,65,0) if j==0 else Vector3(-17,-96,0)
        lamp.light_energy=1.22 if j==0 else .80
        lamp.light_color=Color("fff6e6") if j==0 else Color("aadfff")
        universe.add_child(lamp)
    var body:=StaticBody3D.new()
    var collider:=CollisionShape3D.new()
    var floor_shape:=BoxShape3D.new()
    floor_shape.size=Vector3(7.,.5,40.)
    collider.shape=floor_shape
    body.add_child(collider)
    body.position.y=-.25
    universe.add_child(body)
    slab(universe,Vector3(0,-.25,0),Vector3(5,.5,40),Color("112734"))
    slab(universe,Vector3(0,-.005,0),Vector3(5,.01,40),Color("5d7b86"))
    for i in range(-2,25):
        var z:=START-.5*i
        if i%2==0:
            slab(universe,Vector3(-1,1.8,z),Vector3(.02,3.6,.008),Color("284858"))
        slab(universe,Vector3(1,-.033,z),Vector3(.05,.064 if i%2==0 else .034,.018),Color("77919a"))
        if i%4==0:
            var x:=TRACK_X+(EDGE+.5*i)*TRACK_H/H
            var l=label(str(i/2)+" m",x-24,y+232,48,26,14,PALE)
            l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var a=load("res://Character.tscn").instantiate()
    a.local_player=true
    universe.add_child(a)
    a.set_process_input(false)
    a.use_momentum=index==1
    actors.append(a)
    var camera:=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=H
    camera.environment=env
    var middle:=START+EDGE-.5*TRACK_W*H/TRACK_H
    camera.position=Vector3(6,1.145,middle)
    universe.add_child(camera)
    camera.look_at(Vector3(0,1.145,middle))
    camera.make_current()
    var marker=box(0,y+222,12,6,tint,2)
    lines[-1].append(marker)

func make_ui():
    font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
    font.font_weight=520
    holder=Control.new()
    holder.size=Vector2(1280,720)
    root.add_child(holder)
    box(0,0,1280,720,BG)
    title=label("",32,15,880,55,30)
    var tag=label("同步输入      /      0.5× 慢放",832,19,416,48,20,NEW)
    tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    for index in 2:lane(index)
    box(32,650,148,43,Color("245953"),7)
    label("Shift  +  W",52,649,135,45,19,NEW)
    label("持续冲刺",195,648,126,46,18,PALE)
    f_bg=box(317,650,48,43,Color("1d3948"),7)
    f_tag=label("F",335,648,40,46,20)
    f_help=label("准备前翻",380,648,320,46,18,PALE)
    timer=label("",825,648,423,46,18,PALE)
    timer.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func hud(frame:int):
    for i in 2:
        var a=actors[i]
        var track=lines[i]
        var phase="跑酷冲刺" if a.clip=="Run" else "加速起跑"
        if a.position.y>.065:went_air[i]=true
        if went_air[i] and a.is_on_floor():crossed[i]=true
        if a.action=="FrontFlip":
            phase="落地收势" if crossed[i] else ("空中翻转" if went_air[i] else "蹬地起跳")
        elif crossed[i]:phase="落地续跑"
        elif frame>=PRESS:phase="等待支撑脚"
        track[0].text=phase
        track[1].text="%.2f"%a.speed
        var d:float=START-a.position.z
        track[2].text="前进 %.2f 米"%d
        track[3].position.x=TRACK_X+(EDGE+d)*TRACK_H/H-6
    var pressed:=frame>=PRESS and frame<PRESS+12
    f_bg.add_theme_stylebox_override("panel",fill(NEW if pressed else Color("203947"),7))
    f_tag.add_theme_color_override("font_color",BG if pressed else INK)
    f_help.text="按下前翻" if pressed else ("前翻已触发" if frame>=PRESS else "准备前翻")
    timer.text="角色身高 1.68 米      /      场内时间 %.2f 秒" % ((frame+1)/60.)

func run():
    output=OS.get_cmdline_user_args()[-1]
    smoke=OS.get_cmdline_user_args().has("--smoke")
    make_ui()
    await process_frame
    for form in [0,1]:
        for k in actors[0].BINDINGS:Input.action_release(k)
        title.text="冲刺   →   前空翻 A   →   续跑       ·       团身" if form==0 else "冲刺   →   前空翻 B   →   续跑       ·       剪式摆腿"
        for a in actors:
            a.reset_player()
            a.tuning.choice=form
        went_air=[false,false]
        crossed=[false,false]
        for n in 9:await physics_frame
        Input.action_press("forward")
        Input.action_press("sprint")
        for frame in range(LAST+1):
            if frame==PRESS:Input.action_press("flip_forward")
            if frame==PRESS+2:Input.action_release("flip_forward")
            await physics_frame
            await process_frame
            hud(frame)
            if smoke and frame not in [20,61,94,LAST]:continue
            await RenderingServer.frame_post_draw
            var img:=root.get_texture().get_image()
            var path:=output+"/frame_%04d.jpg" % counter
            var err:=img.save_jpg(path,.96)
            if err!=OK:
                push_error("Could not write "+path)
                quit(1)
                return
            if frame in [20,61,94,LAST]:print("SNAP ",counter," form ",form," frame ",frame," z ",actors[0].position.z," / ",actors[1].position.z," poses ",actors[0].clip," / ",actors[1].clip)
            counter+=1
        if smoke:break
    print("MOVIE FRAMES ",counter)
    quit()
