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
    ["JogToFlip    /    原始片段","Quaternius   ·   Universal Animation Library 2","原始根位移",4.32,2.5,86],
    ["前空翻 A    /    助跑越障","Shift + W   →   F   →   保持前进","80 厘米矮墙",4.09,4.02,101],
    ["前空翻 B    /    近墙起跳","K 切换剪式摆腿    ·    F 前空翻","105 厘米矮墙",3.60,.95,82],
    ["跃起攀上高台    /    双手撑起","按 E    ·    抓住平台边沿并登顶","160 厘米平台",3.96,.86,86],
    ["潜行翻滚    /    低姿进出","C   →   W + X   →   继续潜行","122 厘米净高",2.55,1.30,83]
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
    var tag=label("0.5×   慢放       /       侧视",935,20,313,48,19,PALE)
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
    camera.look_at(Vector3(0.,y,START-mid))
    camera.make_current()
    for label_node in row_labels:label_node.free()
    row_labels=[]
    solid(Vector3(0.,-.25,0.),Vector3(6.,.50,50.),Color("112733"))
    slab(stage,Vector3(0.,-.005,0.),Vector3(6.,.010,50.),Color("7797a0"))
    for i in range(-10,25):
        var z:=START-.5*i
        if i%2==0:
            slab(stage,Vector3(-2.,2.5,z),Vector3(.02,5.,.006),Color("244956"))
        slab(stage,Vector3(3.2,-.036,z),Vector3(.025,.072 if i%2==0 else .038,.012),Color("71919b"))
        var x:=640.+(.5*i-mid)*H/height
        if x>65 and x<1215 and i%2==0:
            var item=label(str(int(i/2))+" m",x-31,588-.38*H/height+10.,62,26,14,PALE)
            item.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            row_labels.append(item)
    if id==0:
        var doc:=GLTFDocument.new()
        var state:=GLTFState.new()
        var err:=doc.append_from_file(get_script().resource_path.get_base_dir()+"/JogToFlip.glb",state)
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
        source.find_children("*","MeshInstance3D",true,false)[0].material_override=coat
        raw.play("JogToFlip")
        raw.pause()
        raw.seek(0.,true)
        return
    if id in [1,2,3]:
        var h:float=[0.,.80,1.05,1.60][id]
        var d:=2.25 if id==3 else .64
        var edge:float=[0.,4.66,.42,1.0][id]
        var center:=Vector3(0.,h*.5,START-edge-d*.5)
        solid(center,Vector3(3.1,h,d),Color("53747c"))
        slab(stage,Vector3(0.,h-.029,center.z),Vector3(3.11,.058,d+.012),Color("ffb971"))
        for level in range(1,int(h*4.)):
            slab(stage,Vector3(1.57,level*.25,center.z+.5*d-.068),Vector3(.02,.009,.132),Color("abc2bf"))
    if id==4:
        solid(Vector3(0.,1.306,START-1.53),Vector3(3.,.17,1.99),Color("57777e"))
        slab(stage,Vector3(0.,1.244,START-1.53),Vector3(3.05,.046,2.01),Color("ffb971"))
        for off in [-.95,.95]:
            slab(stage,Vector3(-1.14,.605,START-1.53+off),Vector3(.06,1.21,.054),Color("345767"))
    actor=load("res://Character.tscn").instantiate()
    actor.local_player=true
    stage.add_child(actor)
    actor.set_process_input(false)
    actor.tuning.choice=1 if id==2 else 0
    camera.make_current()

func pose(id:int,i:int):
    if id==0:
        raw.seek(minf(1.2,i/60.),true)
        var distance:float=model.get_bone_global_pose(model.find_bone("root")).origin.z
        metric.text="原片位移   %.2f 米" % distance
        status.text="助跑末步" if i<8 else ("团身前翻" if i<46 else ("落地收步" if i<72 else "片段结束"))
        return
    var names:={"SneakRoll":"潜行翻滚","ReachUp":"双手登台","FrontFlip":"前空翻","Run":"冲刺","RunIn":"起跑","CrouchWalk":"潜行","Idle":"站立","Crouch":"蹲姿"}
    status.text=names.get(actor.action,names.get(actor.clip,"准备"))
    if actor.action=="FrontFlip":
        status.text="起跳" if actor._clock<actor.flight.start else ("翻转越障" if actor._clock<actor.flight.end else "落地")
    if id==1 and actor.flight.stride.resumed:status.text="落地续跑"
    if id==3 and i>76 and actor.is_on_floor():status.text="站稳"
    metric.text=CUTS[id][2]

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
        for k in ["forward","sprint","flip_forward","vault","crouch","roll"]:
            if InputMap.has_action(k):Input.action_release(k)
        for j in 7:await physics_frame
        if id==4:
            Input.action_press("crouch")
            for j in 3:await physics_frame
            Input.action_release("crouch")
            for j in 24:await physics_frame
        var total:int=CUTS[id][5]
        for i in total:
            if id in [1,4] and i==0:
                Input.action_press("forward")
                if id==1:Input.action_press("sprint")
            var at:int=[0,35,4,4,14][id]
            var button:String=["","flip_forward","flip_forward","vault","roll"][id]
            if button!="" and i==at:Input.action_press(button)
            if button!="" and i==at+2:Input.action_release(button)
            await physics_frame
            await process_frame
            if id>0 and actor.chooser.visible:actor.chooser.choose(0)
            progress.size.x=W*float(i+1)/total
            pose(id,i)
            if smoke and i not in [8,27,42,66,total-1]:continue
            await RenderingServer.frame_post_draw
            var img:=root.get_texture().get_image()
            if img.save_jpg(output+"/frame_%04d.jpg"%counter,.96)!=OK:
                quit(1)
                return
            counter+=1
        if id==0:print("SOURCE ",raw.current_animation_length," ",metric.text)
        else:print("TAKE ",id," ",actor.position," ",actor.clip," ",actor.action," ",actor.is_on_floor()," ",actor.hint)
        stage.free()
    print("MOVIE FRAMES ",counter)
    quit()
