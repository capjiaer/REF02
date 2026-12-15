extends SceneTree
var a
var bad: Array = []
var seen := {}
var rows := []
var peak_lock := 0.
var peak_raw := 0.
var peak_latency := 0
var firings := 0
var locked := 0
var sample_count:=0
var summed := Vector2.ZERO
var uncorrected := Vector2.ZERO
var compares := 0
var max_unmatched := 0.0
var psum := 0.0

func _initialize():call_deferred("run")
func tick(n:=1):
    for k in n:await physics_frame

func trial(source,form,frame,matching):
    for key in ["forward","back","sprint","flip_forward","flip_back"]: Input.action_release(key)
    a.reset_player()
    a.use_matching=matching
    a.tuning.choice=form
    a.jog_enabled=source=="Jog"
    a._say("")
    await tick(4)
    var back=source=="Back"
    Input.action_press("back" if back else "forward")
    if source=="Run":Input.action_press("sprint")
    await tick(32)
    var animator=a.animator
    var f: int=frame
    animator.seek(f/30.,true)
    var a0=a.position
    var k="flip_forward" if not back else "flip_back"
    Input.action_press(k)
    await tick()
    Input.action_release(k)
    var lag=0
    while a.action not in ["BackFlip","FrontFlip"] and lag<27:
        lag+=1
        await tick()
    if lag>=27:
        bad.append([source,form,frame,"missed",a.action,a.clip,a.hint])
        return
    var trace=a.last_pair.duplicate()
    var dist=a.position
    var contact=a.foot_side
    var pre=0.
    var after=0.
    var count=0
    var idx:=a.skeleton.find_bone("ball_l") as int
    var anchor=a.skeleton.to_global(a.skeleton.get_bone_global_pose(idx).origin)
    var native=a.animator.current_animation
    var effective:=0
    if matching:
        firings+=1
        if contact>=0: locked+=1
        peak_latency=max(peak_latency,lag)
        if contact>=0 and (native.ends_with("_R")!=trace.get("mirror",false)): bad.append(["support",native,trace])
    for i in range(10):
        await tick()
        if matching and a.plant.index!=-1 and a.plant.live_weight>.99:
            pre=max(pre,a.plant.raw_error)
            after=max(after,a.plant.locked_error)
            peak_raw=max(peak_raw,a.plant.raw_error)
            peak_lock=max(peak_lock,a.plant.locked_error)
            summed+=Vector2(a.plant.raw_error,a.plant.locked_error)
            sample_count+=1
            count+=1
        if not matching and i<7:
            var ball=a.skeleton.to_global(a.skeleton.get_bone_global_pose(idx).origin)
            var slip=Vector2(ball.x-anchor.x,ball.z-anchor.z).length()
            max_unmatched=max(max_unmatched,slip)
            psum+=slip
            compares+=1
    rows.append([source,form,frame+1,matching,lag,native,trace.get("frame",-1),trace.get("entry",-1),trace.get("support","-"),pre*1000,after*1000,count,a.position.z-dist.z])
    if matching and frame in [0,3,6,10,14,19]:
        print("LINK ",rows[-1])

func run():
    var world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var quick=OS.get_cmdline_user_args().has("--quick")
    for test in [["Run",0,20],["Run",1,20],["Jog",0,24],["Jog",1,24],["Back",0,40],["Walk",0,40],["Walk",1,40]]:
        for frame in range(0,test[2],4 if quick else 1):
            await trial(test[0],test[1],frame,true)
            if test[0]=="Run" and test[1]==0:await trial(test[0],test[1],frame,false)
    if locked!=firings or sample_count<firings:bad.append(["no support",locked,firings,sample_count])
    if peak_lock>.022 or peak_latency>15:bad.append(["limits",peak_lock,peak_latency])
    print("HANDOFF ",firings," selections ",locked," locks ",sample_count," mean mm before/after ",summed*1000./max(1,sample_count)," peak m ",peak_raw," → ",peak_lock," max delay frames ",peak_latency)
    print("BASELINE ",compares," direct A mean mm ",psum*1000/max(1,compares)," peak ",max_unmatched)
    print("HANDOFF FAIL ",bad.size()," ",bad.slice(0,6))
    var file=FileAccess.open("user://handoff.csv",FileAccess.WRITE)
    file.store_csv_line(PackedStringArray(["from","form","request","match","wait_ticks","asset","exit","entry","side","max_raw_mm","max_lock_mm","samples","dz"]))
    for row in rows:
        var csv:=PackedStringArray()
        for v in row: csv.append(str(v))
        file.store_csv_line(csv)
    file.close()
    print("RESULT ",ProjectSettings.globalize_path("user://handoff.csv"))
    quit(int(not bad.is_empty()))
