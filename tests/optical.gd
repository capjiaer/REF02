extends SceneTree
## Exercise the shipped animation resources and the same fixed-step input path as the game.
const DT := 1.0 / 60.0
var scene
var actor
var player: AnimationPlayer
var errors := 0

func _initialize() -> void:
    Engine.physics_ticks_per_second = 60
    create_timer(12.0).timeout.connect(func():
        printerr("OPTICAL_FAILED timeout")
        quit(1))
    _run.call_deferred()

func _check(ok: bool, reason: String) -> void:
    if not ok:
        if errors < 10:
            push_error(reason)
        errors += 1

func _select(index: int) -> void:
    if scene.profile != index:
        _check(scene.choose(index), "无法切换体型")
    player = actor._anim
    player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

func _frame(key := 0, x := 0, z := 0, sprint := false) -> void:
    actor._key = key
    actor._drive(DT, x, z, sprint)

func _reset() -> void:
    actor.reset_player(2)
    for i in 3:
        _frame()

func _test_run(id: String) -> void:
    _reset()
    # A full stride after the walk-to-run link ends within braking range
    # of the centre rail. Measure unimpeded stride length on the open lane.
    actor.position.x=8.0
    for i in 24:
        _frame(0,0,-1)
    var start := player.current_animation_position / player.current_animation_length
    var rig:=player.get_parent() as Skeleton3D
    var feet: Array[Vector3]=[]
    for foot in ["foot_l","foot_r"]:
        feet.append(rig.to_global(rig.get_bone_global_pose(rig.find_bone(foot)).origin))
    _frame(0,0,-1,true)
    # There is now a dedicated recorded transition between the cycles.
    # Its playback clock starts at 0. Compare the entry phase and both feet.
    var active:=player.current_animation
    _check(active.begins_with("walk_to_run"),id+" 走转跑没有接上实录")
    var entry:=float(player.get_animation(active).get_meta("entry_phase",-1.))
    _check(entry>=0. and absf(wrapf(start-entry,-.5,.5))<=.25,id+" 走转跑没有选最近的支撑脚")
    for i in 2:
        var b:=rig.find_bone(["foot_l","foot_r"][i])
        var change:=feet[i].distance_to(rig.to_global(rig.get_bone_global_pose(b).origin))
        _check(change<.11,id+" 开始加速时脚部跳变 "+str(change))
    for i in 15:
        _frame(0,0,-1,true)
    var at: Vector3 = actor.position
    var clip := player.get_animation(actor.sprint_clip())
    var count := roundi(clip.length/DT)
    var step := clip.length * float(clip.get_meta("speed_mps"))
    var expected:=40 if actor.parkour_sprint else 42
    _check(count==expected and absf(step-expected*DT*4.90)<0.001,id+" 跑步周期或步幅异常")
    for i in count:
        _frame(0,0,-1,true)
    _check(absf(at.distance_to(actor.position)-step)<0.005, id+" 实际跑动距离与动作不符")
    _check(player.current_animation==actor.sprint_clip() and absf(player.speed_scale-1.0)<0.01, id+" 冲刺卡在减速阶段")
    for i in 20:
        _frame()
    _check(player.current_animation=="idle" and actor.speed_mps<0.01, id+" 未回到站立")

func _swap_sprint(id: String) -> void:
    _reset()
    actor.position.x=8.
    for i in 34:
        _frame(0,0,-1,true)
    for expected in [&"run",&"ref_010",&"parkour_run"]:
        var previous:=player.current_animation_position/player.current_animation_length
        var event:=InputEventKey.new()
        event.pressed=true
        event.physical_keycode=KEY_F2
        actor._unhandled_input(event)
        _frame(0,0,-1,true)
        var phase:=player.current_animation_position/player.current_animation_length
        _check(player.current_animation==expected,id+" 跑姿切换没有生效")
        _check(absf(wrapf(phase-previous-DT/player.current_animation_length,-.5,.5))<.002,id+" 跑姿切换丢失步相")
        _check(absf(actor.speed_mps-4.9)<.01,id+" 切换跑姿时速度突变")
        for i in 12:
            _frame(0,0,-1,true)

