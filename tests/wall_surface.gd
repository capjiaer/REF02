extends SceneTree
## Capture actual Godot blends and world-space skinning on every obstacle.
## Right-handed output, positive Z forward, origin on the approach face.
const HZ := 120
const DT := 1.0 / HZ
const Traversal = preload("res://traversal.gd")
var scene
var actor
var player: AnimationPlayer
var sk: Skeleton3D
var id: String
var joints := []
var bind: Array[Transform3D] = []
var local: Transform3D
var output: FileAccess
var folder: String
var failures := 0
var record: Dictionary
var sample := 0
var _last_clip: StringName

func _initialize() -> void:
    Engine.physics_ticks_per_second = HZ
    create_timer(30.0).timeout.connect(func():
        printerr("COURSE_FAILED timeout")
        quit(1))
    _run.call_deferred()

func _check(ok: bool, message: String) -> void:
    if not ok:
        if failures < 10:
            push_error(id + " " + message + " pos=" + str(actor.position) + " sample=" + str(sample))
        failures += 1

func _step(dir := 0, key := 0, sprint := false, save := true, x := 0, grip := false) -> void:
    actor._key = key
    actor._drive(DT,x,dir,sprint,grip)
    if not save:
        return
    _check(actor.get_collision_exceptions().is_empty(), "检测到关闭碰撞")
    var clip := player.current_animation
    if not record.clips.has(clip):
        record.clips[clip] = sample
    if clip!=_last_clip or sample==0:
        record.events.append([sample,clip])
        _last_clip=clip
    var frame := PackedFloat32Array()
    var space := local * sk.global_transform
    for b in joints.size():
        var tr: Transform3D = space * sk.get_bone_global_pose(b) * bind[b]
        for vec in [tr.basis.x,tr.basis.y,tr.basis.z,tr.origin]:
            frame.append(vec.x)
            frame.append(vec.y)
            frame.append(vec.z)
    output.store_buffer(frame.to_byte_array())
    sample += 1

func _start(lane: int, name: String) -> void:
    actor.reset_player(lane)
    for i in 4:
        _step(0,0,false,false)
    var plane := Vector3(actor.global_position.x,0.0,-2.0)
    local = Transform3D(Basis(Vector3.UP,PI),plane).affine_inverse()
    record = {"name":name,"clips":{},"hz":HZ,"events":[]}
    sample = 0
    output = FileAccess.open(folder+"/"+id+"."+name+".bin", FileAccess.WRITE)

func _stop() -> void:
    output.close()
    record.frames = sample
    var file := FileAccess.open(folder+"/"+id+"."+record.name+".json", FileAccess.WRITE)
    file.store_string(JSON.stringify(record))
    file.close()
    var height:=.5 if record.name=="ref_step" else 0.
    _check(actor.is_on_floor() and absf(actor.position.y-height)<.004 and actor._action==&"",record.name+" 未落地")
    print("COURSE_CAPTURE ",id," ",record.name," ",sample," samples ",actor.position)

func _approach(sprint: bool) -> void:
    var distance := 1.60 if sprint else 1.0
    for i in 480:
        var remaining: float = actor.position.z+2.0
        if remaining<=distance:
            break
        _step(-1,0,sprint,remaining<distance+.24)
    _check(actor.is_on_floor() and actor._is_running()==sprint,"接近速度不符")

func _complete(key: int, move: StringName, dir := 0, sprint := false) -> void:
    _step(dir,key,sprint)
    _check(actor._action==move, "未触发 "+move+" got="+actor._action)
    for j in 490:
        if actor._action==&"":
            break
        _step()
    _check(record.clips.has(move) and actor._action==&"",move+" 未结束")

func _brace(recover: bool) -> void:
    _step(0,KEY_F)
    for i in 320:
        _step(0,0,false,true,0,true)
        if actor._braced:
            break
    _check(actor._braced,"未进入扶边停留")
    for i in (183 if recover else 37):
        _step(0,0,false,true,0,true)
    if recover:
        _complete(KEY_SPACE,"ledge_recover")
        _check(actor.is_on_floor() and actor.position.y>1.19,"未撑回台面")
        for i in 61:
            _step(-1)
    else:
        for i in 160:
            _step()

