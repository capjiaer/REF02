extends "res://library/tools/obstacles.gd"
var history:=[]
func keytap(k:int):
    var ev:=InputEventKey.new()
    ev.physical_keycode=k
    ev.pressed=true
    Input.parse_input_event(ev)
    await process_frame
    var up:=InputEventKey.new()
    up.physical_keycode=k
    up.pressed=false
    Input.parse_input_event(up)
    await process_frame
    await tick(2)

func go(where:int,z:=999.):
    if a.chooser.visible:await keytap(KEY_ESCAPE)
    await place(where,z)
    a.tuning.changes.clear()
    a.tuning.choice=0
    await tick(3)

func check_choice(code:int,expected:String,runup:=false):
    await go(1,.42 if not runup else 1.65)
    if runup:
        Input.action_press("forward")
        Input.action_press("sprint")
        await tick(21)
    await keytap(KEY_E)
    var p:Vector3=a.position
    var clock:float=a.animator.current_animation_position
    await tick(8)
    expect(paused and a.chooser.visible and a.chooser.options.size()==3,"three choices "+str(code))
    expect(a.position==p and is_equal_approx(a.animator.current_animation_position,clock),"frame frozen")
    print("MENU ",a.decision_options," ",a.decision_reason)
    await keytap(code)
    expect(not paused and not a.chooser.visible and a._marked_place==1 and a.action==expected,"select "+str(code)+" "+expected)
    if expected=="":return
    Input.action_release("forward")
    Input.action_release("sprint")
    await tick(96)
    if expected=="LedgeUp":
        expect(absf(a.position.y-.8)<.02 and a.is_on_floor(),"on top")
    else:expect(a.position.z< -1.6 and a.position.y<.02 and a.is_on_floor(),"other side")

func stairs_case(height:float,runup:bool):
    await go(9)
    if absf(a.fit.height-height)>.001:expect(a.set_dimensions(height,1.),"stair body")
    await tick(5)
    Input.action_press("forward")
    if runup:Input.action_press("sprint")
    var guard:=0
    var low:=INF
    while guard<420 and a.position.x>10.20:
        await tick()
        if guard>35:low=minf(low,a.speed)
        guard+=1
        if guard%55==0:print("WALK ",guard," ",a.position," ",a.clip," ",a.stairs.count," ",a.stairs.supported)
    Input.action_release("forward")
    Input.action_release("sprint")
    await tick(14)
    expect(a.stairs.count==3 and absf(a.position.y-1.26)<.02 and a.is_on_floor(),"up three steps "+str(height)+" "+str(runup))
    expect(low>.32,"no wall stop")
    print("STAIRS ",height," ",a.position," ",low," ",a.stairs.count)
    Input.action_press("back")
    guard=0
    while guard<500 and a.position.x<15.74:
        await tick()
        guard+=1
    Input.action_release("back")
    await tick(16)
    expect(absf(a.position.y)<.02 and a.is_on_floor() and a.position.x>15.2,"down three steps")

func simple_case(station:int,key:String,expected:String,y:float):
    await go(station)
    if absf(a.fit.height-1.68)>.001:a.set_dimensions(1.68,1.)
    await tick(5)
    await tap(key)
    if a.chooser.visible:await keytap(KEY_E)
    await tick(8)
    expect(a.action==expected,"station "+str(station)+" "+key+" -> "+expected)
    await tick(95)
    expect(absf(a.position.y-y)<.028 and a.is_on_floor(),"station "+str(station)+" land at "+str(y))

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    await check_choice(KEY_ESCAPE,"")
    await check_choice(KEY_1,"LedgeUp")
    await check_choice(KEY_2,"Vault")
    await check_choice(KEY_3,"FrontFlip")
    await check_choice(KEY_E,"LedgeUp")
    await check_choice(KEY_E,"Vault",true)
    for h in ([1.68] if OS.get_cmdline_user_args().has("--quick") else [1.20,1.35,1.50,1.65,1.68,1.80]):
        await stairs_case(h,false)
        await stairs_case(h,true)
    await simple_case(9,"flip_forward","FrontFlip",.42)
    await simple_case(10,"vault","ReachUp",1.60)
    await simple_case(11,"vault","LedgeUp",.84)
    await simple_case(11,"flip_forward","FrontFlip",.84)
    print("TERRAIN ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
