extends "res://library/tools/obstacles.gd"
# Press Space first. E is down for just one physics step. Check the actual
# landing, not just the animation that happened to be playing after the tap.
var samples:=[]
var accepted:=0
var rejected:=0
var quick:=false

func jump_at(point:int,h:float,delay:int,move:String):
    await place(point)
    if absf(a.fit.height-h)>.001:expect(a.set_dimensions(h,1.),"height")
    if point==9 and move=="close":a.position.x=15.23
    if point==14:
        if move=="left":a.orbit.rotation.y=-PI*.5
        if move=="right":a.orbit.rotation.y=PI*.5
        if move=="corner":a.position.x+=.69
        a.model.rotation.y=a.orbit.rotation.y+PI
    await tick(3)
    if move!="still":
        Input.action_press(move if move in ["left","right"] else "forward")
        if move=="run":Input.action_press("sprint")
    if move in ["walk","run"]:await tick(7)
    var id:=str([point,h,delay,move])
    await tap("jump")
    await tick(delay-2)
    var at:Vector3=a.position
    var upward:bool=a.velocity.y>0.
    var height:float=a._jump_floor
    expect(not a.is_on_floor() and a._jump_can_vault and a.action=="","normal jump "+id)
    Input.action_press("vault")
    await tick()
    Input.action_release("vault")
    var target:=""
    var grip:=-1.
    var count:=0
    var error:=0.
    var prev:Vector3=a.position
    var step_max:=0.
    var expected_top:float={9:.42,13:1.2,14:2.4}[point]
    # From F10 the running jump passes the first tread. Once less than
    # 60 cm of tread remains ahead, the next reachable lip is at 1.80 m.
    if point==13 and at.x> -14.75:expected_top=1.80
    var expected:bool=(point!=14 or h>1.35 or delay<32)
    for i in 153:
        if a.chooser.visible:
            expect(false,"only one safe landing expected "+id)
            a.chooser.choose(0)
        await tick()
        if a._on_surface(a.action):
            if target=="" or target!=a.action:
                count+=1
                target=a.action
                grip=a.position.y
                for key in ["left","right","forward","sprint"]:Input.action_release(key)
            for side in 2:
                if a.fit.weights[side]>.985:error=maxf(error,a.fit.errors[side])
            step_max=maxf(step_max,prev.distance_to(a.position))
        if i>2 and a.is_on_floor() and a.action=="":break
        prev=a.position
    for key in ["left","right","forward","sprint"]:Input.action_release(key)
    await tick(6)
    if expected:
        accepted+=1
        expect(target!="" and count==1,"exactly one transfer "+id)
        expect(absf(a.position.y-expected_top)<.028 and a.is_on_floor() and a.action=="","land on tread "+id)
        expect(not a._jump_can_vault and not a._jump_vault_tapped and not a.chooser.visible,"consumed "+id)
        expect(step_max<.36,"continuous path "+id)
    else:
        rejected+=1
        expect(target=="" and count==0 and a.is_on_floor() and a.position.y<.02,"too late after apex "+id)
    samples.append([h,point,move,delay,height,at.y,upward,expected_top,grip,target,a.position.y,error*1000.,step_max])

func fence(pick:int):
    await place(1,.08)
    if absf(a.fit.height-1.68)>.001:a.set_dimensions(1.68,1.)
    await tick(4)
    await tap("jump")
    await tick(4)
    await tap("vault")
    var p:Vector3=a.position
    await tick(4)
    expect(paused and a.chooser.visible and a.chooser.options.size()==2 and a.position==p,"paused jump decision")
    if not a.chooser.visible:return
    var want:String=a.chooser.options[maxi(pick,0)].kind
    a.chooser.choose(pick)
    await tick(4)
    if pick>=0:
        expect(a.action==want and a._entry>1 and not a._jump_can_vault,"skip the second push")
        Input.action_press("vault")
        await tick(75)
        Input.action_release("vault")
        expect(not a.chooser.visible and a.action=="" and a.is_on_floor(),"held E does not repeat")
        expect(a.position.z< -1.6 if pick==0 else absf(a.position.y-.8)<.023,"selected destination")
    else:
        await tick(65)
        expect(not a.chooser.visible and a.is_on_floor() and a.position.z>-.5,"cancel resumes original jump")

func after_landing():
    # This runner is already standing on the second tread at tick 32.
    # E must offer a grounded choice for the next one, never another
    # free airborne catch from the preceding jump.
    await place(13)
    Input.action_press("forward")
    Input.action_press("sprint")
    await tick(7)
    await tap("jump")
    await tick(30)
    expect(a.is_on_floor() and absf(a.position.y-1.8)<.025,"already landed at 32")
    await tap("vault")
    expect(a.chooser.visible and not a.terrain.entering_from_air,"landing resets jump link")
    if a.chooser.visible:a.chooser.choose(-1)
    await tick(3)

func negative_cases():
    await place(14)
    await tap("jump")
    await tick(51)
    expect(not visits.has("ReachUp") and a.is_on_floor() and a.position.y<.02,"no automatic grab")
    await place(0)
    var wall=obstacle("BlockedLanding",Vector3(0.,.78,4.65),Vector3(2.,1.56,2.5))
    var roof=obstacle("Ceiling",Vector3(0.,2.37,4.7),Vector3(2.4,.25,2.45))
    await tick(6)
    await tap("jump")
    await tick(5)
    await tap("vault")
    await tick(63)
    expect(not visits.has("ReachUp") and not visits.has("LedgeUp") and not visits.has("StepUp") and a.is_on_floor() and a.position.z>5.93,"ceiling denies transfer")
    roof.free()
    wall.add_to_group("no_traversal")
    await tick(8)
    await tap("jump")
    await tap("vault")
    await tick(63)
    expect(not visits.has("ReachUp") and not visits.has("LedgeUp") and a.position.y<.02,"surface veto")
    wall.free()

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    quick=OS.get_cmdline_user_args().has("--quick")
    for h in [1.35,1.68]:
        for point in [9,13,14]:
            for move in (["still","close","walk","run"] if point==9 else ["still","walk","run"]):
                for delay in ([19] if quick else [4,12,19,25,32]):
                    var late_run:bool=point==13 and h==1.68 and move=="run" and delay==32
                    await jump_at(point,h,26 if late_run else delay,move)
        for dir in ["left","right","corner"]:await jump_at(14,h,9,dir)
    for pick in [-1,0,1]:await fence(pick)
    await after_landing()
    await negative_cases()
    var path:=OS.get_environment("REF02_AIR_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","station","approach","tap_tick","takeoff_ground_m","tap_feet_m","rising","target_top_m","entry_feet_m","motion","landing_y_m","wrist_mm","largest_tick_m"])
        for row in samples:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("AIR LINKS ",n," CHECKS ",accepted," ACCEPT ",rejected," REJECT FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