func _cross(lane: int, leap: bool, brace := false) -> void:
    var spec: Dictionary = Traversal.course.roof if lane==1 else Traversal.course.high
    var exit: String = spec.jump if leap else spec.lower
    _start(lane,spec.clip+"_brace" if brace else exit)
    _approach(false)
    _complete(KEY_F,spec.clip)
    _check(absf(actor.position.y-spec.height)<.003 and absf(actor.position.z+2.0+spec.exit)<.003,
        "未到台面 "+spec.clip)
    for i in 28:
        _step()
    _check(player.current_animation=="idle" and actor.is_on_floor(), "台面未站稳")
    for i in 270:
        _step(-1)
        if i>12 and actor.speed_mps<0.01:
            break
    _check(actor.position.z < -2.0-spec.depth+.25 and absf(actor.position.y-spec.height)<.004,"未在远端站稳")
    if brace:
        _brace(true)
        _brace(false)
        _check(record.clips.has(&"ledge_brace") and record.clips.has(&"ledge_recover"),"缺少停留或撑回动作")
    else:
        _complete(KEY_SPACE if leap else KEY_F,exit)
    for j in 84:
        _step()
    if leap:
        _check(actor.position.z < -2.0-spec.depth-1.5 and record.clips.has(&"jump_land"),"跃下缺少腾空距离或落地段")
    else:
        _check(absf(actor.position.z+2.0+spec.depth+Traversal.course.edge.stand_off)<.004
            and actor._facing.z>.99,"扶边下墙方向或落点有误")
    _stop()

func _vault(sprint: bool) -> void:
    var move := "run_vault" if sprint else "vault"
    _start(2,move)
    _approach(sprint)
    _complete(KEY_F,move)
    for i in 36:
        _step()
    _check(actor.position.z < -3.50,"未越过低栏")
    _stop()

func _crawl() -> void:
    _start(1,"crawl")
    _approach(false)
    # Walk right up to the lintel before asking for the low route.
    for j in 55:
        _step(-1)
    _complete(KEY_Z,"crawl_enter")
    var denied := false
    for j in 2220:
        var request: bool = not denied and actor.position.z < -3.0
        _step(-1,KEY_Z if request else 0)
        if request:
            _check(actor._pose==actor.PRONE and actor._action==&"","顶板下错误起身")
            denied=true
            # Reverse under a solid roof without spinning or raising the head.
            var before: float=actor.position.z
            for tick in 100:
                _step(1)
            _check(player.current_animation=="crawl_back" and actor._facing.z<-.99 and actor.position.z>before+.16,
                "低顶下匍匐退回时方向或距离异常")
            _step(1,KEY_C)
            _check(actor._pose==actor.PRONE and actor._action==&"", "顶板下错误转半蹲")
        if actor.position.z < -6.88:
            break
    _check(denied and actor.position.z < -6.87,"未从绿台下穿过")
    _complete(KEY_Z,"crawl_exit")
    for i in 24:
        _step()
    _stop()

func _brake(lane: int) -> void:
    # Exercise the accidental inputs too. A capsule may stop while a
    # leading foot or finger still passes through a wall or lintel.
    _start(lane,["brake_roof","brake_bar","brake_wall"][lane-1])
    for i in 240:
        if actor.position.z+2.<=2.44:
            break
        _step(-1,0,true,false)
    # Keep the uninterrupted sprint-stop contact check. Approach jumps
    # are separately captured at multiple distances in office.gd.
    for i in 117:
        _step(-1,0,true)
    _check(player.current_animation==&"idle","冲向障碍后仍在起步")
    for i in 2:
        _step(-1,KEY_C,true)
        for j in 65:
            _step(-1,0,true)
    _check(actor._pose==actor.HEIGHT and actor._action==&"","靠墙蹲起失败")
    _step(0,KEY_SPACE)
    var checked_landing:=false
    for i in 217:
        _step()
        if not checked_landing and player.current_animation==&"jump_land":
            # The court here is level at y=0. The physics body's origin can
            # still be below ground on its first grounded tick at 120 Hz.
            var gap: float=sk.global_position.y+actor._sole.lowest(false)
            _check(gap>=-.0001,"急停后跳跃的落地首帧脚底穿地 "+str(gap))
            checked_landing=true
    _check(checked_landing and not record.clips.has("run_start"),"原地跳被误拦或反复起跑")
    _stop()

