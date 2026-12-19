extends SceneTree
## Multi-rate controller tests. No dependency on real keyboard state or a display.
var dt: float
var hz: int
var scene
var actor
var player: AnimationPlayer
var id: String
var errors := 0
var history := {}

func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    hz = int(args[0]) if not args.is_empty() else 60
    dt = 1.0/hz
    Engine.physics_ticks_per_second = hz
    create_timer(30.0).timeout.connect(func():
        printerr("TRANSITIONS_FAILED timeout")
        quit(1))
    _run.call_deferred()

func _check(ok: bool, reason: String) -> void:
    if not ok:
        if errors<12:
            push_error("%s %d Hz %s  %s" % [id,hz,reason,history.keys()])
        errors+=1

func _step(code := 0, x := 0, z := 0, sprint := false,grip := false) -> void:
    actor._key = code
    actor._drive(dt,x,z,sprint,grip)
    if player.current_animation:
        history[player.current_animation]=true
    _check(actor.global_transform.is_finite() and scene.body.global_transform.is_finite(),"姿态包含非有限数字")

func _go(seconds: float, z := -1, sprint := false, x := 0) -> void:
    for i in roundi(seconds*hz):
        _step(0,x,z,sprint)

func _reset(lane := 0) -> void:
    actor.reset_player(lane)
    _go(.075,0)
    history.clear()

func _rest() -> void:
    _check(actor.is_on_floor() and actor._action==&"" and actor.speed_mps<.015 and player.current_animation==&"idle","未收步站稳")

func _idle() -> void:
    _reset()
    var anchor: Vector3=actor.position
    _go(10.3,0)
    _check(player.current_animation=="look" and actor._action==&"" and anchor.distance_to(actor.position)<.002,"等待环顾时发生漂移或动作锁定")
    _step(0,0,-1,true)
    _check(player.current_animation=="run_start","环顾未立即让给起跑")
    _reset()
    _go(9.4,0)
    _step(KEY_SPACE)
    _check(actor._takeoff>0.,"环顾阻止了起跳")
    _reset()

func _gaits(sprint: bool) -> void:
    _reset()
    var gear := "run" if sprint else "walk"
    _go(.64,-1,sprint)
    _check(history.has(gear+"_start") and player.current_animation==(&"parkour_run" if sprint else &"walk"),"起步未接入循环")
    history.clear()
    var peak := 0.0
    for j in hz:
        var yaw: float = scene.body.rotation.y
        _step(0,0,1,sprint)
        peak = maxf(peak,absf(angle_difference(yaw,scene.body.rotation.y)))
    _check(history.has(gear+"_turn") and player.current_animation==(&"parkour_run" if sprint else &"walk") and peak/dt<15.0,"折返转角或步态错误 "+str(peak/dt))
    _check(cos(scene.body.rotation.y)>.995,"折返没有正对移动方向")
    _go(.65,0)
    _check(history.has(gear+"_stop") or history.has(gear+"_stop_mirror"),"缺少收步或急停")
    _rest()
    _reset()
    _go(.52,-1,sprint)
    _go(.06,0)
    _go(.13,-1,sprint)
    _step(KEY_SPACE,0,-1,sprint)
    _check(actor._takeoff>0.,"短暂停步后无法立即起跳")

func _steps() -> void:
    for side in [-1,1]:
        _reset()
        var start: Vector3 = actor.position
        _step(KEY_J,side)
        _go(1.,0)
        var clip := "step_left" if side<0 else "step_right"
        var target: Vector3 = player.get_animation(clip).get_meta("trajectory")[-1]
        var change: Vector3 = actor.position-start
        _check(history.has(clip) and absf(change.x+target.x)<.005 and change.x*side>.70 and absf(change.z)<.01,"侧向闪步偏移错误")
        _rest()

