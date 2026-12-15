extends SceneTree
## Two independent instances of the actual training scene. Compare a drop
## with and without a height-aware path, or two runs with identical input.
const DT:=1./60.
const GREEN:=Color("bcf657")
const PALE:=Color("c2d3eb")
const CORAL:=Color("ffb593")
const INK:=Color("102137")
const SIDES:=["平地轨迹复现","落差适配"]
const CLIPS:=["frontflip","backflip"]
const TITLES:=["Q   前空翻","E   后空翻"]
var actors: Array=[]
var lenses: Array[Camera3D]=[]
var ui
var path: String
var frame:=0
var part:=0
var ticks:=0
var touch:=[0,0]
var stride:=1
var failed:=false
var sprints:=false

func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or not args[0].is_absolute_path() or DisplayServer.get_name()=="headless":
        printerr("Specify an absolute folder and a graphics driver.")
        quit(1)
        return
    path=args[0]
    if DirAccess.make_dir_recursive_absolute(path)!=OK:
        quit(1)
        return
    if args.size()>1:
        stride=maxi(1,int(args[1]))
    sprints="--sprints" in args
    Engine.physics_ticks_per_second=60
    _run.call_deferred()

func _make_stage(side: int) -> void:
    var view:=SubViewport.new()
    view.size=Vector2i(800,780)
    view.own_world_3d=true
    view.msaa_3d=Viewport.MSAA_2X
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(view)
    var scene=load("res://main.tscn").instantiate()
    view.add_child(scene)
    scene.get_node("HUD").hide()
    if sprints:
        _backdrop(scene)
    var actor=scene.get_node("Runner")
    actor.set_physics_process(false)
    actor.set_process(false)
    actors.append(actor)
    var camera:=Camera3D.new()
    scene.add_child(camera)
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=6.15
    camera.make_current()
    lenses.append(camera)
    var plate:=TextureRect.new()
    root.add_child(plate)
    plate.texture=view.get_texture()
    plate.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    plate.size=Vector2(718,700)
    plate.position=Vector2(722.*side,93)
    if side==0:
        ui=scene.get_node("HUD")

func _backdrop(scene: Node) -> void:
    # A non-physical screen behind the runners keeps the course arrows
    # away from the wrists and knees. Leave the track and metre marks visible.
    var screen:=MeshInstance3D.new()
    var quad:=QuadMesh.new()
    quad.size=Vector2(48,4)
    var paint:=StandardMaterial3D.new()
    var wash:=GradientTexture2D.new()
    wash.gradient=Gradient.new()
    wash.gradient.colors=PackedColorArray([Color("152d44"),Color("476985")])
    wash.fill_to=Vector2.DOWN
    paint.albedo_texture=wash
    paint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    quad.material=paint
    screen.mesh=quad
    screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    screen.rotation.y=PI*.5
    screen.position=Vector3(6.4,2.,0.)
    scene.add_child(screen)

func _paint() -> void:
    ui._plate(0,0,1440,93,INK,0)
    ui._plate(0,793,1440,107,INK,0)
    ui._plate(718,93,4,700,INK,0)
    if sprints:
        _paint_sprints()
        return
    ui._text(34,38,"动作训练场     /     蓝墙落差   1.85 米",17,PALE,true)
    ui._text(34,75,TITLES[part],29,Color.WHITE,true)
    ui._text(603,56,"按键后   %4.2f  秒"%(maxi(0,ticks)*DT),26,Color.WHITE,true)
    ui._text(1124,56,"同帧对照    /    60 Hz    /    原速",18,PALE,true)
    for side in 2:
        var x:=side*722.
        var tint:=GREEN if side else CORAL
        ui._plate(x+25,116,190,49,Color("102137ed"),9)
        ui._plate(x+43,131,5,20,tint,2)
        ui._text(x+61,148,SIDES[side],21,Color.WHITE,true)
        var line: String="等待起跳" if ticks<=0 else "动作进行中"
        if touch[side]>0:
            line="首次落脚     %d 帧   /   %.2f 秒"%[touch[side],touch[side]*DT]
        var span:=minf(1.,maxi(0,ticks)/210.)
        ui._text(x+32,839,line,24,tint,true)
        ui._plate(x+32,863,650,5,Color("475872"),2)
        if span>0.:
            ui._plate(x+32,863,650.*span,5,tint,2)
        if touch[side]>0:
            ui._plate(x+30+650.*touch[side]/210.,857,5,17,Color.WHITE,2)

