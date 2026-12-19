extends SceneTree
## Deterministic, offline demonstration of the shipped player and inspector.
## No input injection or desktop capture. The runner owns the movement;
## this script supplies controller inputs on 60 Hz ticks and a second camera.
const DT := 1. / 60.
const LIME := Color("bcf657")
const INK := Color("102136ef")
const PALE := Color("c4d5ec")
const NAMES := ["白龙娘","女性灰模","男性灰模"]
const CHAPTERS := ["白龙娘","起跳与落地","低姿切换","绿台上下","低栏翻越","高墙缓降","前空翻","急停与侧翻","踺子接后空翻","保持朝向","实机回看","动作检视"]
const STUNTS := ["蓝墙前翻","蓝墙后翻","绿台连招","踢月转体","助跑踢月","蹬墙后翻","两种跑姿"]
var chapters:=CHAPTERS
var stunts_only:=false

var world
var actor
var studio
var ui
var lens := Camera3D.new()
var chapter := 0
var sequence := 0
var title := ""
var detail := ""
var keys := ""
var directory := ""
var frame := 0
var stride := 1
var skip_before := 0
var stop_after := 0
var failed := false
var seen := {}
var cut := false
var last_y := 0.
var camera_offset := Vector3(3.85,.58,1.07)
var view_mode := "track"
var use_lab_ui := false
var raw_studio := false
var shot_at := 0
var wall_orbit_at := -1

func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or not args[0].is_absolute_path() or DisplayServer.get_name()=="headless":
        printerr("Specify an absolute output folder and a graphics driver.")
        quit(1)
        return
    directory=args[0]
    if DirAccess.make_dir_recursive_absolute(directory)!=OK:
        quit(1)
        return
    stride=maxi(1,int(args[1])) if args.size()>1 else 1
    skip_before=int(args[2]) if args.size()>2 else 0
    stop_after=int(args[3]) if args.size()>3 else 0
    stunts_only="--stunts" in args
    if stunts_only:
        chapters=STUNTS
    Engine.physics_ticks_per_second=60
    _film.call_deferred()

func _check(value: bool,why: String) -> void:
    if not value:
        failed=true
        push_error("%d %s  ·  %s"%[frame,title,why])

func _chapter(part: int,headline: String,sub: String,commands: String) -> void:
    if chapter!=part:
        print("CHAPTER ",part," ",frame," ",chapters[part-1])
    chapter=part
    title=headline
    detail=sub
    keys=commands
    sequence+=1
    shot_at=frame
    print("SHOT ",sequence," ",frame," ",title,"  ",keys)

func _paint() -> void:
    if use_lab_ui:
        ui._paint()
        return
    var w: float=ui.panel.size.x
    var h: float=ui.panel.size.y
    var label: String="动作训练场     /     %02d    %s"%[chapter,chapters[chapter-1]]
    var length: float=maxf(ui._width(title,31,true),ui._width(label,17,true))+68.
    ui._plate(34,30,length,101,INK,11)
    ui._plate(53,50,5,60,LIME,2)
    ui._text(76,67,label,17,PALE,true)
    ui._text(76,109,title,31,Color.WHITE,true)
    var who: String=NAMES[world.profile]
    if raw_studio:
        who+="    ·    "+str(world.skeleton.get_bone_count())+" 骨"
    else:
        who+="    ·    "+actor.action_label
    var end: float=ui._width(who,18,true)+40.
    ui._plate(w-end-34,30,end,46,INK,9)
    ui._text(w-end-14,60,who,18,LIME,true)
    var key_span: float=ui._width(keys,20,true)+42.
    var sub_span: float=ui._width(detail,20)+44.
    ui._plate(34,h-100,sub_span,53,INK,9)
    ui._text(56,h-66,detail,20,Color.WHITE)
    ui._plate(w-34-key_span,h-100,key_span,53,LIME,9)
    ui._text(w-13-key_span,h-66,keys,20,Color("122639"),true)
    var pitch: float=(w-64.)/chapters.size()
    for n in chapters.size():
        ui._plate(34+n*pitch,h-24,pitch-5,4,LIME if n<chapter else Color("10213677"),2)

