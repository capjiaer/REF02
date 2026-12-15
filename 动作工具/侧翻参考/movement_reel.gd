extends SceneTree
# Records physics frames. Encode the resulting jpegs at 30 fps for half speed.
const W:=1216
const H:=498
const BG:=Color("0b1c26")
const INK:=Color("f2f7f8")
const PALE:=Color("b4cdd5")
const TEAL:=Color("70eed3")
const AMBER:=Color("ffbc7c")
const START:=6.5
const CUTS:=[
    ["侧手翻    /    原始手感","CMU 90_02    ·    基准身高 1.68 米","1.36 秒     2.74 米",2.46,1.56,94],
    ["侧手翻    /    加速与延长","A 或 D   +   F    ·    双手间距保持不变","1.18 秒     3.15 米",2.46,1.56,83],
    ["腾空侧翻    /    当前动作","CMU 90_08    ·    A 或 D   +   G","058    /    059",2.46,.66,80],
    ["助跑侧空翻    /    动捕候选","hhtools 144    ·    源数据 120 Hz    ·    角色重定向","参考，未绑定按键",2.57,2.12,145],
    ["团身侧空翻    /    换角度复看","hhtools 144    ·    保留原始转向和助跑末步","参考，未绑定按键",2.29,3.47,78]
]
var holder:Control
var font:=SystemFont.new()
var stage:Node3D
var camera:Camera3D
var view:SubViewport
var actor:CharacterBody3D
var source:Node3D
var raw:AnimationPlayer
var model:Skeleton3D
var row_labels:=[]
var title:Label
var description:Label
var number:Label
var status:Label
var metric:Label
var progress:Panel
var counter:=0
var output:=""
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


func solid(p:Vector3,dim:Vector3,tint:Color):
    var body:=StaticBody3D.new()
    var box_shape:=BoxShape3D.new()
    box_shape.size=dim
    var collider:=CollisionShape3D.new()
    collider.shape=box_shape
    body.add_child(collider)
    body.position=p
    stage.add_child(body)
    if tint.a>0.:slab(stage,p,dim,tint)
    return body

func layout():
    font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
    font.font_weight=530
    holder=Control.new()
    root.add_child(holder)
    holder.size=Vector2(1280,720)
    box(0,0,1280,720,BG)
    number=label("",34,19,135,55,22,TEAL)
    title=label("",153,16,810,57,32)
    var tag=label("0.5×   慢放       /       对照",935,20,313,48,19,PALE)
    tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var area:=SubViewportContainer.new()
    area.position=Vector2(32,90)
    area.size=Vector2(W,H)
    holder.add_child(area)
    view=SubViewport.new()
    view.own_world_3d=true
    view.size=Vector2i(W,H)
    view.msaa_3d=Viewport.MSAA_2X
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    area.add_child(view)
    box(32,600,1216,4,Color("254351"),2)
    progress=box(32,600,1,4,TEAL,2)
    box(32,626,201,59,Color("1b3a45"),10)
    status=label("",32,626,201,59,22,TEAL)
    status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    description=label("",261,622,675,67,20,INK)
    metric=label("",929,622,319,67,20,AMBER)
    metric.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func build_world(id:int):
    var height:float=CUTS[id][3]
    var mid:float=CUTS[id][4]
    stage=Node3D.new()
    view.add_child(stage)
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("1b3b48")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("c2dcec")
    env.ambient_light_energy=.5
    for j in 2:
        var sun:=DirectionalLight3D.new()
        sun.rotation_degrees=Vector3(-36,65,0) if j==0 else Vector3(-17,-96,0)
        sun.light_energy=1.38 if j==0 else .84
        sun.light_color=Color("fff8e7") if j==0 else Color("b8efff")
        stage.add_child(sun)
    camera=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=height
    camera.environment=env
    var y:=height*.5-.38
    camera.position=Vector3(7.,y,START-mid)
    stage.add_child(camera)
    if id==4:camera.position=Vector3(-6.,y+1.32,START-mid-2.8)
    camera.look_at(Vector3(0.,y,START-mid))
    camera.make_current()
    for label_node in row_labels:label_node.free()
    row_labels=[]
    solid(Vector3(0.,-.25,0.),Vector3(6.,.50,50.),Color("112733"))
    slab(stage,Vector3(0.,-.005,0.),Vector3(6.,.010,50.),Color("7797a0"))
    for i in range(-10,25):
        var z:=START-.5*i
        if id==4:
            slab(stage,Vector3(0.,.0001,z),Vector3(5.99,.001,.008),Color("365662"))
            continue
        if i%2==0:
            slab(stage,Vector3(-2.,2.5,z),Vector3(.02,5.,.006),Color("244956"))
        slab(stage,Vector3(3.2,-.036,z),Vector3(.025,.072 if i%2==0 else .038,.012),Color("71919b"))
        var x:=640.+(.5*i-mid)*H/height
        if x>65 and x<1215 and i%2==0:
            var item=label(str(int(i/2))+" m",x-31,588-.38*H/height+10.,62,26,14,PALE)
            item.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            row_labels.append(item)
    if id>=3:
        var doc:=GLTFDocument.new()
        var state:=GLTFState.new()
        var err:=doc.append_from_file(get_script().resource_path.get_base_dir()+"/Side144.glb",state)
        if err!=OK:push_error("Missing reference clip")
        source=doc.generate_scene(state)
        source.position.z=START
        source.rotation.y=PI
        stage.add_child(source)
        raw=source.find_child("AnimationPlayer",true,false)
        model=source.find_children("*","Skeleton3D",true,false)[0]
        var coat:=StandardMaterial3D.new()
        coat.albedo_color=Color("fbd2a2")
        coat.roughness=.69
        for skin in source.find_children("*","MeshInstance3D",true,false):
            if skin.name=="Body":skin.material_override=coat
        raw.play("Side144")
        raw.pause()
        raw.seek(0.,true)
        return
    actor=load("res://Character.tscn").instantiate()
    actor.local_player=true
    stage.add_child(actor)
    actor.set_process_input(false)
    actor.orbit.rotation.y=-PI*.5
    actor.model.rotation.y=PI*.5
    if id==0:
        actor.tuning.put("CartwheelLeft","distance",2.73808)
        actor.tuning.put("CartwheelLeft","rate",1.)
    camera.make_current()

