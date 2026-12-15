extends "movement_reel.gd"
# Simultaneous controls, separate physics spaces. Encode at 60 fps.
const ROW:=268
const PX:=116.
const EDGE:=765.
const START_FRAME:=14
const COUNT:=120
var players:=[]
var labels:=[]
var line_button:Label
var readout:Label
var seen:=[false,false]
var positions:=[0.,0.]

func add_lane(index:int):
    var y:=80+index*(ROW+12)
    var color:=TEAL if index else AMBER
    box(32,y,1216,ROW,Color("142e3b"),9)
    box(32,y+24,4,42,color,2)
    label("新版" if index else "原版",56,y+18,190,52,30,color)
    label("1.15 ×    /    1.18 秒" if index else "1.00 ×    /    1.36 秒",56,y+72,210,34,18,INK)
    box(56,y+124,182,1,Color("31505c"))
    var state=label("准备",56,y+138,192,37,18,PALE)
    var span=label("0.00 米",54,y+175,216,62,36,color)
    var pane:=SubViewportContainer.new()
    pane.position=Vector2(282,y)
    pane.size=Vector2(966,ROW)
    holder.add_child(pane)
    var viewport:=SubViewport.new()
    viewport.size=Vector2i(966,ROW)
    viewport.own_world_3d=true
    viewport.msaa_3d=Viewport.MSAA_2X
    viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    pane.add_child(viewport)
    stage=Node3D.new()
    viewport.add_child(stage)
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("1b3b48")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("d4e2ff")
    env.ambient_light_energy=.55
    for j in 2:
        var sun:=DirectionalLight3D.new()
        sun.rotation_degrees=Vector3(-35,18,0) if j==0 else Vector3(-29,-93,0)
        sun.light_energy=1.35 if j==0 else .91
        sun.light_color=Color("fff5eb") if j==0 else Color("9be4ef")
        stage.add_child(sun)
    solid(Vector3(0.,-.25,START),Vector3(14.,.5,5.),Color("112734"))
    slab(stage,Vector3(0.,-.005,START),Vector3(14.,.01,5.),Color("6f929c"))
    for j in range(-9,10):
        if j%2==0:
            slab(stage,Vector3(.5*j,1.,START-1.),Vector3(.009,2.5,.01),Color("294958"))
        slab(stage,Vector3(.5*j,-.04,START+.9),Vector3(.012,.083 if j%2==0 else .04,.02),Color("7795a2"))
    var instance=load("res://Character.tscn").instantiate()
    instance.local_player=true
    stage.add_child(instance)
    instance.set_process_input(false)
    players.append(instance)
    var cam:=Camera3D.new()
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.size=ROW/PX
    cam.environment=env
    var center:=(ROW*.5-37.)/PX
    cam.position=Vector3(0.,center,START+7.)
    stage.add_child(cam)
    cam.make_current()
    var marker=box(0,y+ROW-41,15,7,color,3)
    var origin=box(0,y+ROW-40,3,15,PALE,1)
    var trace=box(0,y+ROW-39,1,3,color,1)
    var end_mark=box(0,y+ROW-47,2,19,color,1)
    labels.append([state,span,marker,origin,trace,end_mark])
    for j in range(-3,4):
        var tick=label("0" if j==0 else "%d m"%j,EDGE+j*PX-32,y+ROW-25,64,23,14,PALE)
        tick.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func build():
    font.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
    font.font_weight=530
    holder=Control.new()
    root.add_child(holder)
    holder.size=Vector2(1280,720)
    box(0,0,1280,720,BG)
    title=label("",32,10,930,57,30)
    var tag=label("同步起手    /    1× 原速",913,14,335,46,20,TEAL)
    tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    for j in 2:add_lane(j)
    box(32,650,152,45,Color("21504e"),7)
    line_button=label("",32,649,152,46,20,TEAL)
    line_button.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    readout=label("",204,648,742,48,19,INK)
    var tag2=label("F2   /   056 左    057 右",898,648,350,48,18,PALE)
    tag2.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func run():
    var argv:=OS.get_cmdline_user_args()
    if argv.size()<2 or not argv.has("--test") or not DirAccess.dir_exists_absolute(argv[-1]):
        push_error("Use -- --test <output directory> to keep the player profile unchanged.")
        quit(1)
        return
    output=argv[-1]
    smoke=OS.get_cmdline_user_args().has("--smoke")
    build()
    await process_frame
    for j in 8:await physics_frame
    for shot in 4:
        var ht:=1.35 if shot<2 else 1.68
        var face:=1 if shot%2==0 else -1
        var side:="right" if face==1 else "left"
        var key:="CartwheelRight" if face==1 else "CartwheelLeft"
        var at:=-1.58*face
        title.text="侧手翻    /    %.2f 米角色     ·     向%s横移" % [ht,"右" if face==1 else "左"]
        line_button.text="D   +   F" if face==1 else "A   +   F"
        readout.text="同一起点      新版早约 0.18 秒收势，横移多 %.2f 米" % ((3.15-2.73808)*ht/1.68)
        seen=[false,false]
        for a in players:
            if not a.set_dimensions(ht,1.):
                push_error("body size")
                quit(1)
                return
            a.reset_player()
            a.position.x=at
            a.tuning.changes.clear()
        players[0].tuning.put(key,"rate",1.)
        players[0].tuning.put(key,"distance",2.73808)
        for j in 8:await physics_frame
        for frame in COUNT:
            if frame==START_FRAME:
                Input.action_press(side)
                Input.action_press("flip_forward")
            if frame==START_FRAME+2:
                Input.action_release(side)
                Input.action_release("flip_forward")
            await physics_frame
            await process_frame
            for j in 2:
                var a=players[j]
                var x:float=a.position.x
                var parts:Array=labels[j]
                if a.action=="Cartwheel" and not seen[j]:
                    positions[j]=a._start.x
                    seen[j]=true
                var anchor:float=positions[j] if seen[j] else x
                parts[0].text="侧手翻中" if a.action=="Cartwheel" else ("已站稳" if seen[j] else "准备")
                parts[1].text="%.2f 米" % absf(x-anchor)
                parts[2].position.x=EDGE+x*PX-7.5
                parts[3].position.x=EDGE+anchor*PX-1.5
                parts[4].position.x=EDGE+minf(x,anchor)*PX
                parts[4].size.x=maxf(1.,absf(x-anchor)*PX)
                parts[5].position.x=EDGE+(anchor+face*(3.15 if j else 2.73808)*ht/1.68)*PX-1.
            if smoke and frame not in [5,48,86,119]:continue
            await RenderingServer.frame_post_draw
            if root.get_texture().get_image().save_jpg(output+"/frame_%04d.jpg"%counter,.97)!=OK:
                quit(1)
                return
            counter+=1
        for j in 2:
            var a=players[j]
            var actual:float=(a.position.x-positions[j])*face
            print("PAIR ",[shot,j,ht,side,actual,a.flight.duration])
            if not seen[j] or not a.is_on_floor() or a.action!="" or absf(actual-(3.15 if j else 2.73808)*ht/1.68)>.005:
                push_error("cartwheel comparison")
                quit(1)
                return
    print("MOVIE FRAMES ",counter)
    quit()
