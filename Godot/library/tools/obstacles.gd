extends SceneTree
var failures := []
var a
var world
var visits := {}
var n:=0
func _initialize():call_deferred("run")
func tick(total:=1):
    for i in total:
        await physics_frame
        visits[str(a.action)]=true
        if not a.position.is_finite():failures.append("invalid position")

func expect(ok,label):
    n+=1
    if not ok:failures.append(label)
    print("OK " if ok else "FAIL ",label,"  ",a.clip," ",a.position," ",a.hint)

func place(i:=0,z:=999.):
    for k in a.BINDINGS:Input.action_release(k)
    a.reset_player(i)
    if z<900:a.position.z=z
    await tick(10)
    visits={}

func tap(key):
    Input.action_press(key)
    await tick(2)
    Input.action_release(key)

func obstacle(title:String,pos:Vector3,size:Vector3):
    var shape:=BoxShape3D.new()
    shape.size=size
    return world.get_node("Courtyard")._solid(title,pos,shape)

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    await place(2,-7.84)
    var origin=a.position
    await tap("flip_forward")
    await tick(15)
    expect(not visits.has("FrontFlip") and a.position.distance_to(origin)<.01 and a.is_on_floor(),"no space")
    await place(2,-6.18)
    origin=a.position
    await tap("flip_forward")
    expect(a.action=="FrontFlip" and a.flight.distance<2. and a.flight.distance>=1.7,"shorten")
    await tick(82)
    expect(a.position.z> -8.045 and absf(origin.z-a.position.z-a.flight.distance)<.015 and a.is_on_floor(),"short landing")
    await place()
    var ceiling=obstacle("Ceiling",Vector3(0,2.15,5.5),Vector3(4,.22,4))
    await tick(4)
    await tap("flip_forward")
    expect(a.action=="" and not a.flight.active,"low ceiling")
    ceiling.free()
    await place()
    await tap("flip_forward")
    await tick(21)
    var wall=obstacle("LateWall",Vector3(0,1.6,4.88),Vector3(4,3.2,.12))
    await tick(27)
    expect(visits.has("Drop") and a.flight.interrupted and not a.flight.active,"late collision")
    await tick(39)
    expect(a.position.z>5.175 and a.is_on_floor() and a.action=="","recover after collision")
    wall.free()
    await place()
    a.position.z=-19.8
    await tick(6)
    await tap("flip_forward")
    expect(not visits.has("FrontFlip") and a.is_on_floor(),"arena limit")
    await place(1,.38)
    var blocker=obstacle("HighRail",Vector3(-9.2,1.86,-.95),Vector3(1.2,1.55,.4))
    await tick(3)
    await tap("vault")
    expect(not visits.has("Vault"),"blocked vault")
    blocker.free()
    await place()
    await tap("flip_forward")
    await tick(62)
    await tap("roll")
    await tick(16)
    expect(a.action=="Roll","allowed flip to roll buffered")
    await place()
    await tap("flip_forward")
    await tick(3)
    await tap("roll")
    await tick(80)
    expect(not visits.has("Roll"),"reject premature roll")
    await place()
    await tap("flip_forward")
    await tick(62)
    await tap("flip_back")
    await tick(16)
    expect(not visits.has("BackFlip"),"no direct flip reversal")
    await place()
    await tap("roll")
    await tick(45)
    await tap("flip_forward")
    await tick(13)
    expect(a.action=="FrontFlip","roll into flip")
    await place()
    await tap("flip_forward")
    await tick(14)
    expect(not a.set_dimensions(1.2,.9),"no rescale in air")
    await place()
    await tick(3)
    var far=load("res://Character.tscn").instantiate()
    far.position=Vector3(3.,.02,6.5)
    world.add_child(far)
    var start=far.position
    a.tuning.put("Run","rate",1.3)
    await tap("forward")
    await tick(6)
    expect(far.position==start and not far.local_player and not far.camera.current and a.camera.current,"input isolated")
    expect(is_equal_approx(far.tuning.get_value("Run","rate"),1.),"actors independent")
    far.free()
    print("OBSTACLES ",n," FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
