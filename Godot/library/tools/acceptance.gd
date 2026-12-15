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

var scene
var flags := {}
var max_palm := 0.0
var max_wall := 0.0
var max_offset := 0.0
var sampled := 0
var physical_count := 0
var nchecks := 0
var results:= []
var hands := []
var quick := false
var last_pose = Vector3.ZERO
var proxy_error:=0.0
var stunt_peak:=0.0

func check(ok,label):
    nchecks+=1
    if not ok:
        failures.append(label)
        print("FAIL ",label," ",a.clip," ",a.action," ",a.position," ",a.hint," ",a.velocity)

func tick(n=1):
    for i in n:
        await physics_frame
        flags[str(a.action)]=true
        seen[str(a.clip)]=true
        max_y=max(max_y,a.position.y)
        if not a.position.is_finite():failures.append("nonfinite")
        if a.action in ["Cartwheel","Vault","Wall","Mantle"]:
            for j in 2:
                if a.fit.weights[j]>.985:
                    var err=a.fit.errors[j]
                    if a.action=="Cartwheel":
                        max_palm=max(max_palm,err)
                        sampled+=1
                        hands[j]+=1
                    elif a.action=="Wall":
                        max_wall=max(max_wall,err)
                    elif a.action in ["Vault","Mantle"]:
                        max_offset=max(max_offset,err)
                        physical_count+=1

func press(s,frames=2):
    Input.action_press(s)
    await tick(frames)
    Input.action_release(s)

func release_input():
    for k in ALL: Input.action_release(k)

func place(i=0):
    release_input()
    a.reset_player(i)
    await tick(11)
    max_y=a.position.y
    flags={}
    hands=[0,0]

func body_run(h,arm):
    await place()
    check(a.set_dimensions(h,arm),"change body")
    await tick(5)
    var ratio=h/1.68
    check(abs(a.fit.height-h)<.0002 and abs(a.collider.shape.height-h)<.001 and abs(a.model.scale.x-ratio)<.001,"scale")
    check(abs(a.fit.arm_span()-ratio*.3997*arm)<.002,"arm span")
    max_palm=0.0
    max_wall=0.0
    max_offset=0.0
    for s in ["left","right"]:
        await place()
        Input.action_press(s)
        await press("flip_forward")
        Input.action_release(s)
        await tick(90)
        check("Cartwheel" in flags and a.is_on_floor() and abs(abs(a.position.x)-3.15*ratio)<.025,"cartwheel "+s)
        check(hands[0]>2 and hands[1]>2,"both palms "+s)
    check(max_palm<.025,"palm max "+str(max_palm))
    await place(2)
    a.position.z=-7.63
    await tick(9)
    await press("vault")
    await tick(30)
    check(a.action=="Wall","grab")
    check(max_wall<.012,"wall wrists")
    await press("forward",245)
    check("Mantle" in flags and a.is_on_floor() and a.position.y>3.65,"mantle")
    await place(1)
    a.position.z=.38
    await tick(8)
    await press("vault")
    if a.chooser.visible:
        var idx:int=a.chooser.options.find_custom(func(r):return r.kind==&"Vault")
        check(idx>=0,"vault offered")
        a.chooser.choose(idx)
    await tick(49)
    check("Vault" in flags and a.position.z< -1.90,"vault 80 cm")
    await place()
    Input.action_press("sprint")
    await press("forward",45)
    check(a.clip=="Run" and abs(a.speed-a.tuning.base_value("Run","speed"))<.03,"sprint")
    Input.action_press("forward")
    await press("flip_forward")
    await tick(88)
    check("FrontFlip" in flags and a.is_on_floor(),"running into flip")
    check(max_offset<.025,"top wrist target")
    var row=[h,arm,a.fit.arm_span(),a.fit.span,max_palm*1000,max_wall*1000,max_offset*1000]
    results.append(row)
    print("BODY ",row)

func run():
    quick=OS.get_cmdline_user_args().has("--quick")
    scene=load("res://Playground.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Character")
    for h in ([1.2,1.8] if quick else [1.20,1.35,1.50,1.65,1.80]):
        for r in ([.90,1.10] if quick else [.9,1.,1.1]):
            await body_run(h,r)
    release_input()
    await place()
    a.set_dimensions(1.68,1.0)
    await features()
    print("CONTACT samples ",sampled," wall+vault ",physical_count)
    print("TESTED ",nchecks," FAILURES ",failures.size()," ",failures.slice(0,12))
    print("SEEN ",seen.size()," ",seen.keys())
    var file=FileAccess.open("user://dimensions.csv",FileAccess.WRITE)
    file.store_csv_line(["height_m","reach_factor","arm_m","ledge_m","cartwheel_mm","cling_mm","top_mm"])
    for row in results:
        var vals=PackedStringArray()
        for v in row: vals.append(str(v))
        file.store_csv_line(vals)
    file.close()
    quit(int(not failures.is_empty()))

func features():
    await place()
    for s in ["left","right"]:
        Input.action_press(s)
        await press("flip_back")
        Input.action_release(s)
        await tick(73)
        check("Aerial" in flags and a.is_on_floor(),"aerial "+s)
        await place()
        Input.action_press(s)
        await press("roll")
        Input.action_release(s)
        await tick(45)
        check("Dodge" in flags,"dodge "+s)
        await place()
    for i in [6,7]:
        await place(i)
        Input.action_press("forward")
        Input.action_press("sprint")
        await tick(22)
        await press("jump")
        await tick(26)
        check(a.action=="WallRun","side run")
        await press("jump")
        await tick(65)
        check("WallLeap" in flags and a.is_on_floor(),"side leap")
    await place(2)
    a.position.z=-6.9
    Input.action_press("forward")
    await tick(12)
    await press("jump")
    await tick(8)
    Input.action_press("vault")
    await tick(42)
    check("Grab" in flags and "Jump" in seen,"air to wall")
    await place(8)
    await press("flip_forward")
    await tick(76)
    check("Drop" in flags,"ledge → drop")
    await tick(70)
    check("Roll" in flags and a.is_on_floor() and a.position.y<.015,"drop → roll")
    await place()
    Input.action_press("sprint")
    Input.action_press("forward")
    await tick(40)
    await press("flip_back")
    check(not a.action,"sprint to backflip rejected")
    release_input()
    await tick(38)
    check("RunOut" in seen,"sprint stop")
    await place()
    for form in [0,1]:
        a.tuning.choice=form
        var n=a.tuning.variant("FrontFlip")
        a.tuning.put(n,"distance",2.65)
        a.tuning.put(n,"duration",1.27)
        var start=a.position
        await press("flip_forward")
        await tick(82)
        check(abs(start.z-a.position.z-2.65)<.03 and a.action==&"","distance "+str(form))
        await place()
    a.tuning.changes.clear()
