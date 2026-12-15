extends "res://library/tools/obstacles.gd"
func reset_pose(height:=1.68,lane:=false):
    await place(3 if lane else 0)
    a.tuning.changes.clear()
    if absf(a.fit.height-height)>.0001:expect(a.set_dimensions(height,1.),"shape")
    await tick(6)
    await tap("crouch")
    await tick(22)
    expect(a.stance==1 and a.clip=="Crouch","sneaking")
    if lane:
        a.position.z=5.58
        await tick(5)

func basic(height:float,dir:String,hold:bool,rate:=1.):
    var tunnel:=dir=="forward"
    await reset_pose(height,tunnel)
    a.tuning.put("SneakRoll","rate",rate)
    var expected:float=a.tuning.get_value("SneakRoll","distance")*height/1.68
    if dir!="":Input.action_press(dir)
    await tick(8)
    await tap("roll")
    var start:Vector3=a._start
    var id:=str([height,dir,hold,rate])
    expect(a.action=="SneakRoll" and a.clip=="SneakRoll" and a.stance==1,"enter "+id)
    if not hold and dir!="":Input.action_release(dir)
    var low:=true
    var frames:=0
    while a.action=="SneakRoll" and frames<140:
        await tick()
        frames+=1
        if a.stance!=1 or a.clip in ["Idle","CrouchOut","Walk","Run"]:low=false
    expect(a.stance==1 and a.action=="" and low and a.is_on_floor() and not a.sneak_roll.interrupted,"low recovery "+id)
    expect(absf(a.position.distance_to(start)-expected)<.026,"travel "+id)
    await tick(7)
    if hold:expect(a.clip in ["CrouchWalk","CrouchLeft","CrouchRight","CrouchBack"] and a.speed>.1,"continue stealth "+id)
    else:expect(a.clip=="Crouch" and a.speed<.02,"remain crouched "+id)
    if dir!="":Input.action_release(dir)

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    for h in [1.2,1.35,1.5,1.65,1.68,1.8]:
        await basic(h,"forward",true)
    for dir in ["","forward","back","left","right"]:await basic(1.68,dir,false)
    for rate in [.5,1.75]:await basic(1.68,"forward",true,rate)
    await reset_pose()
    var first=obstacle("LowBeam",Vector3(0.,1.105,5.3),Vector3(2.,.08,.25))
    await tick(2)
    await tap("roll")
    expect(not visits.has("SneakRoll") and a.stance==1,"low clearance rejected")
    first.free()
    await reset_pose()
    var wall=obstacle("Solid",Vector3(0.,1.,5.4),Vector3(2.,2.,.3))
    await tick(2)
    await tap("roll")
    expect(not visits.has("SneakRoll") and a.stance==1,"wall rejected")
    wall.free()
    await reset_pose()
    await tap("roll")
    await tick(9)
    wall=obstacle("LateWall",a.position+Vector3(0.,1.,-.65),Vector3(2.,2.,.16))
    await tick(38)
    expect(a.sneak_roll.interrupted and a.stance==1 and a.position.z>wall.position.z+.32 and a.action=="","late wall stays low")
    wall.free()
    await place()
    await tap("crouch")
    await tap("roll")
    await tick(6)
    expect(a.action=="SneakRoll" and a.stance==1,"immediate C then X")
    await place()
    await tap("roll")
    await tick(58)
    expect(visits.has("Roll") and not visits.has("SneakRoll") and a.stance==0,"ordinary roll")
    print("SNEAK ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
