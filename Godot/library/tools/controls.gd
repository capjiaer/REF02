extends SceneTree
# A fresh name for each run keeps every test independent from actual saves.
var stage
var a
var menu
var failed := []
var seen := {}
var count := 0
var saved := {}
var key := ""
var pos := Vector3.ZERO

func _initialize():call_deferred("run")
func tick(n:=1):
    for j in n:
        await physics_frame
        seen[str(a.clip)]=true

func check(ok:bool,label:String):
    count+=1
    if not ok:
        print("FAIL ",label," ",a.action," ",a.clip," ",a.position," ",a.hint)
        failed.append(label)

func down(k,frames:=2):
    Input.action_press(k)
    await tick(frames)
    Input.action_release(k)

func home(i:=0):
    for k in a.BINDINGS:Input.action_release(k)
    a.reset_player(i)
    await tick(9)

func remember():
    saved[a.tuning.body_path(key)]=true
    saved[a.tuning.path()]=true

func settings():
    a.preset_name=key
    a.tuning.transient=false
    a.tuning.select_preset(key,1.68,1.)
    remember()
    menu.open_menu()
    await process_frame
    check(paused and a.menu_open and menu.visible,"menu pause")
    check(menu.list.item_count==65 and menu.list.item_count==a.profile.actions.size(),"all actions")
    menu._filter("前空翻")
    check(menu.list.item_count==2,"filter Chinese")
    menu._filter("010")
    check(menu.options==[&"Run"],"filter ID")
    menu._filter("")
    for k in a.profile.actions:
        menu.select_key(k)
        check(menu.native==a.profile.resolve(k) and menu.current.current_animation==menu.native and menu.effective>0 and menu.controls.has("rate"),"preview "+str(k))
        check(menu.list.is_selected(menu.options.find(k)),"highlight "+str(k))
        menu._scrub(0)
        menu._step(1)
        check(not menu.playing and is_equal_approx(menu.preview_pos,1./30.),"frame "+str(k))
        await process_frame
    menu.select_key("Run")
    check(menu.frame_total==20,"loop period")
    menu.controls.speed.value=4.1
    menu.controls.rate.value=1.20
    check(is_equal_approx(menu.effective,4.1/5.4*1.20),"stride vs. playback")
    menu.select_key("FrontFlip")
    menu.controls.rate.value=1.50
    menu.controls.distance.value=2.25
    check(is_equal_approx(menu.effective,1.50) and a.tuning.get_value("BackFlip","rate")==1.0,"independent playback")
    menu._change_form()
    check(menu.clip=="FrontFlipB" and a.tuning.choice==1,"alternate form")
    menu.height_btn.select(0)
    menu._change_body(0)
    remember()
    check(is_equal_approx(a.fit.height,1.20) and a.tuning.changes.is_empty() and a.tuning.choice==0,"base switch")
    check(is_equal_approx(a.tuning.get_value("Run","speed"),4.6) and is_equal_approx(a.tuning.get_value("Turn","rate"),1.15),"compact preset")
    menu.select_key("Run")
    menu.controls.speed.value=5.8
    menu.arm_btn.select(2)
    menu._change_body(2)
    remember()
    check(a.tuning.changes.is_empty() and is_equal_approx(a.fit.reach_ratio,1.10),"reach isolated")
    menu.controls.speed.value=6.1
    menu.close_menu()
    await tick(4)
    check(not paused and not a.menu_open,"resume")
    var fresh=a.TUNING.duplicate(true)
    var b=fresh.saved_body(key,1.68)
    check(b.is_equal_approx(Vector2(1.2,1.1)),"saved body")
    fresh.select_preset(key,b.x,b.y)
    check(is_equal_approx(fresh.get_value("Run","speed"),6.1),"new instance compact long")
    fresh.select_preset(key,1.2,1.)
    check(is_equal_approx(fresh.get_value("Run","speed"),5.8),"new instance compact normal")
    fresh.select_preset(key,1.68,1.)
    check(is_equal_approx(fresh.get_value("Run","speed"),4.1) and is_equal_approx(fresh.get_value("Run","rate"),1.20) and fresh.choice==1,"new instance reference")
    fresh.put("Run","rate",99.)
    check(is_equal_approx(fresh.get_value("Run","rate"),1.75),"bounds")
    check(a.set_dimensions(1.68,1.),"back to reference")
    a.tuning.transient=true
    check(is_equal_approx(a.tuning.get_value("Run","speed"),4.1),"memory isolated")
    for path in saved:
        if path.begins_with("user://motion_"+key+"_") or path=="user://body_"+key+".cfg":
            if FileAccess.file_exists(path):DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    print("SLOTS ",saved.size()-1," names isolated")