func _stance() -> void:
    _reset()
    _go(.4)
    var z: float = actor.position.z
    _step(KEY_C,0,-1)
    _go(.62)
    _check(_seen("walk_crouch") and player.current_animation==&"crouch_walk" and z-actor.position.z>.52,"行走中转半蹲不连续")
    _step(KEY_C,0,-1)
    _go(.6)
    _check(_seen("crouch_walk_rise") and player.current_animation==&"walk","蹲行未切回走路")
    _step(KEY_Z)
    _go(1.55,0)
    _step(KEY_C)
    _go(1.15,0)
    _check(history.has("prone_to_crouch") and actor._pose==actor.DUCK,"从匍匐到半蹲错误")
    _step(KEY_Z)
    _go(1.25,0)
    _check(history.has("crouch_to_prone") and actor._pose==actor.PRONE,"从半蹲到匍匐错误")
    _step(KEY_SPACE)
    _go(3.25,0)
    _check(history.has("crawl_exit") and history.has("jump_air"),"起身后没有接跳跃")
    _rest()
    _step(KEY_Z)
    _go(.58,0)
    _reset()
    _check(actor._pose == actor.HEIGHT and actor._goal == 0.0, "复位后仍有未完成的姿势切换")
    _rest()

func _seen(name: String) -> bool:
    return history.has(name) or history.has(name+"_mirror")

func _corners() -> void:
    for sprint in [false,true]:
        var kind: String="run" if sprint else "walk"
        for x in [-1,1]:
            _reset()
            _go(.52,-1,sprint)
            var start: Vector3=actor.position
            var link: String=kind+("_left_turn" if x<0 else "_right_turn")
            _go(.78,0,sprint,x)
            _check(history.has(link) and player.current_animation==(&"parkour_run" if sprint else &"walk"),"直角转弯未接回步态 "+link)
            var delta: Vector3=actor.position-start
            _check(delta.x*x>.43 and delta.z<-.06 and sin(scene.body.rotation.y)*x>.97,"转角路径或方向不符 "+link+" "+str(delta))
    _reset()
    actor.position.x=8.0
    _go(.7)
    _go(.6,-1,true)
    _go(.45)
    _check(_seen("walk_to_run") and _seen("run_to_walk") and player.current_animation==&"walk","走跑切换不完整")
    _go(.54,-1,true)
    _step(KEY_C,0,-1,true)
    _go(.67,-1,true)
    _check(_seen("run_crouch") and player.current_animation==&"crouch_walk","冲刺未接移动下蹲")
    _step(KEY_C,0,-1,true)
    _go(.65,-1,true)
    _check(_seen("crouch_run_rise") and player.current_animation==&"parkour_run","蹲起冲刺未接上")
    _reset(1)
    actor.position.z=-.85
    _step(KEY_Z)
    _go(1.58,0)
    _go(4.)
    var before: Vector3=actor.position
    _go(1.6,1)
    _check(player.current_animation==&"crawl_back" and actor._facing.z<-.99 and actor.position.z>before.z+.42,"通道内未保持朝向匍匐后退")
    _go(.45)
    _check(player.current_animation==&"crawl","匍匐前后切换失败")

func _toggle() -> void:
    var evt := InputEventKey.new()
    evt.physical_keycode=KEY_L
    evt.pressed=true
    actor._unhandled_input(evt)

