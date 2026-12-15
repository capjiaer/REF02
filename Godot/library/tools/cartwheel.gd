extends "res://library/tools/obstacles.gd"
# Check the actual travelled distance, time, and planted hands. An older
# 2.74 m path may fit beside a wall when the new default 3.15 m path cannot.
var rows:=[]
func sample(h:float,reach:float,sign_x:int,setting:String):
    await place()
    if absf(a.fit.height-h)>.0001 or absf(a.fit.reach_ratio-reach)>.0001:
        expect(a.set_dimensions(h,reach),"body")
        await tick(4)
    a.tuning.changes.clear()
    var button:="left" if sign_x<0 else "right"
    var key:="CartwheelLeft" if sign_x<0 else "CartwheelRight"
    var opposite:="CartwheelRight" if sign_x<0 else "CartwheelLeft"
    var rate:=1.15
    var metres:=3.15
    if setting=="old":
        rate=1.
        metres=2.73808
    if setting=="fast":
        rate=1.75
        metres=3.65
    if setting=="slow":
        rate=.5
        metres=2.65
    if setting!="default":
        a.tuning.put(key,"rate",rate)
        a.tuning.put(key,"distance",metres)
    var label:=str([h,reach,key,setting])
    expect(absf(a.tuning.get_value(opposite,"rate")-1.15)<.00001 and absf(a.tuning.get_value(opposite,"distance")-3.15)<.00001,"opposite unchanged "+label)
    Input.action_press(button)
    if setting=="default":await tick(6)
    Input.action_press("flip_forward")
    await tick()
    Input.action_release("flip_forward")
    # Godot processes just-pressed on the next step. Keep the direction
    # through that step, exactly as when holding A or D while tapping F.
    await tick()
    Input.action_release(button)
    expect(a.action=="Cartwheel" and a.clip==key,"entered "+label)
    var start:Vector3=a._start
    var time:float=a._duration
    var ticks:=0
    var max_y:=0.
    var err:=0.
    var hand:=[0,0]
    var heading:=0.
    while a.action=="Cartwheel" and ticks<220:
        for j in 2:
            if a.fit.weights[j]>.985:
                hand[j]+=1
                err=maxf(err,a.fit.errors[j])
        var delta:Vector3=a.position-start
        max_y=maxf(max_y,absf(delta.y))
        heading=maxf(heading,absf(delta.z))
        await tick()
        ticks+=1
    var travel:float=sign_x*(a.position.x-start.x)
    var planned:=metres*h/1.68
    expect(a.is_on_floor() and not a.flight.interrupted and absf(travel-planned)<.005 and max_y<.002 and heading<.002,"signed travel "+label+" got "+str([travel,a.is_on_floor(),a.flight.interrupted,max_y,heading,start]))
    expect(absf(time-1.36/rate)<.00001 and absf(ticks-time*60.)<1.05,"duration "+label+" frames "+str(ticks))
    expect(hand[0]>1 and hand[1]>1 and err<.025,"both hands "+label)
    rows.append([h,reach,key,setting,rate,time,ticks,planned,travel,max_y*1000.,hand[0],hand[1],err*1000.])

func near_wall(sign_x:int):
    await place()
    if absf(a.fit.height-1.68)>.0001 or absf(a.fit.reach_ratio-1.)>.0001:
        expect(a.set_dimensions(1.68,1.),"reset body")
    a.tuning.changes.clear()
    var wall=obstacle("SideWall",Vector3(sign_x*3.33,1.6,6.5),Vector3(.18,3.2,2.))
    await tick(5)
    var key:="CartwheelLeft" if sign_x<0 else "CartwheelRight"
    var side:="left" if sign_x<0 else "right"
    for shorter in [false,true]:
        await place()
        if shorter:a.tuning.put(key,"distance",2.74)
        Input.action_press(side)
        await tap("flip_forward")
        Input.action_release(side)
        if not shorter:expect("3.15" in a._notice,"side obstacle hint "+side)
        await tick(85)
        expect(visits.has("Cartwheel")==shorter and a.is_on_floor() and absf(a.position.x)<2.76,"wall clearance "+str([side,shorter]))
    wall.free()

func support_strip(direction:int,wide:bool):
    # A narrow rail will support the centre line and both endpoints.
    # Its back edge is under the character, before the second palm.
    await place()
    a.tuning.changes.clear()
    var strip=obstacle("PlantedHands",Vector3(0.,.29,6.5),Vector3(9.,.58,1.40 if wide else .40))
    a.position.y=.584
    await tick(12)
    visits={}
    var dir:="left" if direction<0 else "right"
    Input.action_press(dir)
    await tap("flip_forward")
    Input.action_release(dir)
    if not wide:expect("支撑" in a._notice,"palm hint "+dir)
    await tick(82)
    expect(visits.has("Cartwheel")==wide and a.is_on_floor() and absf(a.position.y-.58)<.01 and absf(a.position.x-(3.15*direction if wide else 0.))<.05,"palm support "+str([dir,wide]))
    strip.free()

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var quick:=OS.get_cmdline_user_args().has("--quick")
    for h in ([1.35,1.68] if quick else [1.2,1.35,1.5,1.65,1.68,1.8]):
        for reach in ([1.] if quick else [.9,1.,1.1]):
            for sign_x in [-1,1]:await sample(h,reach,sign_x,"default")
    for direction in [-1,1]:
        for setup in ["old","fast","slow"]:await sample(1.68,1.,direction,setup)
        await near_wall(direction)
        for wide in [false,true]:await support_strip(direction,wide)
    var path:=OS.get_environment("REF02_CART_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","arm_ratio","key","setting","rate","duration_s","ticks_60hz","planned_m","actual_m","max_vertical_mm","left_lock_ticks","right_lock_ticks","max_wrist_mm"])
        for row in rows:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("CARTWHEELS ",rows.size()," CASES ",n," CHECKS FAILURES ",failures.size()," ",failures.slice(0,5))
    quit(int(not failures.is_empty()))
