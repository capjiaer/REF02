extends SceneTree
var a
var failures: Array[String] = []
var seen := {}
var min_head_y := 20.0
var max_y := 0.
var max_proxy_error := 0.0
var ids := {}
const ALL := ["left","right","forward","back","sprint","jump","turn","vault","crouch","prone","flip_forward","flip_back","roll","slide","dance","free_orbit"]

func _initialize():
    call_deferred("run")

func check(value, title: String):
    if not value: failures.append(title)
    print("OK " if value else "FAIL ",title,"   ", a.position.snapped(Vector3.ONE*.01)," ",a.stance," ",a.clip," ",a.action," ",a.hint)

func tick(n=1):
    for i in range(n):
        await physics_frame
        seen[a.clip]=true
        var sk=a.skeleton
        var head=sk.get_bone_global_pose(sk.find_bone("Head")).origin
        min_head_y=min(min_head_y,head.y)
        max_y=max(max_y,a.position.y)
        if not a.position.is_finite() or not head.is_finite():
            failures.append("nonfinite")

# Read final poses during the skeleton callback before animation restores
# unmodified transforms at the end of the simulation step.
var proxy_frames:=0
func sample_proxies():
    var sk=a.skeleton
    proxy_frames+=1
    for sample in a.bodies:
        var expected=sk.get_bone_global_pose(sample.get_bone())*sample.get_position_offset()
        var delta=sample.position.distance_to(expected)
        if delta>max_proxy_error+.01:print("PROXY ",proxy_frames," ",sample.name," ",delta," ",a.clip)
        max_proxy_error=max(max_proxy_error,delta)

func press(s, frames=2):
    Input.action_press(s)
    await tick(frames)
    Input.action_release(s)

func place(i=0):
    for s in ALL: Input.action_release(s)
    a.reset_player(i)
    await tick(16)
    min_head_y=20.
    max_y=0.

func run():
    var world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    a.skeleton.skeleton_updated.connect(sample_proxies)
    await place()
    check(a.profile.actions.size()==65 and a.animator.get_animation_list().size()==73 and a.skeleton.get_bone_count()==65,"rig+bank")
    check(a.bodies.size()==17,"proxies")
    await press("left",30)
    check(a.position.x<-.4 and a.clip=="StepLeft","A")
    await press("right",60)
    check(a.position.x>.3 and a.clip=="StepRight","D")
    await press("back",35)
    check(a.clip=="Back","S")
    await place()
    await press("forward",40)
    check(a.clip=="Walk","walk")
    Input.action_press("sprint")
    await press("forward",60)
    check(a.clip=="Run" and abs(a.speed-5.4)<.02,"run")
    Input.action_press("back")
    await tick(6)
    check(a.action=="Pivot","shuttle brake")
    await tick(24)
    check(a.velocity.z>4 and a.clip=="Run","reverse")
    await place()
    await press("jump")
    await tick(19)
    check(a.position.y>1.0 and a.clip=="Jump","jump")
    await tick(30)
    check(a.clip=="Land" and a.is_on_floor(),"land")
    await place()
    a._look(Vector2(490,0))
    await press("forward",50)
    check(a.position.x>.9 and abs(a.position.z-6.5)<.1,"relative to camera")
    await place()
    await press("turn",29)
    check(cos(a.orbit.rotation.y)<-.98 and not a.action,"quick turn")
    for x in ["flip_forward","flip_back","roll","slide","dance"]:
        await place()
        await press(x)
        await tick(33)
        check(a.clip not in ["Idle","Walk"],x)
        if x.begins_with("flip"):
            check(min_head_y<.66 and max_y>.84,"flip rotation")
        if x=="dance":await press("dance")
        await tick(50)
        check(a.is_on_floor() and abs(a.position.y)<.04 and not a.action,"recover "+x)
    await place(1)
    Input.action_press("forward")
    await tick(70)
    await press("vault")
    if a.chooser.visible:
        a.chooser.choose(0)
        await tick(2)
    check(a.action=="Vault","start vault")
    await tick(47)
    check(a.position.z < -1.7 and max_y>.78 and a.is_on_floor(),"finish vault")
    await place(2)
    Input.action_press("forward")
    await tick(75)
    await press("vault")
    await tick(34)
    check(a.action=="Wall" and a.position.y>.30,"wall attach")
    Input.action_release("forward")
    await tick(15)
    check(a.clip=="Cling","wall pause")
    var x0=a.position.x
    await press("right",32)
    check(a.position.x>x0+.4,"traverse")
    var y0=a.position.y
    await press("back",9)
    check(a.position.y<y0-.08,"descend")
    await press("forward",160)
    await tick(40)
    check(a.position.y>3.57 and a.position.z < -8.3 and a.is_on_floor(),"mantle")
    await place(2)
    await press("forward",72)
    await press("vault")
    await tick(16)
    await press("vault")
    await tick(40)
    check(not a.action and a.is_on_floor(),"wall release")
    await place(3)
    await press("crouch")
    await tick(18)
    check(a.stance==1 and a.collider.shape.height<1.2,"crouch")
    await press("forward",224)
    check(a.clip=="CrouchWalk" and a.position.z<5.4,"crouch passage")
    await press("crouch")
    check(a.stance==1,"block stand")
    await press("forward",165)
    await press("crouch")
    check(a.stance==0,"stand after passage")
    await place(4)
    await press("prone")
    await tick(42)
    check(a.stance==2 and a.clip=="Prone","prone")
    await press("forward",333)
    check(a.clip=="Crawl" and a.position.z<5.5,"crawl passage")
    await press("prone")
    check(a.stance==2,"stay low")
    await press("forward",270)
    await press("prone")
    await tick(55)
    check(a.stance==0,"rise")
    await place(5)
    Input.action_press("sprint")
    await press("forward",120)
    check(a.position.y>1.52,"ramp")
    await place()
    check(proxy_frames>1000 and max_proxy_error<.001,"all garment anchors")
    print("proxies ",max_proxy_error," frames ",proxy_frames)
    print("clips seen ",seen.size(), " ",seen)
    print("TEST END ",failures)
    quit(1 if failures.size() else 0)