func _test_flip(id: String, clip: String, key: int, x: int, yaw: float) -> void:
    _reset()
    actor._yaw = yaw
    actor._facing = Vector3.FORWARD.rotated(Vector3.UP,yaw)
    actor._model.rotation.y = PI+yaw
    var origin: Vector3 = actor.position
    var animation := player.get_animation(clip)
    var path: PackedVector3Array = animation.get_meta("trajectory")
    _check(path.size()==roundi(animation.length/DT)+1, id+" 缺少轨迹帧 "+clip)
    var worst := 0.0
    var lowest := INF
    var airborne := false
    var sk: Skeleton3D = scene.skeleton
    for i in range(1,path.size()):
        _frame(key if i==1 else 0, x if i==1 else 0)
        var raw := path[i]
        var expected := origin+Vector3(-raw.x,raw.y,-raw.z).rotated(Vector3.UP,yaw)
        worst = maxf(worst,expected.distance_to(actor.position))
        if i==2:
            _check(player.current_animation==clip, id+" 按键对应错误 "+clip)
        if raw.y>.18:
            airborne = true
            for joint in ["hand_l","hand_r"]:
                var local := sk.get_bone_global_pose(sk.find_bone(joint)).origin
                lowest = minf(lowest,sk.to_global(local).y)
    _check(airborne and lowest>.25, id+" 腾空阶段手部过低 "+clip)
    _check(worst<.006, id+" 实机轨迹偏离实录 "+clip+" "+str(worst))
    for i in 24:
        _frame()
    _check(actor.is_on_floor() and actor._action==&"" and absf(actor.position.y)<.004,id+" 未落地 "+clip)

func _charge(ticks: int) -> void:
    _reset()
    # A long flat run-up in front of all three lanes.
    actor.global_position = Vector3(0,0,8.0)
    for i in ticks:
        _frame(0,0,-1,true)
    _check(actor._is_running() and player.current_animation==actor.sprint_clip(), "助跑未建立")


func _test_combos(id: String) -> void:
    var jumps := {}
    for ticks in [16,26,37,49]:
        _charge(ticks)
        var seen := {}
        var peak := 0.0
        var foot := &"run_jump_start" if actor._left_leads() else &"run_jump_r_start"
        for j in 96:
            _frame(KEY_SPACE if j==0 else 0,0,-1,true)
            seen[player.current_animation]=true
            peak=maxf(peak,actor.position.y)
        jumps[foot]=true
        var prefix:=String(foot).trim_suffix("start")
        _check(seen.has(foot) and seen.has(prefix+"air") and seen.has(prefix+"land"),id+" 跑跳缺段或起跳脚错误 "+str(seen))
        _check(peak>.51 and peak<.57 and actor.is_on_floor(),id+" 跑跳腾空时长异常")
        _check(seen.has(actor.sprint_clip()),id+" 落地未接跑步")
    _check(jumps.size()==2,id+" 左右脚没有交替起跳")
    for args in [[KEY_Q,"run_frontflip",0],[KEY_E,"run_backflip",0],[KEY_X,"run_sideflip_left",-1],[KEY_X,"run_sideflip",1]]:
        _charge(27)
        var action: String=args[1]
        var p0: Vector3=actor.position
        var path: PackedVector3Array=player.get_animation(action).get_meta("trajectory")
        var largest := 0.0
        var ahead := 0.0
        for i in range(1,path.size()):
            _frame(args[0] if i==1 else 0,args[2] if i==1 else 0,-1 if i==1 and not args[2] else 0,true)
            if i==2:
                _check(player.current_animation==action,id+" 错误的冲刺动作 "+action)
            var raw:=path[i]
            var relative: Vector3=actor.position-p0
            largest=maxf(largest, relative.distance_to(Vector3(-raw.x,raw.y,-raw.z)))
            ahead=maxf(ahead,-relative.z)
        var displ: Vector3=actor.position-p0
        _check(largest<.007,id+" 冲刺动作偏离烘焙轨迹 "+action+" "+str(largest))
        if args[0]==KEY_E:
            _check(ahead>.18 and ahead<.95 and displ.z>2.5,id+" 未先急停再后撤")
        else:
            _check(displ.length()>4.9,id+" 冲刺空翻距离太短")
        _frame()
        _check(actor.is_on_floor() and actor._action==&"",id+" 未结束冲刺翻转")
        if id=="dragonkin":
            print("COMBO ",action," displacement=",displ," brake=%.3f"%ahead)


