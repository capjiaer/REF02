extends SceneTree
# Black-box movement test. Include the complete recovery, beyond touchdown.
var a
var rows:=[]
var fails:=[]
var count:=0
var case_name:=""
func _initialize():call_deferred("run")
func tick(n:=1):
    for i in n:await physics_frame

func check(ok:bool,name:String):
    count+=1
    if not ok:fails.append([case_name,name,a.clip,a.action,a.position])

func home(h:float):
    for k in a.BINDINGS:Input.action_release(k)
    a.reset_player()
    await tick(8)
    if absf(a.fit.height-h)>.0001:check(a.set_dimensions(h,1.),"height update")
    a.tuning.changes.clear()
    a.jog_enabled=false
    a.use_momentum=true
    a.use_matching=true
    await tick(4)

func run_case(h:float,form:int,gait:String,hold:bool,frame:int,rate:=1.,use_carry:=true):
    case_name=str([h,form,gait,hold,frame,rate,use_carry])
    await home(h)
    a.use_momentum=use_carry
    a.tuning.choice=form
    var intent=a.tuning.variant("FrontFlip")
    a.tuning.put(intent,"rate",rate)
    a.jog_enabled=gait=="Jog"
    Input.action_press("forward")
    if gait=="Run":Input.action_press("sprint")
    await tick(40)
    check(a.clip==gait,"gait")
    var entry:float=a.speed
    a.animator.seek(frame/30.,true)
    var setup:float=a.position.z
    Input.action_press("flip_forward")
    await tick()
    Input.action_release("flip_forward")
    var waited:=0
    while a.action!="FrontFlip" and waited<25:
        setup=a.position.z
        waited+=1
        await tick()
    check(a.action=="FrontFlip","launch")
    if a.action!="FrontFlip":return
    var asset=a.animator.current_animation
    check(str(asset).begins_with("flow/")==use_carry,"running branch")
    var flipped:bool=a._mirror
    var d:float=a.flight.distance
    var air:=false
    var frames:=0
    var after:=0
    var landed:=false
    var delay:=0
    var min_v:float=a.speed
    var air_v:=0.
    var take:=0
    var landed_distance:=0.
    var strike:=-1
    var lowest:=100.
    while frames<190:
        frames+=1
        await tick()
        if not a.is_on_floor() and not landed and a.position.y>.025:
            if not air and not hold:
                Input.action_release("forward")
                Input.action_release("sprint")
            air=true
            if a.position.y>.2:
                air_v+=a.speed
                take+=1
        if air and not landed and a.is_on_floor():
            landed=true
            landed_distance=setup-a.position.z
            strike=a.foot_side
        if not landed or (hold and after<6):min_v=minf(min_v,a.speed)
        if landed:
            if after==delay and a.clip!=gait:delay+=1
            if a._landing_plant:lowest=minf(lowest,a.plant.toe_world.y)
            after+=1
            if after>maxi(28,ceili(25./rate)):break
    var air_average:=air_v/maxi(1,take)
    check(air and landed and a.is_on_floor() and a.action=="","land")
    check(absf(landed_distance-d)<.119,"touchdown position")
    if use_carry:
        var goal:float=entry*a.tuning.get_value(intent,"retention")
        check(absf(air_average-goal)<.045,"air velocity")
        check(min_v>entry*.70,"no forced stop")
        if hold:
            check(a.clip==gait and absf(a.speed-entry)<.035 and delay<=1,"running on contact")
            check(strike==(0 if flipped else 1),"landing leg")
            check(lowest>-.045,"landing toe")
        else:
            check(a.speed<.03 and a.clip=="Idle","released")
    else:
        check(absf(d-a.tuning.get_value(intent,"distance"))<.001 and delay>5,"fixed comparison")
    rows.append([h,form,gait,hold,frame+1,rate,use_carry,entry,air_average,landed_distance,delay,min_v,strike,asset])
    if h==1.68 and frame==0:print("RUNTHROUGH ",rows[-1])

func run():
    var stage=load("res://Playground.tscn").instantiate()
    root.add_child(stage)
    a=stage.get_node("Character")
    var quick=OS.get_cmdline_user_args().has("--quick")
    for h in ([1.68] if quick else [1.68,1.20,1.35,1.50,1.65,1.80]):
        for form in [0,1]:
            for gait in ["Run","Jog"]:
                for frame in [0,10 if gait=="Run" else 12]:
                    await run_case(h,form,gait,true,frame)
                await run_case(h,form,gait,false,2)
            if h==1.68:
                await run_case(h,form,"Run",true,0,1.,false)
                await run_case(h,form,"Run",true,0,.65)
                await run_case(h,form,"Run",true,0,1.50)
    var file=FileAccess.open("user://running_flips.csv",FileAccess.WRITE)
    file.store_csv_line(["height_m","form","gait","hold","frame","rate","momentum","entry_mps","air_mps","landing_m","extra_ticks","minimum_mps","landing_foot","clip"])
    for row in rows:
        var vals:=PackedStringArray()
        for v in row:vals.append(str(v))
        file.store_csv_line(vals)
    file.close()
    print("RUNTHROUGH TESTS ",count," cases ",rows.size()," FAILURES ",fails.size()," ",fails.slice(0,12))
    quit(int(not fails.is_empty()))