func _spin() -> void:
    # The release from a wall leaves less space than running up to it.
    # Test both directions through full rotations at that distance.
    _start(3,"wall_spin")
    actor.position.z=-2.+float(Traversal.course.edge.stand_off)
    actor._toggle_facing()
    var first: Vector3=actor.position
    for sign_dir in [1.,-1.]:
        for goal in [PI-.01,TAU-.02]:
            actor._yaw=wrapf(float(sign_dir)*float(goal),-PI,PI)
            for tick in 186:
                _step()
    _check(record.clips.has("pivot_left") and record.clips.has("pivot_right"),"缺少靠墙左右转身")
    _check(first.distance_to(actor.position)<.002,"靠墙转身时位置变化")
    actor._toggle_facing()
    _stop()

func _footwork() -> void:
    _start(0,"footwork")
    actor._toggle_facing()
    for low in [false,true]:
        if low:
            _step(0,KEY_C)
            for i in 82:
                _step()
        for d in [Vector2.LEFT,Vector2.RIGHT,Vector2.DOWN,Vector2(1.,-1.),Vector2(-1.,1.),Vector2.UP]:
            for i in 127:
                var toggle: bool=d in [Vector2.LEFT,Vector2.RIGHT,Vector2.DOWN] and i in [21,78]
                _step(int(d.y),KEY_C if toggle else 0,false,true,int(d.x))
        for i in 46:
            _step()
        if not low:
            for yaw in [PI*.5,0.]:
                actor._yaw=yaw
                for i in 109:
                    _step()
    _step(0,KEY_C)
    for i in 90:
        _step()
    actor._toggle_facing()
    _stop()

func _chain() -> void:
    _start(0,"chain")
    record.resets=[]
    for sprint in [false,true]:
        actor.reset_player()
        actor.position.x=8.
        record.resets.append(sample)
        for i in 5:
            _step()
        if sprint:
            for i in 66:
                _step(-1,0,true)
        _step(0,KEY_Q)
        var window: Vector2=actor.roll_link.window
        for j in roundi((window.x+.12)*HZ):
            _step()
        _step(0,KEY_V)
        var received:=false
        for j in 440:
            _step()
            if actor._action==&"landing_roll":
                received=true
            if actor._action.is_empty():
                break
        _check(received and actor._action.is_empty(),"前翻接肩背滚翻未完整播放")
        for i in 26:
            _step()
    _stop()

func _edge_flip(lane: int,key: int,episode: String) -> void:
    _start(lane,episode)
    _approach(false)
    _complete(KEY_F,&"mantle" if lane==1 else &"wall")
    for n in 22:
        _step()
    if lane==1:
        for n in 330:
            _step(-1)
            if n>40 and actor.speed_mps<.01:
                break
    _step(0,key)
    _check(actor._flight!=null,episode+" 没有接到落差轨迹")
    var sent:=false
    for n in 620:
        var queue: bool=lane==1 and not sent and actor._flight and actor._flight.phase(actor._elapsed)>.67
        _step(0,KEY_V if queue else 0)
        sent=sent or queue
        if actor._action==&"":
            break
    _check(lane!=1 or record.clips.has("landing_roll"),"前翻下台没有接滚翻")
    for n in 18:
        _step()
    _stop()

func _stunts() -> void:
    _start(3,"wall_rebound")
    _approach(true)
    _complete(KEY_I,&"wall_rebound")
    for n in 27:
        _step()
    _stop()
    _edge_flip(3,KEY_Q,"wall_front")
    _edge_flip(3,KEY_E,"wall_back")
    _edge_flip(1,KEY_Q,"roof_chain")

