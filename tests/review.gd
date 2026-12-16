extends SceneTree
## Rewind is a presentation-only view. Assert every bone and the capsule,
## including a blended transition, then drive the actual live player again.
const DT := 1./60.
var world
var actor
var errors:=0

func _initialize() -> void:
    _run.call_deferred()

func check(ok: bool,reason: String) -> void:
    if not ok:
        if errors<8:
            push_error(reason)
        errors+=1

func key(code: int) -> void:
    var event:=InputEventKey.new()
    event.pressed=true
    event.physical_keycode=code
    actor._unhandled_input(event)
    world._unhandled_input(event)

func joints() -> Array[Transform3D]:
    var sk: Skeleton3D=world.skeleton
    var pose: Array[Transform3D]=[]
    for i in sk.get_bone_count():
        pose.append(sk.global_transform*sk.get_bone_global_pose(i))
    return pose

func verify(target: Array[Transform3D],when: String) -> void:
    var current:=joints()
    for i in current.size():
        var a:=current[i]
        var b:=target[i]
        if a.origin.distance_to(b.origin)>.00002 or not a.basis.is_equal_approx(b.basis):
            check(false,when+" 骨骼位置有变化 "+str(i))
            break

func _run() -> void:
    world=load("res://main.tscn").instantiate()
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for id in 3:
        actor.reset_player()
        for tick in 126:
            actor._physics_process(DT)
        key(KEY_P)
        key(KEY_LEFT)
        var blink: float=world.feedback.describe(world).expression.blink
        if "--detailed" in OS.get_cmdline_user_args():
            check(actor.expression.values.x>.98 and blink>.98,"回看未恢复闭眼帧")
        else:
            check(actor.expression.values==Vector3.ZERO and is_zero_approx(blink),"实机回看时纯灰模出现了表情")
        key(KEY_P)
        check(actor.expression.values.x<.02,"回看后表情未回到定格帧")
        actor.reset_player()
        for j in 450:
            actor._physics_process(DT)
        check(actor.recent.frames.size() in [360,361],"未限制内存记录时长")
        for i in 32:
            actor._drive(DT,0,-1,true)
            actor.recent.record(actor,DT)
        key(KEY_E)
        for i in 4:
            actor._drive(DT,0,-1,true)
            actor.recent.record(actor,DT)
        var early:=joints()
        var early_motion:Dictionary=actor.recent.movement().duplicate()
        var early_entry:Dictionary=actor.ref_links.last_entry.duplicate()
        var early_exit:Dictionary=actor.ref_links.last_exit.duplicate()
        var early_height:float=actor._capsule.height
        check(early_motion.has("vertical_mps") and early_motion.has("surface"),"未记录运动观察数据")
        var position: Vector3=actor.position
        var sample_at: float=actor._anim.current_animation_position
        for i in 30:
            actor._physics_process(DT)
        var live:=joints()
        var live_pos: Vector3=actor.position
        var elapsed: float=actor._elapsed
        var anim_time: float=actor._anim.current_animation_position
        key(KEY_P)
        key(KEY_LEFT)
        key(KEY_LEFT)
        check(actor.frozen and actor.recent.offset==30 and actor.position==live_pos,"回看时挪动了胶囊")
        verify(early,"回看片段开头的混合帧")
        var saved:Dictionary=actor.ref_links.last_exit
        actor.ref_links.last_exit={"to":"future"}
        var note: Dictionary=world.feedback.describe(world)
        actor.ref_links.last_exit=saved
        var attempt:Dictionary=note.get("last_flip",{})
        check(not attempt.is_empty() and not attempt.air and attempt.clip=="run_backflip" and attempt.result=="已接入" and attempt.seconds_ago<.10,"回放丢失了起翻信息 "+str(attempt))
        check(note.entry==early_entry and note.exit==early_exit and note.collision_height_m==early_height,
            "回看时混入了后续动作的衔接或碰撞高度")
        key(KEY_F1)
        check(world.get_node("HUD").show_motion and note.movement==early_motion,"运动观察或反馈未读取回看帧")
        key(KEY_F1)
        check(not world.get_node("HUD").show_motion,"F1 未关闭运动观察")
        check(note.view=="实机回看" and note.clip=="run_backflip" and absf(note.clip_seconds-sample_at)<.0001,
            "反馈时间没有读取回看帧")
        check(absf(note.seconds_before_pause-.5)<.00001 and absf(note.controller_xyz_m[2]-position.z)<.0001,
            "记录的回看时刻或位置错误")
        key(KEY_M)
        var studio=world.get_node("Studio")
        check(studio.active and studio.current=="run_backflip" and absf(studio.at-sample_at)<.0001,
            "检视没有转至历史片段")
        check(world.feedback.describe(world).view=="动作检视","反馈视图错误")
        key(KEY_Y)
        check(world.feedback.describe(world).clip.is_empty(),"量体记录混入了动作时间")
        key(KEY_M)
        verify(early,"退出检视")
        key(KEY_COMMA)
        key(KEY_N)
        check(actor.recent.offset==30 and actor._elapsed==elapsed,"逐帧操作未保留定格时间")
        key(KEY_HOME)
        verify(live,"回到定格帧")
        key(KEY_COMMA)
        key(KEY_P)
        verify(live,"定格恢复")
        check(actor.recent.offset==0 and actor.position==live_pos and actor._anim.current_animation_position==anim_time,
            "回看改写了实时物理位置或动画时钟")
        for j in 132:
            actor._physics_process(DT)
        check(actor._action.is_empty() and actor.is_on_floor(),"回看后未正常落地")
        key(KEY_COMMA)
        key(KEY_T)
        check(actor.recent.frames.is_empty() and actor.recent.offset==0,"切换骨架后残留旧数据")
        key(KEY_R)
        check(not actor.frozen and actor.recent.frames.is_empty() and actor.recent.last_flip().is_empty(),"重置后残留旧数据")
    print("REVIEW_OK" if not errors else "REVIEW_FAILED "+str(errors))
    quit(1 if errors else 0)