func _paint_sprints() -> void:
    ui._text(34,38,"动作训练场     /     同速对照",17,PALE,true)
    ui._text(34,75,"冲刺跑姿",29,Color.WHITE,true)
    ui._text(509,56,"Shift + W    /    F2 切换跑姿",25,Color.WHITE,true)
    ui._text(1142,56,"侧面    /    原速" if part==0 else "前侧    /    半速",21,PALE,true)
    for side in 2:
        var x:=side*722.
        var tint:=GREEN if side else CORAL
        var actor=actors[side]
        var player: AnimationPlayer=actor._anim
        var active: bool=player.current_animation==actor.sprint_clip()
        ui._plate(x+25,116,298,49,Color("102137ed"),9)
        ui._plate(x+43,131,5,20,tint,2)
        var label: String="跑酷冲刺    /    Parkour 119" if side else "常规奔跑    /    ACCAD C03"
        ui._text(x+61,148,label,19,Color.WHITE,true)
        var seconds: float=player.get_animation(actor.sprint_clip()).length
        var elapsed: float=player.current_animation_position/seconds if active else 0.
        ui._text(x+32,839,"%4.2f 米/秒"%actor.speed_mps,24,tint,true)
        var info: String="左右脚周期   %.3f 秒"%seconds if active else str(actor.action_label)
        ui._text(x+438,837,info,20,PALE,true)
        ui._plate(x+32,863,650,5,Color("475872"),2)
        if active:
            ui._plate(x+32,863,650.*elapsed,5,tint,2)
            ui._plate(x+355,857,4,17,Color.WHITE,2)

func _output() -> void:
    if frame%stride==0:
        ui.panel.queue_redraw()
        await RenderingServer.frame_post_draw
        var shot:=root.get_texture().get_image()
        if shot.save_jpg(path.path_join("%05d.jpg"%frame),.97)!=OK:
            push_error("写帧失败")
            failed=true
    frame+=1

func _sprint_comparison() -> void:
    for view in 2:
        part=view
        print("CHAPTER ",part+1," ",frame," ","同速起跑与制动" if part==0 else "跑姿半速对照")
        for side in 2:
            var actor=actors[side]
            actor.reset_player()
            actor.position.x=8.
            if actor.parkour_sprint!=(side==1):
                var event:=InputEventKey.new()
                event.pressed=true
                event.physical_keycode=KEY_F2
                actor._unhandled_input(event)
        # Both pass through the same start take. On the second pass,
        # show every 60 Hz tick at 30 fps, without retiming either runner.
        for tick in range(-20,239 if part==0 else 166):
            await physics_frame
            var moving:=tick>0 and tick<=186
            for side in 2:
                var actor=actors[side]
                actor._drive(DT,0,-1 if moving else 0,moving)
                var centre: Vector3=actor.position+Vector3(0,1.063,.07)
                var lens:=lenses[side]
                lens.size=2.74 if part==0 else 2.66
                # Keep the orthographic near plane inside the track railing.
                lens.position=centre+(Vector3(3.60,.61,.05) if part==0 else Vector3(2.91,.52,-2.23))
                lens.look_at(centre)
                if tick>=45 and moving:
                    var expected:=&"parkour_run" if side else &"run"
                    if actor._anim.current_animation!=expected or absf(actor.speed_mps-4.9)>.01:
                        push_error("跑步片段或速度异常 "+str([side,tick,actor._anim.current_animation,actor.speed_mps]))
                        failed=true
            if moving and actors[0].position.distance_to(actors[1].position)>.001:
                push_error("两侧位移不一致 "+str(tick))
                failed=true
            if (part==0 and tick%2==0) or (part==1 and tick>=46):
                await _output()
        print("SPRINT_MATCH ",part," ",actors[0].position," ",actors[1].position)

func _run() -> void:
    _make_stage(0)
    _make_stage(1)
    # Reuse the training HUD's text and contrast settings above both views.
    ui.get_parent().remove_child(ui)
    root.add_child(ui)
    ui.panel.draw.disconnect(ui._paint)
    ui.panel.draw.connect(_paint)
    ui.show()
    await physics_frame
    await physics_frame
    if sprints:
        await _sprint_comparison()
    else:
        await _drop_comparison()
    print("FILM_FAILED" if failed else "FILM_OK"," frames=",frame)
    quit(1 if failed else 0)

func _drop_comparison() -> void:
    for index in 2:
        part=index
        print("CHAPTER ",part+1," ",frame," ",TITLES[part])
        for side in 2:
            touch[side]=0
            var actor=actors[side]
            actor.reset_player(5)
            var centre:=Vector3(4.,2.26,-2.275+(-1.57 if part==0 else 1.03))
            var lens:=lenses[side]
            lens.position=centre+Vector3(7.7,.86,.31)
            lens.look_at(centre)
        for tick in range(-30,211):
            ticks=tick
            await physics_frame
            for side in 2:
                var actor=actors[side]
                if tick==1:
                    if side==0:
                        actor._begin(CLIPS[part])
                        actor._flight=null
                    else:
                        actor._key=KEY_Q if part==0 else KEY_E
                actor._drive(DT,0,0,false)
                if tick==1 and (actor._action!=CLIPS[part] or (actor._flight!=null)!=(side==1)):
                    push_error("未启动对应的空翻轨迹")
                    failed=true
                if tick>0 and touch[side]==0 and actor._model.global_position.y+actor._sole.lowest(false)<.03:
                    touch[side]=tick
            if tick%2==0:
                await _output()
        print("FIRST_SOLE ",CLIPS[part]," ticks=",touch)
        if touch[1]<=0 or touch[0]<=touch[1] or not actors[1].is_on_floor():
            push_error("空翻对照的触地时间或落点异常")
            failed=true