func _output() -> void:
    if frame>=skip_before and (not stop_after or frame<stop_after) and (frame%stride==0 or frame==shot_at):
        ui.panel.queue_redraw()
        await RenderingServer.frame_post_draw
        var path:=directory.path_join("%05d.jpg"%frame)
        var shot:=root.get_texture().get_image()
        _check(shot.save_jpg(path,.97)==OK,"写帧失败")
    frame+=1

func _event(code: int) -> void:
    var e:=InputEventKey.new()
    e.pressed=true
    e.physical_keycode=code
    actor._unhandled_input(e)
    world._unhandled_input(e)

func _step(z: int,sprint: bool,key: int=0,grip:=false,x:=0) -> void:
    actor._key=key
    actor._drive(DT,x,z,sprint,grip)
    seen[actor._anim.current_animation]=true

func _camera() -> void:
    var origin: Vector3=actor.position
    var y:=origin.y+.97
    var forward:=.08
    if view_mode=="low" or view_mode=="tunnel":
        var ratio:=0.
        if actor._pose==actor.PRONE:
            ratio=1.
        elif actor._pose==actor.DUCK:
            ratio=.35
        if actor._goal:
            var next:=1. if actor._goal==actor.PRONE else .35 if actor._goal==actor.DUCK else 0.
            ratio=lerpf(ratio,next,smoothstep(.12,.8,actor._elapsed/actor._duration))
        y-=ratio*.51
    if view_mode=="wall" or view_mode=="green":
        y=1.03+.87*origin.y
        if view_mode=="wall":
            forward=clampf((origin.z+2.28)*.25,-.42,.48)
    if view_mode=="acro":
        y=1.12+.30*origin.y
        if actor._action in actor.ROLLS:
            y=.78
    if view_mode=="edge":
        # Keep the take-off plane visible. Only lower the lens after
        # the performer has descended below it, then follow the roll.
        var wall:=origin.x>0.
        var high:=1.85 if wall else 1.2
        y=lerpf(1.26,1.37+.47*high,smoothstep(0.,high,origin.y))
        forward=-.47 if chapter==2 else .58
        if actor._action in actor.ROLLS:
            y=.93
    if view_mode=="rebound":
        y=1.28+.16*origin.y
        forward=.22
    last_y=y if cut else lerpf(last_y,y,.22)
    cut=false
    var target:=Vector3(origin.x,last_y,origin.z-forward)
    var offset:=camera_offset
    if view_mode=="wall" and wall_orbit_at>=0:
        # Cross the wall while the actor turns on top, so the hand support
        # and the solid edge stay visible throughout the descent.
        var angle:=lerpf(.26,-.42,smoothstep(0.,36.,frame-wall_orbit_at))
        offset.x=4.8*cos(angle)
        offset.z=4.8*sin(angle)
    lens.global_position=target+offset
    lens.look_at(target)
    actor._camera.global_transform=lens.global_transform
    actor._fade_panels(.033)

func _play(ticks: int,z:=0,sprint:=false,key:=0,grip:=false,x:=0) -> void:
    for i in ticks:
        await physics_frame
        _step(z,sprint,key if i==0 else 0,grip,x)
        if i%2==1:
            _camera()
            await _output()

func _until_ready(grip:=false) -> void:
    for i in 160:
        if actor._action==&"" or actor._braced:
            return
        await _play(2,0,false,0,grip)
    _check(false,"动作未完成")

func _setup(profile: int,lane: int,mode: String,offset: Vector3,approach:=0.) -> void:
    if studio.active:
        studio.leave()
    raw_studio=false
    use_lab_ui=false
    lens.make_current()
    if world.profile!=profile:
        _check(world.choose(profile),"切换模型失败")
    actor.reset_player(lane)
    actor.set_physics_process(false)
    actor.set_process(false)
    if lane<0:
        actor.position.x=7.85
    view_mode=mode
    camera_offset=offset
    lens.fov=42.
    cut=true
    seen.clear()
    await physics_frame
    for j in 5:
        _step(0,false)
    if approach>0.:
        for j in 400:
            if actor.position.z+2.<=approach:
                break
            _step(-1,mode=="swift")
        _check(actor.position.z+2.<=approach,"接近失败")