func _face_steps() -> void:
    _reset()
    _check(not actor.footwork.enabled,"默认镜头跟随模式被改写")
    _toggle()
    _reset()
    _check(actor.footwork.enabled,"复位丢失保持朝向设置")
    actor.position=Vector3(8.,0.,2.)
    for crouched in [false,true]:
        if crouched:
            _step(KEY_C)
            _go(.72,0)
        for dir in [Vector3.LEFT,Vector3.RIGHT,Vector3.BACK]:
            var expected: String
            if dir.z:
                expected="crouch_back" if crouched else "walk_back"
            else:
                expected=("crouch_" if crouched else "strafe_")+("left" if dir.x<0. else "right")
            var start: Vector3=actor.position
            _go(.85,int(dir.z),false,int(dir.x))
            var travel: Vector3=actor.position-start
            var speed: float=player.get_animation(expected).get_meta("speed_mps")
            if crouched:speed=.8*float(player.get_animation("walk").get_meta("speed_mps"))
            _check(player.current_animation==expected and actor._facing.z<-.99 and cos(scene.body.rotation.y)<-.98,"保持朝向选段或方向异常 "+expected)
            _check(travel.dot(dir)>.55*speed and absf(travel.cross(dir).y)<.01 and absf(actor.speed_mps-speed)<.015,"定向移动的速度或轨迹偏离 "+expected)
            _go(.4,0)
    _step(KEY_C)
    _go(.72,0)
    for direction in [Vector3.LEFT,Vector3.RIGHT,Vector3.BACK]:
        var sx:=int(direction.x)
        var sz:=int(direction.z)
        _go(.51,sz,false,sx)
        for level in [actor.DUCK,actor.HEIGHT]:
            var from: Vector3=actor.position
            var phase:=player.current_animation_position/player.current_animation_length
            _step(KEY_C,sx,sz)
            var after:=player.current_animation_position/player.current_animation_length
            var tick:=dt*player.speed_scale/player.current_animation_length
            _check(absf(wrapf(phase+tick-after,-.5,.5))<.002,"切换高度丢失支撑脚相位")
            _go(.45,sz,false,sx)
            _check(actor._pose==level and (actor.position-from).dot(direction)>.33 and actor._action==&"","切换高度时横移或倒走中断")
    _go(.64,0)
    var spot: Vector3=actor.position
    actor._yaw=PI*.5
    _go(.95,0)
    _check(history.has("pivot_left") and actor._facing.x<-.99,"保持朝向左转未接上")
    actor._yaw=0.
    _go(.95,0)
    _check(history.has("pivot_right") and actor._facing.z<-.99 and actor.position.distance_to(spot)<.001,"原地转身发生平移")
    var rig: Skeleton3D=scene.skeleton
    var head:=rig.find_bone("head")
    for z in [-1,1]:
        for x in [-1,1]:
            _go(.97,z,false,x)
            var delta:=rig.get_bone_global_pose(head).basis*rig.get_bone_global_rest(head).basis.inverse()
            var gaze: Vector3=scene.body.basis*delta*Vector3.BACK
            _check(gaze.z<-.84,"斜向移动未回看前方 "+str(gaze))
            _go(.4,0)
    actor.freeze(true)
    _toggle()
    _check(actor.footwork.enabled,"定格中误切朝向")
    actor.freeze(false)
    _toggle()
    _check(not actor.footwork.enabled,"未退出保持朝向")
    _reset()

func _jump() -> void:
    var sides := {}
    for n in [.35,.53,.81,1.1]:
        _reset()
        _go(n)
        var stem := "walk_jump_" if actor._left_leads() else "walk_jump_r_"
        sides[stem]=true
        _step(KEY_SPACE,0,-1)
        _go(1.75)
        _check(history.has(stem+"start") and history.has(stem+"air") and history.has(stem+"land") and player.current_animation=="walk","跨跳起落脚或衔接有误")
    _check(sides.size()==2,"跨跳未按支撑脚切换")
    _reset()
    _go(.52,-1,true)
    var takeoff: Vector3 = actor.position
    _step(KEY_SPACE)
    _go(1.48,0)
    _check(takeoff.z-actor.position.z>3.25,"松开方向瞬间丢失跑跳惯性")
    _reset()
    # The complete running jump + diving roll needs more room than the
    # approach to the low rail. Test its scheduling in the open side lane.
    actor.position.x = 8.0
    _go(.52,-1,true)
    _step(KEY_SPACE,0,-1,true)
    _go(.765,-1,true)
    _step(KEY_V,0,-1,true)
    _go(.31,-1,true)
    _check(history.has("run_roll"),"落地前输入翻滚没有接上")

func _roll_chain() -> void:
    for sprint in [false,true]:
        _reset()
        actor.position.x=8.
        if sprint:
            _go(.47,-1,true)
        _step(KEY_Q)
        var window: Vector2=actor.roll_link.window
        _check(window.x>.35 and window.y-window.x>.38,"没有从离地和触地标记计算衔接窗口")
        _go(window.x+.055,0)
        _step(KEY_V)
        _check(actor.roll_link.queued and actor._action.ends_with("frontflip"),"下降段没有锁存 V")
        _go(window.y-window.x+.04,0)
        _check(actor._action=="landing_roll" and actor._pose<actor.HEIGHT and actor._elapsed<.22,"未在屈膝时转入翻滚")
        _go(2.5,0)
        _rest()
    # A later V uses the ground take matching the exit pace. Letting go
    # of the movement key must still produce the shorter stationary roll.
    for moving in [true,false]:
        _reset()
        actor.position.x=8.
        _go(.45,-1,true)
        _step(KEY_Q)
        _go(actor._duration-.14,0)
        var z: int=-1 if moving else 0
        _step(KEY_V,0,z,moving)
        _go(.21,z,moving)
        _check(actor._action==("run_roll" if moving else "roll"),"落地后未按出口速度选择翻滚")
    # There is room for a single front flip here, but not the extension.
    _reset(2)
    _step(KEY_Q)
    _check(actor._action=="frontflip","障碍前无空间测试的起点错误")
    _go(actor.roll_link.window.x+.075,0)
    _step(KEY_V)
    _go(1.95,0)
    _check(not history.has("landing_roll") and not history.has("roll") and actor.position.z>-.30,"空间不足仍然向栏杆翻滚")
    _rest()

