extends SceneTree
## Trigger on every frame of the office Sprint cycle. The rig, collision body,
## measured sole samples and input handling are the live ones, with fixed dt.
var a
var lab
var rig:Skeleton3D
var hz:=60
var dt:=1./60.
var errors:=0
var brakes:=0
var flips:=0
var context:=""
var worst_slide:=0.
var largest_gap:=0.
var lowest:=INF
var hip_speed:=0.
var max_wait:=0.
var legs:=PackedInt32Array()
var previous:Array[Quaternion]=[]
var peak_turn:=0.

func _initialize() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
    dt=1./hz
    Engine.physics_ticks_per_second=hz
    run.call_deferred()

func check(ok:bool,reason:String) -> void:
    if ok:return
    if errors<12:push_error("%s %d Hz %s"%[context,hz,reason])
    errors+=1

func step(key:=0,z:=-1,sprint:=true,x:=0) -> void:
    a._key=key
    a._drive(dt,x,z,sprint,false,false)

func ready_at(h:float,phase:int,subdivisions:=0) -> bool:
    context="%s %.0f cm #%d"%[lab.body.get_meta("profile"),100.*h,phase]
    a.reset_player(1)
    a.position.z=10.
    for n in ceili(.20*hz):step(0,0,false)
    if not a.fit.set_at_rest(a,h) or absf(a.fit.height-h)>.0001:
        check(false,"未切入目标身高")
        return false
    for j in roundi(.68*hz):step()
    var loop:StringName=a.choices.sprint() if subdivisions>0 else &"ref_010"
    if a._anim.current_animation!=loop:
        check(false,"没有进入冲刺循环")
        return false
    var sample_time:float=a._anim.current_animation_length*(phase-1)/subdivisions if subdivisions>0 else (phase-1)/30.
    a._anim.seek(sample_time,true)
    a._anim.advance(0.)
    return true

func gap() -> float:
    var y:float=a._sole.lowest(false)*a.fit.ratio+a._model.position.y+a.position.y
    lowest=minf(lowest,y)
    return y

func brake(h:float,phase:int) -> void:
    if not ready_at(h,phase):return
    var left:bool=a._left_leads()
    var last:=0.
    var matched:=false
    var speed:=0.
    for j in roundi(.54*hz):
        step(0,0,false)
        if j==0:matched=a._anim.current_animation==&"ref_012"
        var hip:=rig.to_global(rig.get_bone_global_pose(rig.find_bone("pelvis")).origin)
        if j:speed=maxf(speed,absf(hip.y-last)/dt)
        last=hip.y
        gap()
        # Inspect the brake plant before the rear foot steps through on recovery.
        if j==roundi(.15*hz)-1:check(a._left_leads()==left,"急停换错支撑侧")
    check(matched and a.speed_mps<.04,"松开按键后仍在移动")
    check(speed<3.25,"收步时骨盆垂直速度过快 %.2f"%speed)
    hip_speed=maxf(hip_speed,speed)
    brakes+=1

func sample_legs(active:bool) -> void:
    for k in legs.size():
        var q:=rig.get_bone_pose_rotation(legs[k])
        if active and k<previous.size():
            peak_turn=maxf(peak_turn,rad_to_deg(q.angle_to(previous[k]))/dt)
        if k<previous.size():previous[k]=q
        else:previous.append(q)

func landing(h:float,phase:int,take:String,change:=0) -> void:
    if not ready_at(h,phase):return
    context+=" %s 接法 %d"%[take,change]
    a.choices.set_one("front",take)
    previous.clear()
    var contact:=-1
    var first:=-1
    var airborne:=false
    var side:=""
    var mark:=Vector3.ZERO
    var index:=-1
    for j in roundi(1.8*hz):
        if contact<0 or j<=contact+int(.018*hz):step(KEY_Q if not j else 0)
        elif change==1:step(0,0,false)
        elif change==2:step(0,1)
        elif change==3:step(0,-1,false)
        elif change==4:step(0,0,true,1)
        else:step()
        if first<0 and a._action!=&"":
            first=j
            max_wait=maxf(max_wait,first*dt)
            var meta:Dictionary=a.ref_links.last_entry
            check(meta.has("support") and (meta.support=="R")==a._action.ends_with("_r"),"错过蹬地脚")
        if a.position.y>.25:airborne=true
        if airborne and contact<0 and a.position.y<.004:
            contact=j
            side=a.ref_links.last_exit.get("support","")
            check(side in ["左","右"],"着地丢失支撑脚")
            index=rig.find_bone("ball_l" if side=="左" else "ball_r")
            mark=rig.to_global(rig.get_bone_global_pose(index).origin)
            check(a.speed_mps>3.55,"落地时速度中断")
        sample_legs(contact>=0)
        var g:=gap()
        if contact<0:continue
        var elapsed:=(j-contact)*dt
        if elapsed<=.05001:
            # Measure the actual metatarsal, not the capsule or IK target.
            var point:=rig.to_global(rig.get_bone_global_pose(index).origin)
            var slip:=Vector2(mark.x-point.x,mark.z-point.z).length()
            worst_slide=maxf(worst_slide,slip)
            largest_gap=maxf(largest_gap,g)
            check(slip<.007 and g<.009,"落脚漂移 %.1f mm，净空 %.1f mm"%[slip*1000.,g*1000.])
        if elapsed>.145:break
    check(first>=0 and contact>first,"未完成助跑翻转")
    flips+=1

func run() -> void:
    lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    a=lab.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    for i in 3:
        if i:lab.choose(i)
        rig=lab.skeleton
        legs.clear()
        for b in ["thigh_l","thigh_r","calf_l","calf_r","foot_l","foot_r","pelvis"]:
            legs.append(rig.find_bone(b))
        a.choices.company()
        a.footwork.enabled=true
        for h in a.fit.sizing.heights:
            for phase in range(1,21):brake(h,phase)
            for take in ["tuck","scissor"]:
                for phase in range(1,21):landing(h,phase,take)
                if h in [1.2,1.8]:
                    for mode in range(1,5):landing(h,6,take,mode)
    check(brakes==300 and flips==648,"测试组合缺失")
    check(lowest>=0.,"脚底穿地")
    check(peak_turn<1300.,"接跑时腿部旋转过快")
    check(max_wait<.19+dt,"输入超时")
    print("SUPPORT hz=%d brakes=%d flips=%d slide=%.3fmm gap=%.3fmm min=%.3fmm hip=%.3fm/s turn=%.1fdeg/s wait=%.3fs errors=%d"%[
        hz,brakes,flips,worst_slide*1000.,largest_gap*1000.,lowest*1000.,hip_speed,peak_turn,max_wait,errors])
    if not errors:print("SUPPORT_OK")
    quit(1 if errors else 0)