func _test_buffer() -> void:
    var frames:=roundi(player.get_animation("backflip").length/DT)
    for side in [-1,1]:
        _reset()
        for i in frames+4:
            var key:=KEY_E if i==0 else (KEY_X if i==frames-6 else 0)
            # Release before buffering X, then reverse before touchdown.
            var x:=int(side) if i==frames-9 else (-int(side) if i==frames-4 else 0)
            _frame(key,x)
        var target:="sideflip_left" if side<0 else "sideflip"
        _check(player.current_animation==target,"落地前的按键没有接上 "+target)
    _reset()
    for j in frames+4:
        _frame(KEY_E if j==0 else (KEY_Q if j==12 else 0))
    _check(player.current_animation=="idle","错误重放过早输入")


func _test_switch() -> void:
    _select(0)
    _reset()
    for i in 54:
        _frame(KEY_Q if i==0 else 0)
    var time := player.current_animation_position
    var origin: Vector3 = actor.position
    for index in [1,2,0]:
        _select(index)
        _check(player.current_animation=="frontflip" and absf(player.current_animation_position-time)<.001,
            "体型切换改变动作时间")
        _check(actor.position.distance_to(origin)<.001,"换体型导致瞬移")
        var ev := InputEventKey.new()
        ev.pressed = true
        ev.physical_keycode = KEY_B
        for j in 2:
            scene._unhandled_input(ev)
            for mesh in scene.body.find_children("*","MeshInstance3D",true,false):
                var trimmed: bool=mesh.name in [&"Hair",&"Brows",&"Lashes"]
                var shown:bool=not trimmed or "--detailed" in OS.get_cmdline_user_args()
                if mesh.name==&"Tail":shown=scene.Avatar.with_tail
                _check(mesh.visible==shown,
                    "切换骨架时部件显隐错误 "+mesh.name)
    for i in 70:
        _frame()
    _check(absf(actor.position.z-.425)<.01 and actor.is_on_floor(),"空中换体型改变落点")

func _test_collision() -> void:
    _reset()
    actor.position.z = -1.1
    var minimum:=INF
    var took:=false
    for i in 150:
        _frame(KEY_Q if i==0 else 0)
        if actor._action==&"frontflip":took=true
        if actor.position.z< -2. and actor.position.z> -2.45:minimum=minf(minimum,actor.position.y)
    _check(took and is_finite(minimum) and minimum>.90 and actor.position.z< -2.45-actor._capsule.radius and actor.is_on_floor() and actor.position.y<.005,"前空翻未清过低栏或落地异常")
    _reset()
    for i in 28:
        _frame(KEY_X if i==0 else 0,-1)
    actor.reset_player()
    _frame()
    _check(actor.position.distance_to(Vector3(0,0,8)) < .003 and actor._path.is_empty(), "复位后仍然执行前一条轨迹")

func _run() -> void:
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    actor=scene.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for index in 3:
        _select(index)
        var id: String=scene.body.get_meta("profile")
        var sk: Skeleton3D=scene.skeleton
        _check(sk.get_bone_count()==(101 if index==0 else 66),id+" 骨骼数量错误")
        _check(player.get_animation_list().size()==preload("smoke.gd").expected_clips().size(),id+" 动作库片段数量错误")
        _check(actor.parkour_sprint and actor.sprint_clip()==&"parkour_run",id+" 默认冲刺错误")
        actor.parkour_sprint=false
        _test_run(id)
        actor.parkour_sprint=true
        _test_run(id)
        _swap_sprint(id)
        _test_combos(id)
        for args in [["frontflip",KEY_Q,0],["backflip",KEY_E,0],["sideflip",KEY_X,1],["sideflip_left",KEY_X,-1]]:
            _test_flip(id,args[0],args[1],args[2],0.0)
            _test_flip(id,args[0],args[1],args[2],PI*.5)
        var left: PackedVector3Array = player.get_animation("sideflip_left").get_meta("trajectory")
        var right: PackedVector3Array = player.get_animation("sideflip").get_meta("trajectory")
        for i in left.size():
            _check((left[i]*Vector3(-1,1,1)).is_equal_approx(right[i]), id+" 左右轨迹不对称")
        print("OPTICAL ",id," 3 sprints + 8 flips, errors=",errors)
    _test_buffer()
    _test_switch()
    _test_collision()
    print("OPTICAL_OK" if not errors else "OPTICAL_FAILED failures="+str(errors))
    quit(1 if errors else 0)
