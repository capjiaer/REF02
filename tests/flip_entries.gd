extends "support.gd"
## Cross each available sprint loop with the two local running flips.
## The physics clock and rendered leg pose both advance on the input tick.
const PHASES:=20
const RUNS:=["regular","parkour","company"]
var trials:=0
var largest_lift:=0.

func observe() -> void:
    gap()
    largest_lift=maxf(largest_lift,a._model.position.y)
    for j in legs.size():
        var q:=rig.get_bone_global_pose(legs[j]).basis.get_rotation_quaternion()
        if j<previous.size():
            var rate:=rad_to_deg(previous[j].angle_to(q))/dt
            peak_turn=maxf(peak_turn,rate)
            previous[j]=q
        else:previous.append(q)

func takeoff(h:float,style:String,phase:int,back:bool) -> void:
    if not ready_at(h,phase,PHASES):return
    var dest:=&"run_backflip" if back else &"run_frontflip"
    context+=" "+style+" -> "+str(dest)
    previous.clear()
    observe()
    step(KEY_E if back else KEY_Q)
    check(a._action==dest and a._elapsed>0.,"跑动空翻没有即时接入")
    observe()
    # Release direction after the input. Include the frame past the blend.
    for j in ceili(.22*hz):
        step(0,0,false)
        observe()
    trials+=1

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
        for bone in ["thigh_l","thigh_r","calf_l","calf_r","foot_l","foot_r","pelvis"]:
            legs.append(rig.find_bone(bone))
        a.footwork.enabled=false
        for h in a.fit.sizing.heights:
            for style in RUNS:
                a.choices.apply({"run":style,"front":"local","back":"local"})
                for phase in range(1,PHASES+1):
                    takeoff(h,style,phase,false)
                    takeoff(h,style,phase,true)
            print("ENTRY_SIZE %s %d n=%d min=%.3f lift=%.2f turn=%.1f errors=%d"%[
                lab.body.get_meta("profile"),roundi(h*100.),trials,lowest*1000.,largest_lift*1000.,peak_turn,errors])
    check(trials==1800,"遗漏脚步相位或角色")
    check(lowest>=0.,"起跳之前脚底穿入地面")
    check(largest_lift<.05,"切入时整体抬高过多")
    check(peak_turn<1800.,"腿部突然转向")
    print("FLIP_ENTRY hz=%d count=%d minimum=%.3f lift=%.3f turn=%.1f errors=%d"%[
        hz,trials,lowest*1000.,largest_lift*1000.,peak_turn,errors])
    if not errors:print("ENTRY_OK")
    quit(1 if errors else 0)