func _approach_guard() -> void:
    for lane in [1,2,3]:
        _reset(lane)
        for i in 2*hz:
            _step(0,0,-1,true)
            if actor.position.z+2.<=2.45:
                break
        _check(actor._is_running(),"没有带速接近障碍")
        _step(KEY_SPACE,0,-1,true)
        _check(actor._takeoff>0. and actor._blocked<=0.,"靠墙按空格未起跳")
        _go(.45,-1,true)
        _check(not actor.is_on_floor() and actor.position.y>.15,"起跳时被墙卡住")
        _go(1.22,-1,true)
        _check(actor.is_on_floor() and actor.position.z+2.>=actor._reach.ground-.008,"贴墙起跳后穿墙或滞空")
        _reset(lane)
        _go(2.,-1,true)
        _check((_seen("run_stop") or _seen("walk_stop")) and player.current_animation==&"idle","障碍前没有收步")
        var gap: float=actor.position.z+2.
        _check(absf(gap-float(actor._reach.ground))<.006 and actor.speed_mps<.01,"站位与蒙皮前伸量不符")
        history.clear()
        _go(.33,-1,true)
        _check(history.size()==1 and history.has("idle") and absf(gap-actor.position.z-2.)<.001,"持续按住方向反复起跑")
        _step(KEY_C,0,-1,true)
        _go(.6,-1,true)
        _check(history.has("crouch_enter") and player.current_animation==&"crouch_idle","贴近障碍物原地蹲下异常")
        _step(KEY_C,0,-1)
        _go(.6,-1)
        _step(KEY_F)
        _check(actor._action==[&"mantle",&"vault",&"wall"][lane-1],"停住后无法用 F 攀越")

func _clearance() -> void:
    for key in [KEY_Q,KEY_V]:
        _reset(3)
        actor.position.z=-.80
        _go(.12,0)
        var from: Vector3=actor.position
        _step(key)
        if key==KEY_Q:
            _check(actor._takeoff>0.,"朝高墙翻转未转为起跳")
            _go(1.65,0)
            var grasp:Vector3=actor.position
            _go(.25,0)
            _check(actor.surfaces.grip.holding and history.has(&"ref_064") and actor.position.distance_to(grasp)<.002,"高墙未可靠挂住")
            _step(KEY_F)
            _go(1.2,0)
            _check(not actor.surfaces.active and actor.is_on_floor() and absf(actor.position.y-1.85)<.02,"抓住台沿后 F 未上墙")
        else:
            _check(actor._action==&"" and actor._blocked>0.0 and actor.hint.contains("F"),"靠墙发起动作没有给出空间提示")
            _check(not actor._obstruction.is_empty() and actor.hint.contains(actor._obstruction),"墙面提示丢失实际受阻原因")
            _go(.15,0)
            _check(actor.position.distance_to(from)<.003,"被阻拦后产生了位移")
            _step(KEY_F)
            _check(actor._action==&"wall","动作空间不足后不能正常攀墙")
        _reset()
        _step(key)
        _check(actor._action!=&"" and actor._blocked==0.0,"空地误拦截")