func pose(id:int,i:int):
    metric.text=CUTS[id][2]
    if id>=3:
        var sample:int=i if id==3 else i+53
        raw.seek(minf(sample/60.,2.4),true)
        status.text="助跑" if sample<53 else ("侧向起跳" if sample<73 else ("团身翻转" if sample<97 else ("落地" if sample<114 else "重新站稳")))
        return
    status.text="起势"
    if actor.action==&"Cartwheel":
        var phase:float=actor._clock/actor._duration
        if phase>.3:status.text="双手撑地" if phase<.68 else "落脚"
    elif actor.action==&"Aerial":status.text="腾空侧翻"
    elif i>24:status.text="站稳"

func run():
    output=OS.get_cmdline_user_args()[-1]
    smoke=OS.get_cmdline_user_args().has("--smoke")
    layout()
    await process_frame
    for id in CUTS.size():
        title.text=CUTS[id][0]
        description.text=CUTS[id][1]
        number.text="0%d   /   05" % (id+1)
        build_world(id)
        for k in ["left","right","flip_forward","flip_back"]:
            if InputMap.has_action(k):Input.action_release(k)
        for j in 7:await physics_frame
        var total:int=CUTS[id][5]
        for i in total:
            if id<3:
                var btn:="flip_back" if id==2 else "flip_forward"
                if i==4:
                    Input.action_press("left")
                    Input.action_press(btn)
                if i==6:
                    Input.action_release("left")
                    Input.action_release(btn)
            await physics_frame
            await process_frame
            progress.size.x=W*float(i+1)/total
            pose(id,i)
            if smoke and i not in [7,24,40,54,66,85,total-1]:continue
            await RenderingServer.frame_post_draw
            var img:=root.get_texture().get_image()
            if img.save_jpg(output+"/frame_%04d.jpg"%counter,.96)!=OK:
                quit(1)
                return
            counter+=1
        if id>=3:print("REFERENCE ",raw.current_animation_length)
        else:print("TAKE ",id," ",actor.position," ",actor.clip," ",actor.action," ",actor.is_on_floor()," ",actor.hint)
        stage.free()
    print("MOVIE FRAMES ",counter)
    quit()