func _free() -> void:
    _start(0,"free")
    record.resets=[]
    for sprint in [false,true]:
        for key in [KEY_Q,KEY_E,KEY_X,-KEY_X,KEY_U,KEY_V,KEY_J,-KEY_J,KEY_SPACE,KEY_I]:
            record.resets.append(sample)
            actor.reset_player()
            for i in 5:
                _step()
            if sprint:
                for i in 63:
                    _step(-1,0,true)
            _step(-1 if sprint else 0,absi(key),sprint,true,1 if key==KEY_X else -int(key<0))
            _check(actor._action!=&"" or actor._takeoff>0.,"空地未起动 "+str(key))
            for j in 595:
                _step()
                if actor._action==&"" and actor._takeoff<=0. and actor.is_on_floor() and actor._landing<=0.:
                    break
            if key==KEY_U:
                _check(actor._action==&"" and actor._facing.z>.99 and actor.is_on_floor(),"踺子后方向或落点错误")
                _check(record.clips.has("run_roundoff_backflip" if sprint else "roundoff_backflip"),"连翻未按速度选段")
            if key==KEY_I:
                _check(actor._facing.z>.99 and actor.is_on_floor(),"踢月转体收势朝向错误")
                _check(record.clips.has("run_moon_twist" if sprint else "moon_twist"),"踢月没有按速度选段")
            for i in 25:
                _step()
    _check(record.clips.has(&"run_backflip") and record.clips.has(&"roll"),"未覆盖翻滚")
    _stop()

func _practice() -> void:
    # Capture world transforms after physics, pose blending, toe, wing and
    # tail solvers. This includes actual contact and release frames.
    _start(6,"ref_wall")
    local=Transform3D.IDENTITY
    _step(0,KEY_F)
    for i in 110:
        _step()
    for direction in [[0,-1,118],[-1,0,84],[1,0,84],[0,1,64]]:
        for i in direction[2]:
            _step(direction[1],0,false,true,direction[0])
    for i in 21:
        _step()
    _step(0,KEY_F)
    for i in 156:
        _step()
    for i in range(35,42):
        _check(record.clips.has("ref_%03d"%i),"缺少攀墙阶段 "+str(i))
    _stop()
    for lane in [7,8]:
        _start(lane,"ref_left" if lane==7 else "ref_right")
        local=Transform3D.IDENTITY
        for i in 45:
            _step(-1,0,true)
        _step(-1,KEY_F,true)
        for i in 100:
            _step(-1,0,true)
        _step(-1,KEY_SPACE,true)
        for i in 216:
            _step()
        _check(record.clips.has("ref_051" if lane==7 else "ref_052"),"未蹬离")
        _stop()
    _start(9,"ref_step")
    local=Transform3D.IDENTITY
    _step(0,KEY_F)
    for i in 147:
        _step()
    _check(record.clips.has("ref_062"),"未踏上低台")
    _stop()
    _start(0,"ref_free")
    local=Transform3D.IDENTITY
    record.resets=[]
    for key in [-KEY_Y,KEY_Y,-KEY_X,KEY_X,KEY_N,KEY_V,KEY_Q,KEY_E,KEY_G]:
        actor.reset_player()
        actor.footwork.enabled=absi(key)==KEY_X
        record.resets.append(sample)
        for i in 7:
            _step()
        if key==KEY_V:
            _step(0,KEY_C)
            for i in 76:
                _step()
        if key in [KEY_Q,KEY_E]:
            _step(0,KEY_SPACE)
            for i in HZ:
                _step()
                if actor._air_time>=.13:
                    break
        _step(0,absi(key),key==KEY_G,true,1 if key==KEY_X else -int(key<0))
        for i in 480:
            _step()
            if actor._action==&"" and actor._takeoff<=0. and actor.is_on_floor() and actor._landing<=0.:
                break
        for i in 26:
            _step()
    for clip in ["ref_056","ref_057","ref_058","ref_059","ref_slide","ref_065","backflip","ref_055"]:
        _check(record.clips.has(clip),"缺少动作 "+clip)
    _check(record.clips.has("ref_061") or record.clips.has("ref_061_r"),"缺少剪式前翻")
    _stop()