func _open_studio() -> void:
    if not studio.active:
        _check(studio.enter(actor,ui,"dragonkin"),"进入检视失败")
    studio.set_process(false)
    studio.playing=false
    raw_studio=true
    world.refresh()

func _intro() -> void:
    _open_studio()
    studio.select_clip("idle",0.,true)
    _event(KEY_4)
    _chapter(1,"灰模与动作","白龙娘  ·  龙角与尖耳","M    检视       4    头部")
    for i in 66:
        studio.yaw=lerpf(-.55,.35,smoothstep(0.,80.,i))
        studio.seek_to(i/30.)
        await _output()
    _event(KEY_4)
    _chapter(1,"共用主骨架","66 根人形主骨，加上小翼、角与龙尾","B    骨架       T    切换体型")
    studio.zoom=1.08
    for i in 98:
        studio.yaw=lerpf(.31,2.63,smoothstep(-12.,113.,i))
        studio.seek_to(fmod(i/30.,studio.duration))
        await _output()

func _jump() -> void:
    await _setup(2,-1,"acro",Vector3(3.97,.37,-1.12))
    _chapter(2,"原地纵跳","蓄力、双脚蹬地、屈膝落地","空格")
    await _play(12)
    await _play(124,0,false,KEY_SPACE)
    _check(seen.has(&"jump_land"),"未落地")
    await _setup(1,-1,"acro",Vector3(4.2,.4,-.72))
    _chapter(2,"走动跨跳","按支撑脚选择左右脚片段","W  ＋  空格")
    await _play(44,-1)
    await _play(110,-1,false,KEY_SPACE)
    _check(seen.has(&"walk_jump_air") or seen.has(&"walk_jump_r_air"),"未跨跳")
    await _setup(0,-1,"acro",Vector3(4.35,.55,1.6))
    _chapter(2,"冲刺接跑跳","松开方向后仍会带着惯性向前","Shift  ＋  W  ＋  空格")
    await _play(48,-1,true)
    await _play(36,-1,true,KEY_SPACE)
    await _play(76)
    _check(seen.has(&"run_jump_land") or seen.has(&"run_jump_r_land"),"跑跳未落地")

func _low() -> void:
    await _setup(1,-1,"low",Vector3(3.87,.40,-1.05))
    _chapter(3,"走入半蹲，再起跑","重心随脚步下降，起身后接冲刺","W  →  C  →  Shift ＋ C")
    await _play(52,-1)
    await _play(125,-1,false,KEY_C)
    await _play(76,-1,true,KEY_C)
    _check(seen.has(&"crouch_walk") and seen.has(actor.sprint_clip()),"没有起跑")
    await _setup(0,1,"tunnel",Vector3(-3.93,.50,-1.48),.94)
    _chapter(3,"贴地匍匐","靠近绿台趴下，用前臂交替撑拉","1  →  Z  →  W")
    await _play(90,0,false,KEY_Z)
    await _play(174,-1)
    _chapter(3,"低顶下后退","保持面朝通道，切换前后两段实录","S  →  W")
    await _play(70,1)
    await _play(72,-1)
    _check(seen.has(&"crawl_back"),"没有匍匐后退")

func _obstacle(lane: int,move: String,run:=false) -> void:
    await _play(2,-1,run,KEY_F)
    _check(actor._action==move,"未触发 "+move)
    await _until_ready()
    _check(actor._action==&"" and actor.is_on_floor(),"未抵达目标 "+str(lane))

