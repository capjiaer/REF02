extends "movement_reel.gd"
# The real courtyard supplies all collisions. The profile view draws a slice
# of those same box shapes in the current lane, without other lanes in front.
const SHOTS:=[
    ["F11    /    从楼梯侧面抓沿","空格起跳   →   离地后点一下 E   →   松手","侧沿 2.40 米",14,1.35,4.54,.86,110,"ReachUp"],
    ["F10    /    跳上高一级的台阶","空格起跳   →   点 E   →   收脚站稳","升高 60 厘米",13,1.35,3.64,.93,82,"StepUp"],
    ["F6    /    靠近楼梯前滚","走到台阶前   →   站姿按 X","升高 42 厘米",9,1.35,2.72,.83,75,"Roll"],
    ["F9    /    背对楼梯后翻","保持背对楼梯   →   按 G","升高 42 厘米",12,1.35,3.04,.72,94,"BackFlip"],
    ["6    /    坡面向上翻转","走到坡中段   →   按 F","坡度 32%",5,1.35,3.56,1.12,91,"FrontFlip"]
]
var pad:Label
var floor_at:float
var input_done:=false
var seen:=false
func level(id:int):
    var shot:Array=SHOTS[id]
    stage=load("res://Playground.tscn").instantiate()
    view.add_child(stage)
    var court:Node3D=stage.get_node("Courtyard")
    court.hide()
    stage.get_node("Overlay").hide()
    actor=stage.get_node("Character")
    actor.set_process_input(false)
    for j in 8:await physics_frame
    if not actor.set_dimensions(shot[4],1.):
        push_error("Cannot apply body size")
        quit(1)
        return
    actor.reset_player(shot[3])
    if id==2:actor.position.x=15.23
    if id==4:actor.position=Vector3(7.,.74,-3.66)
    actor.tuning.choice=0
    var at:Vector3=actor.position
    floor_at=0. if id==0 else (.6 if id==1 else (.685 if id==4 else 0.))
    at.y=floor_at
    var forward:Vector3=[Vector3.FORWARD,Vector3.RIGHT,Vector3.LEFT,Vector3.LEFT,Vector3.FORWARD][id]
    var side:=forward.cross(Vector3.UP)
    var height:float=shot[5]
    var aim:=at+forward*float(shot[6])+Vector3.UP*(height*.5-(.46 if id==4 else .36))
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
    camera.position=aim+side*11.
    stage.add_child(camera)
    camera.look_at(aim)
    camera.make_current()
    for k in range(-8,10):
        slab(stage,at-side*2.7+forward*k+Vector3.UP*2.0,Vector3(.007,8.,.007),Color("244956"))
    slab(stage,Vector3(at.x,-.48,at.z),Vector3(16.,.96,16.),Color("112733"))
    slab(stage,Vector3(at.x,-.006,at.z),Vector3(16.,.012,16.),Color("80a6ad"))
    for body in court.get_children():
        if not body is StaticBody3D:continue
        var shape=body.get_child(0).shape
        if not shape is BoxShape3D:continue
        if absf((body.position-at).dot(side))>.77:continue
        var dim:Vector3=shape.size
        if id<2 and absf(dim.x-1.54)>.01:continue
        if id in [2,3] and absf(dim.x-1.9)>.01:continue
        if id==4 and absf(dim.x-3.6)>.01:continue
        var tr:Transform3D=body.transform
        var surface:MeshInstance3D=slab(stage,tr.origin,dim,Color("53747c"))
        surface.basis=tr.basis
        var rim:MeshInstance3D=slab(stage,tr*Vector3(0.,dim.y*.5-.019,0.),dim*Vector3(1.,0.,1.)+Vector3(.006,.038,.006),Color("ffb971"))
        rim.basis=tr.basis
        if id!=4:
            var seam:MeshInstance3D=slab(stage,tr.origin-forward*absf(forward.dot(dim))*.5,dim*(Vector3.ONE-forward.abs())+Vector3(.007,.001,.007),Color("365763"))
            seam.basis=tr.basis
    pad=label("身高   1.35 米",53,102,188,42,17,PALE)

func caption(id:int,i:int):
    if i==[16,16,9,9,9][id]:input_done=true
    var word:String=["起跳","起跳","准备前滚","背对楼梯","坡面站定"][id]
    if id<2:
        if i<5:word="站定"
        if input_done:word="点 E   ·   等待抓沿" if id==0 else "点 E   ·   接上阶"
    if actor.action==SHOTS[id][8]:
        seen=true
        word=["抓沿撑起","收脚上阶","前滚上阶","后翻上阶","向上前翻"][id]
    if seen and actor.action=="" and actor.is_on_floor():word="站稳"
    status.text=word
    metric.text=SHOTS[id][2]
    if id<2:
        if i<5:description.text="空格起跳   →   离地后点 E"
        elif i<16:description.text="空格已松开    /    正在上升"
        elif i<27:description.text="E 只点一下    ·    已松开按键"
        else:description.text=SHOTS[id][1]

func run():
    var argv:=OS.get_cmdline_user_args()
    if argv.size()<2 or not argv.has("--test") or not DirAccess.dir_exists_absolute(argv[-1]):
        push_error("Use -- --test <output directory> to keep the player profile unchanged.")
        quit(1)
        return
    output=argv[-1]
    smoke=OS.get_cmdline_user_args().has("--smoke")
    layout()
    await process_frame
    for id in SHOTS.size():
        title.text=SHOTS[id][0]
        description.text=SHOTS[id][1]
        number.text="0%d   /   05" % (id+1)
        await level(id)
        input_done=false
        seen=false
        for j in 10:await physics_frame
        var total:int=SHOTS[id][7]
        for i in total:
            if id<2:
                if i==4:Input.action_press("jump")
                if i==6:Input.action_release("jump")
                if i==16:Input.action_press("vault")
                if i==17:Input.action_release("vault")
            else:
                var button:String=["roll","flip_back","flip_forward"][id-2]
                if i==9:Input.action_press(button)
                if i==11:Input.action_release(button)
            await physics_frame
            await process_frame
            if actor.chooser.visible:
                push_error("unexpected menu")
                actor.chooser.choose(0)
            progress.size.x=W*float(i+1)/total
            caption(id,i)
            if smoke and i not in [8,17,27,41,59,total-1]:continue
            await RenderingServer.frame_post_draw
            var img:=root.get_texture().get_image()
            if img.save_jpg(output+"/frame_%04d.jpg"%counter,.96)!=OK:
                quit(1)
                return
            counter+=1
        print("TAKE ",id," ",actor.fit.height," ",actor.position," ",actor.clip," ",actor.action," ",actor.is_on_floor()," ",seen," ",actor._notice)
        if not seen or not actor.is_on_floor() or actor.action!="" or absf(actor.fit.height-1.35)>.001:
            push_error("incomplete action")
            quit(1)
            return
        stage.free()
        pad.free()
    print("MOVIE FRAMES ",counter)
    quit()