func _selections() -> void:
    var all_company:Dictionary=actor.Choices.COMPANY.duplicate()
    for group in ["pick_flips","pick_moves","pick_jump"]:
        actor.choices.apply(all_company)
        actor.footwork.enabled=false
        _start(0,group)
        local=Transform3D.IDENTITY
        record.resets=[]
        if group=="pick_flips":
            for move in ["tuck","scissor","back","roll","left","right"]:
                for running in ([false,true] if move not in ["left","right"] else [false]):
                    record.resets.append(sample)
                    actor.reset_player()
                    var code:=KEY_Q
                    if move=="back":code=KEY_E
                    elif move=="roll":code=KEY_V
                    elif move in ["left","right"]:code=KEY_J
                    else:actor.choices.set_one("front",move)
                    for i in 6:_step()
                    if running:
                        for i in 55:_step(-1,0,true)
                    _step(-1 if running else 0,code,running,true,-1 if move=="left" else 0)
                    for i in 24:
                        if not actor.ref_links.waiting:break
                        _step(-1 if running else 0,0,running)
                    _check(actor._action.begins_with("ref_"),"未使用公司动作 "+move)
                    for i in 190:
                        if actor._action=="":break
                        _step(-1 if running else 0,0,running)
                    for i in 36:_step(-1 if running else 0,0,running)
        elif group=="pick_jump":
            for move in [0,KEY_Q,KEY_E]:
                record.resets.append(sample)
                actor.reset_player()
                for i in 6:_step()
                _step(0,KEY_SPACE)
                var waiting:=true
                for i in 194:
                    if waiting and not actor.is_on_floor():
                        _step(0,move)
                        waiting=false
                    else:_step()
                if move:
                    _check(record.events.any(func(e):return e[0]>=record.resets[-1] and String(e[1]).begins_with("ref_04")),"空中未衔接")
        else:
            for lower in [0,KEY_C,KEY_Z]:
                record.resets.append(sample)
                actor.reset_player()
                for i in 6:_step()
                if lower:
                    _step(0,lower)
                    for i in 136:_step()
                for v in [Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT,Vector2i.LEFT,Vector2i(1,-1),Vector2i(-1,1)]:
                    for i in 92:_step(v.y,0,false,true,v.x)
                for i in 42:_step()
                if lower:
                    _step(0,lower)
                    for i in 125:_step()
                else:
                    for i in 90:_step(-1,0,true)
                    for i in 80:_step(1,0,true)
                    for i in 73:_step()
        _stop()
    actor.choices.apply({})
    actor.footwork.enabled=false

func _run() -> void:
    scene = load("res://main.tscn").instantiate()
    root.add_child(scene)
    actor = scene.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    folder = ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    DirAccess.make_dir_recursive_absolute(folder)
    for index in 3:
        if index>0 and not scene.choose(index):
            quit(1)
            return
        player = actor._anim
        player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
        sk = scene.skeleton
        id = scene.body.get_meta("profile")
        joints.clear()
        bind.clear()
        for b in sk.get_bone_count():
            joints.append(sk.get_bone_name(b))
            bind.append(sk.get_bone_global_rest(b).affine_inverse())
        var meta := FileAccess.open(folder+"/"+id+".json",FileAccess.WRITE)
        meta.store_string(JSON.stringify(joints))
        meta.close()
        if OS.get_cmdline_user_args().is_empty() or "choices" in OS.get_cmdline_user_args():
            _selections()
        if "choices" in OS.get_cmdline_user_args():
            continue
        if "feet_only" in OS.get_cmdline_user_args():
            _footwork()
            continue
        if "free" in OS.get_cmdline_user_args():
            _free()
            continue
        _practice()
        if "practice" in OS.get_cmdline_user_args():
            continue
        _stunts()
        if "stunts" in OS.get_cmdline_user_args():
            continue
        _chain()
        if "chain" in OS.get_cmdline_user_args():
            continue
        _spin()
        if "spin" in OS.get_cmdline_user_args():
            continue
        _footwork()
        if "footwork" in OS.get_cmdline_user_args():
            continue
        _crawl()
        for lane in [1,2,3]:
            _brake(lane)
        _cross(1,false,true)
        _cross(3,false,true)
        for leap in [false,true]:
            _cross(1,leap)
            _cross(3,leap)
            _vault(leap)
        _free()
    print("COURSE_OK" if not failures else "COURSE_FAILED errors="+str(failures))
    quit(1 if failures else 0)