func playback():
    await home()
    Input.action_press("sprint")
    await down("forward",44)
    check(absf(a.speed-4.1)<.02 and absf(a.animator.speed_scale-1.2*4.1/5.4)<.01,"live run")
    a.tuning.choice=0
    await home()
    var start=a.position
    await down("flip_forward",2)
    check(absf(a._duration-.8)<.0001 and absf(a.flight.duration-.8)<.0001,"one acceleration only")
    await tick(43)
    check(a.action=="FrontFlip","before .80 s")
    await tick(6)
    check(a.action=="" and absf(start.z-a.position.z-2.25)<.022 and a.is_on_floor(),"full forward displacement")
    await home()
    await down("flip_back")
    check(absf(a._duration-1.20)<.001,"backward duration unchanged")
    await home()
    Input.action_press("sprint")
    Input.action_press("forward")
    await tick(40)
    a.animator.seek(3./30.,true)
    await down("flip_forward")
    check(a.action=="FrontFlip" and a._entry>1 and absf(a._clock-a.flight.previous)<.0001,"trimmed start follows speed")
    await tick(60)
    check(a.is_on_floor(),"landing at new rate")
    await home()
    menu.open_menu()
    menu.select_key("Run")
    menu._reset_clip()
    check(is_equal_approx(a.tuning.get_value("Run","speed"),5.4) and is_equal_approx(a.tuning.get_value("FrontFlip","rate"),1.5),"reset clip")
    menu._reset_all()
    check(a.tuning.changes.is_empty() and a.tuning.choice==0,"reset preset")
    menu.close_menu()

func directions():
    await home()
    for posture in [0,1,2]:
        await home()
        if posture==1:await down("crouch")
        if posture==2:await down("prone")
        await tick(49)
        for k in ["left","right","back","forward"]:
            await down(k,17)
            var i=["forward","back","left","right"].find(k)
            check(a.clip==a.Motion.GAITS[posture][i],"posture %d %s"%[posture,k])
    await home()
    for d in ["forward","back"]:
        Input.action_press(d)
        for side in ["left","right"]:
            await down(side,14)
            var n=("Walk" if d=="forward" else "Back")+side.capitalize()
            check(a.clip==n,n)
        Input.action_release(d)
    await home()
    Input.action_press("right")
    await down("turn")
    check(a.clip=="TurnRight","right turn")
    for sign_dir in [1,-1]:
        await home()
        a.orbit.rotation.y=sign_dir*1.2
        await tick(3)
        check(a.clip==("TurnSmallL" if sign_dir>0 else "TurnSmallR"),"look turn")
    await home(2)
    a.position.z=-7.6
    await tick(8)
    await down("vault")
    await tick(30)
    await down("left",13)
    check(a.clip=="TraverseLeft","wall left")
    await home()

func run():
    key="qa_"+str(OS.get_process_id())+"_"+str(Time.get_ticks_usec())
    stage=load("res://Playground.tscn").instantiate()
    root.add_child(stage)
    a=stage.get_node("Character")
    menu=stage.get_node("MotionPanel")
    await home()
    await settings()
    await playback()
    await directions()
    print("SEEN ",seen.keys())
    print("CONTROLS ",count," FAILURES ",failed.size()," ",failed.slice(0,6))
    quit(int(not failed.is_empty()))