func _course() -> void:
    await _setup(0,1,"green",Vector3(-4.64,1.10,.87),1.62)
    _chapter(4,"同一座绿台，也能攀上","手撑台面，迈步上到平台","1  →  W  →  F")
    await _play(22,-1)
    await _obstacle(1,"mantle")
    await _play(12)
    await _play(128,-1)
    _chapter(4,"从边缘主动跃下","按平台落差计算腾空时长","空格")
    await _play(2,0,false,KEY_SPACE)
    await _until_ready()
    await _play(42)
    _check(seen.has(&"mantle_drop"),"未跃下")
    await _setup(1,2,"track",Vector3(3.39,1.13,-1.16),1.65)
    _chapter(5,"双手撑栏","低速接近，双手支撑跨过低栏","2  →  W  →  F")
    await _play(24,-1)
    await _obstacle(2,"vault")
    await _play(16)
    await _setup(2,2,"swift",Vector3(3.85,1.23,.93),3.55)
    _chapter(5,"冲刺单手飞越","速度和起动距离决定使用哪条记录","Shift  ＋  W  →  F")
    await _play(24,-1,true)
    await _obstacle(2,"run_vault",true)
    await _play(30,-1,true)

func _wall() -> void:
    await _setup(0,3,"wall",Vector3(4.65,.78,1.22),1.7)
    _chapter(6,"攀上 1.85 米高墙","双手承重、收膝、在窄墙上站稳","3  →  W  →  F")
    await _play(20,-1)
    await _obstacle(3,"wall")
    wall_orbit_at=frame
    await _play(24)
    _chapter(6,"转身扶边","长按可以停住，松开就会落地","长按  F")
    await _play(2,0,false,KEY_F,true)
    await _until_ready(true)
    _check(actor._braced,"未扶边")
    await _play(62,0,false,0,true)
    _chapter(6,"重新撑上墙顶","保持双手接触，再把重心移回墙顶","扶边时按空格")
    await _play(2,0,false,KEY_SPACE,true)
    await _until_ready()
    _check(seen.has(&"ledge_recover"),"未撑回")
    await _play(44,-1)
    _chapter(6,"转身、缓降、松手落地","轻按可直接完成全部下墙动作","轻按  F")
    await _play(2,0,false,KEY_F)
    await _until_ready()
    await _play(34)
    _check(actor.is_on_floor() and actor.position.y<.01,"缓降落点错误")

func _acro() -> void:
    await _setup(0,0,"acro",Vector3(4.42,.27,-.96))
    _chapter(7,"短垫步前空翻","从实录最后一步切入，保留蹬地","Q")
    await _play(128,0,false,KEY_Q)
    _check(seen.has(&"frontflip"),"未前翻")
    await _setup(0,-1,"acro",Vector3(4.56,.35,1.16))
    _chapter(7,"助跑前空翻","助跑后接更长的腾空段","Shift  ＋  W  →  Q")
    await _play(44,-1,true)
    await _play(80,-1,true,KEY_Q)
    _chapter(7,"触地接滚翻","下降时按 V，屈膝承重后接肩背滚翻","V")
    await _play(30,-1,true,KEY_V)
    _check(seen.has(&"run_frontflip") and actor._action==&"landing_roll","未在触地时接翻滚")
    await _until_ready()
    await _play(24)
    await _setup(0,-1,"acro",Vector3(4.12,.48,-.68))
    _chapter(8,"冲刺急停，后翻闪避","先刹住向前的惯性，再向后撤出","Shift  ＋  W  →  E")
    await _play(50,-1,true)
    await _play(124,0,false,KEY_E)
    _check(seen.has(&"run_backflip"),"未急停后翻")
    await _setup(0,0,"acro",Vector3(-.67,.49,-4.66))
    _chapter(8,"冲刺侧空翻","横向位移随镜头朝向变化","Shift  ＋  W  →  A ＋ X")
    await _play(44,-1,true)
    await _play(156,0,true,KEY_X,false,-1)
    _check(seen.has(&"run_sideflip_left"),"未侧翻")
    await _setup(0,0,"acro",Vector3(-4.28,.49,-1.22))
    _chapter(9,"从助跑到落地，一次动捕","双手先后撑地，双脚回弹接后空翻","U")
    await _play(8)
    await _play(264,0,false,KEY_U)
    _check(seen.has(&"roundoff_backflip") and actor._facing.z>.98,"连翻方向错误")