func _sightline() -> void:
    _reset(1)
    actor.position.z=-1.00
    _step(KEY_Z)
    _go(1.7,0)
    var eye:=Vector3(-3.93,.96,-1.48)
    actor._camera.global_position=actor.position+eye
    # This side wall hides the head and arms but not the capsule centre.
    var panel: Node3D
    for body in actor._panels:
        if body.is_in_group("tunnel") and body.position.x < -5.:
            panel=body
    _check(panel!=null,"未找到绿台侧墙")
    if panel==null:
        return
    for i in 10:
        actor._fade_panels(dt)
    _check(actor._camera.fades.get(panel,0.)>.85,"侧墙挡住匍匐前臂")
    actor._camera.global_position=actor.position+Vector3(0.,.64,3.9)
    for i in roundi(.3*hz):
        actor._fade_panels(dt)
    _check(actor._camera.fades.get(panel,0.)==0.,"移开镜头时侧墙未恢复")
    _reset()

func _airborne_stance() -> void:
    for code in [KEY_Z,KEY_CTRL]:
        _reset()
        _step(KEY_SPACE)
        for i in 2*hz:
            _step()
            if actor.velocity.y < -1. and actor.position.y<.115:
                break
        _check(not actor.is_on_floor(),"匍匐预输入测试错过落地前窗口")
        _step(code)
        _go(2.,0)
        _check(history.has("crawl_enter") and actor._pose==actor.PRONE,"落地前匍匐预输入丢失")

func _platforms() -> void:
    for lane in [1,3]:
        for rear in [false,true]:
            _reset(lane)
            if rear:
                actor.position.z = -7.12 if lane==1 else -3.66
                actor._facing=Vector3.BACK
                scene.body.rotation.y=0.0
                _go(.12,0)
            else:
                _go(1.3,-1,true)
            _step(KEY_F)
            _go(2.75,0)
            var y := 1.20 if lane==1 else 1.85
            _check(absf(actor.position.y-y)<.005 and actor.is_on_floor(),"正反两侧没有攀上")
            var dir := 1 if rear else -1
            _go(1.3,dir,true)
            _check(absf(actor.position.y-y)<.005 and actor.is_on_floor(), "按住移动键冲出台面")
            _step(KEY_F)
            _go(3.5,0)
            _check(absf(actor.position.y)<.005 and actor._facing.z*dir<-.98,"缓降后没有面向障碍")
            _rest()
    # Outside the corner, F must not snap into a neighbouring lane.
    _reset(3)
    actor.position=Vector3(5.34,0.,-1.)
    _go(.1,0)
    _step(KEY_F)
    _check(actor._action==&"","边角误触发")

func _brake_on_edge(lane: int) -> void:
    _reset(lane)
    _go(1.35,-1,true)
    _step(KEY_F)
    _go(2.7,0)
    var top: float=actor.position.y
    _go(1.15,-1,true)
    _step(KEY_F,0,0,false,true)
    for i in roundi(2.55*hz):
        _step(0,0,0,false,true)
    _check(actor._braced and player.current_animation=="ledge_brace" and actor.position.y<top-.9,"按住 F 未扶边停留")
    var anchor: Vector3=actor.position
    for i in roundi(1.7*hz):
        _step(0,0,0,false,true)
    _check(anchor.distance_to(actor.position)<.0001,"停留时离开支点")
    _step(KEY_SPACE,0,0,false,true)
    _go(1.55,0)
    _check(history.has("ledge_recover") and absf(actor.position.y-top)<.004 and actor.is_on_floor() and actor._facing.z>.98,"未重新回到台上")
    _go(.32,-1)
    _step(KEY_F)
    for i in roundi(2.55*hz):
        _step(0,0,0,false,true)
    _check(actor._braced,"第二次停留未触发")
    _go(1.55,0)
    _check(not actor._braced and absf(actor.position.y)<.004,"松开 F 未安全落地")
    _rest()

func _run() -> void:
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    actor=scene.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for i in 3:
        if i and not scene.choose(i):
            quit(1)
            return
        player=actor._anim
        id=scene.body.get_meta("profile")
        _idle()
        _gaits(false)
        _gaits(true)
        _steps()
        _stance()
        _corners()
        _face_steps()
        _jump()
        _roll_chain()
        _approach_guard()
        _clearance()
        _sightline()
        _airborne_stance()
        _platforms()
        _brake_on_edge(1)
        _brake_on_edge(3)
        print("TRANSITIONS ",id," ",hz," Hz errors=",errors)
    print("TRANSITIONS_OK" if not errors else "TRANSITIONS_FAILED "+str(errors))
    quit(1 if errors else 0)