func _facing() -> void:
    await _setup(0,-1,"track",Vector3(-1.39,.51,-4.23))
    _chapter(10,"保持朝向","并步横移，向后倒走","L  →  A  →  D  →  S")
    _event(KEY_L)
    await _play(76,0,false,0,false,-1)
    await _play(80,0,false,0,false,1)
    await _play(66,1)
    _check(seen.has("strafe_left") and seen.has("strafe_right") and seen.has("walk_back"),"缺少定向步法")
    _chapter(10,"半蹲潜行","保持后退，压低重心继续迈步","S  ＋  C  →  A  →  S")
    await _play(38,1,false,KEY_C)
    await _play(94,0,false,0,false,-1)
    await _play(94,1)
    _check(seen.has("crouch_left") and seen.has("crouch_back"),"缺少定向半蹲")
    _event(KEY_L)
    await _setup(0,0,"track",Vector3(-1.39,.51,-4.23))

func _rewind() -> void:
    _chapter(11,"实机回看","在游戏里定格，再查看刚才的混合姿势","P  →  ←  →  ←")
    # Record the same samples the live physics loop would have collected.
    # The film uses its own clock, so no input from the desktop is needed.
    for i in 129:
        await physics_frame
        _step(-1 if i<30 else 0,i<30,KEY_Q if i==30 else 0)
        actor.recent.record(actor,DT)
        if i%2==0:
            _camera()
            await _output()
    _check(seen.has("run_frontflip"),"回看没有记录到助跑前空翻")
    _event(KEY_P)
    _event(KEY_LEFT)
    _event(KEY_LEFT)
    _check(actor.recent.offset==30 and actor.recent.current().clip=="run_frontflip","回看没有定位到半秒前")
    use_lab_ui=true
    actor._camera.make_current()
    actor._camera.orbit=Vector2(-.63,.15)
    actor._camera.zoom=3.55
    for i in 28:
        actor._process(DT)
    for i in 108:
        actor._camera.orbit.x=lerpf(-.63,-1.96,smoothstep(0.,90.,i))
        if i>=73 and i%4==0:
            _event(KEY_PERIOD)
        actor._process(2.*DT)
        await _output()
    _event(KEY_P)
    _check(not actor.frozen and not actor.recent.offset,"实机回看未复位")

func _review() -> void:
    _open_studio()
    _chapter(12,"动作检视","检查双手支撑和反弹","M")
    use_lab_ui=true
    studio.select_clip("run_roundoff_backflip",0.,true)
    studio.yaw=1.71
    studio.pitch=.085
    Engine.time_scale=.35
    studio.playing=true
    for i in 48:
        studio.seek_to(.34+i*.35/30.)
        await _output()
    Engine.time_scale=1.
    studio.playing=false
    _chapter(12,"同帧对照","三种体型的手掌支撑位置","T")
    studio.seek_to(.9)
    for profile in [0,1,2]:
        if profile:
            _event(KEY_T)
        _check(world.profile==profile and absf(studio.at-.9)<.001,"换体型丢失检视帧")
        for i in 34:
            await _output()
    _event(KEY_T)
    Engine.time_scale=.35
    studio.playing=true
    for i in 116:
        studio.seek_to(.90+i*.35/30.)
        await _output()
    Engine.time_scale=1.
    studio.playing=false
    _chapter(12,"量体","中立姿势","Y")
    _event(KEY_Y)
    for i in 73:
        studio.yaw=.24+.79*smoothstep(0.,73.,i)
        studio._camera_pose()
        await _output()

func _stunts() -> void:
    for front in [true,false]:
        await _setup(0,5,"edge",Vector3(6.20,.45,.63 if front else -.63))
        if front:
            _chapter(1,"台沿起跳","1.85 米落差    ·    按台面的剩余距离缩短垫步","5    →    Q")
        else:
            _chapter(2,"向后撤出","1.85 米落差    ·    先蹬地，翻过墙沿再屈膝落地","5    →    E")
        await _play(22)
        await _play(2,0,false,KEY_Q if front else KEY_E)
        _check(actor._flight!=null,"高台未规划下落")
        await _until_ready()
        _check(actor.is_on_floor() and actor.position.y<.01,"高台未触地")
        await _play(16)
    await _setup(0,4,"edge",Vector3(5.58,.43,-.4))
    _chapter(3,"前翻接肩背滚翻","1.20 米落差    ·    在下降时按 V，屈膝后接滚翻","4    →    Q    →    V")
    await _play(18)
    await _play(42,0,false,KEY_Q)
    await _play(2,0,false,KEY_V)
    await _until_ready()
    _check(seen.has("landing_roll"),"缺少落地滚翻")
    await _play(20)
    await _setup(0,0,"acro",Vector3(3.48,.36,-2.52))
    _chapter(4,"转髋与收腿","光学动捕 143    ·    上步转体，落地时回身","空地    I")
    await _play(16)
    await _play(2,0,false,KEY_I)
    await _until_ready()
    _check(seen.has("moon_twist"),"缺少原地转体")
    await _play(20)
    await _setup(1,0,"acro",Vector3(4.28,.65,.64))
    _chapter(5,"加速步切入","同一条实录    ·    冲刺切入时保留更长的水平位移","Shift + W    →    I")
    await _play(34,-1,true)
    await _play(2,-1,true,KEY_I)
    await _until_ready()
    _check(seen.has("run_moon_twist"),"缺少助跑转体")
    await _play(24)
    for profile in [0,2]:
        await _setup(profile,3,"rebound",Vector3(4.65,.42,1.1) if profile==0 else Vector3(4.25,.26,-.05),2.34)
        if profile==0:
            _chapter(6,"反蹬离墙","光学动捕 044    ·    从斜面改到直墙，右脚踩实再后翻","3    →    W    →    I")
        else:
            _chapter(6,"支撑脚慢放","半速回放    ·    比较不同腿长的蹬墙位置","3    →    W    →    I")
        for n in 56:
            if actor.position.z+2.<=1.64:
                break
            await _play(2,-1)
        if profile==0:
            await _play(2,-1,false,KEY_I)
            await _until_ready()
        else:
            for i in 165:
                await physics_frame
                _step(0,false,KEY_I if i==0 else 0)
                _camera()
                await _output()
                if actor._action==&"":
                    break
        _check(seen.has("wall_rebound") and actor._action==&"","缺少蹬墙后翻")
        await _play(20)

    # One uninterrupted run. F2 changes the source cycle in place.
    await _setup(0,-1,"track",Vector3(3.93,.28,-.84))
    _chapter(7,"跑酷助跑","跑酷 119   ·   原片取自单手飞越前的助跑","Shift + W")
    await _play(90,-1,true)
    _check(actor._anim.current_animation==&"parkour_run","未进入跑酷冲刺")
    _event(KEY_F2)
    _chapter(7,"常规奔跑","ACCAD C03   ·   保持 4.9 米每秒，比较髋部起伏和抬腿","F2    切换跑姿")
    await _play(80,-1,true)
    _check(actor._anim.current_animation==&"run","未切回常规奔跑")
    _event(KEY_F2)
    _chapter(7,"跑酷冲刺接前翻","在同一步切回跑酷，保持方向接助跑前翻","F2    →    Q")
    await _play(46,-1,true)
    await _play(2,-1,true,KEY_Q)
    await _until_ready()
    _check(seen.has(&"run_frontflip") and actor.is_on_floor(),"跑酷助跑未接前翻")
    await _play(18)

func _film() -> void:
    world=load("res://main.tscn").instantiate()
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    actor.set_process(false)
    studio=world.get_node("Studio")
    ui=world.get_node("HUD")
    ui.panel.draw.disconnect(ui._paint)
    ui.panel.draw.connect(_paint)
    world.add_child(lens)
    await physics_frame
    await physics_frame
    if stunts_only:
        await _stunts()
    else:
        await _intro()
        await _jump()
        await _low()
        await _course()
        await _wall()
        await _acro()
        await _facing()
        await _rewind()
        await _review()
    print("FILM_FAILED" if failed else "FILM_OK"," frames=",frame)
    quit(1 if failed else 0)
