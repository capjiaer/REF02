extends "res://library/tools/terrain.gd"
# Use the normal controller in the courtyard. Approach both open ends and
# both supported sides. Never insert a hit or start the animation directly.
const OUT:=[Vector3.LEFT,Vector3.RIGHT,Vector3.BACK,Vector3.FORWARD]
var entries:=[]
var already:=0
func outside(lane:int,h:float,wall:int,delay:int,dist:=.58,mode:="stand",offset:=0.,yaw:=0.,arm:=1.):
    await place(3+lane)
    if absf(a.fit.height-h)>.001 or absf(a.fit.reach_ratio-arm)>.001:
        if not a.set_dimensions(h,arm):failures.append("fit")
    var face:Vector3=OUT[wall]
    var side:=face.cross(Vector3.UP)
    var dir:Vector3=-face.rotated(Vector3.UP,yaw)
    var center:=Vector3(5.+4.5*lane,.001,4.5)
    var lip:=center+face*(1.66 if wall<2 else 1.2)
    var top:=1.42 if lane==0 else .87
    var control:="forward"
    if mode in ["right","left"]:
        control=mode
        dir=dir.rotated(Vector3.UP,PI*.5 if mode=="right" else -PI*.5)
    a.position=lip+side*offset+face*dist
    a.orbit.rotation.y=atan2(-dir.x,-dir.z)
    a.model.rotation.y=a.orbit.rotation.y+PI
    await tick(7)
    var start:Vector3=a.position
    if mode in ["walk","run","left","right"]:
        Input.action_press(control)
        if mode=="run":Input.action_press("sprint")
        await tick(6)
    if delay>0:
        await tap("jump")
        await tick(delay-2)
    var pos:Vector3=a.position
    var at_air:bool=not a.is_on_floor()
    var btn:="vault" if mode!="flip" else "flip_forward"
    Input.action_press(btn)
    await tick()
    Input.action_release(btn)
    var hit:=""
    var count:=0
    var options:=""
    var wrist:=0.
    var max_stride:=0.
    var prev:Vector3=a.position
    var root_contact:=Vector3.ZERO
    var air_join:=false
    for i in 128:
        if a.chooser.visible:
            options=a.decision_options
            a.chooser.choose(0)
        await tick()
        if a._on_surface(a.action) or a.action=="FrontFlip":
            if hit!=a.action:
                count+=1
                hit=a.action
                root_contact=a.position
                air_join=a.terrain.entering_from_air
                Input.action_release(control)
                Input.action_release("sprint")
            for j in 2:
                if a.fit.weights[j]>.985:wrist=maxf(wrist,a.fit.errors[j])
            max_stride=maxf(max_stride,a.position.distance_to(prev))
        prev=a.position
        if i>3 and a.is_on_floor() and a.action=="":break
    Input.action_release(control)
    Input.action_release("sprint")
    await tick(5)
    var d:float=(lip-a.position).dot(face)
    var ok:bool=a.is_on_floor() and absf(a.position.y-top)<.022 and d>.13
    # A running jump sometimes lands on the low lane before the tap.
    var landed:bool=not at_air and absf(pos.y-top)<.02 and delay>0 and count==0
    if landed:already+=1
    var applied:bool=(count==1 and (delay<=0 or air_join)) or landed
    var row:=[lane+4,h,wall,mode,delay,dist,offset,yaw,arm,hit,snappedf(a.position.y,.001),snappedf(d,.002),snappedf(wrist*1000.,.01),snappedf(max_stride,.001),air_join,landed,ok]
    entries.append(row)
    expect(applied and ok and wrist<.008,str(row))
    if not ok or not applied:print("start ",start," tap ",pos," air ",at_air," contact ",root_contact," end ",a.position," ",a._notice," ",options)

func stations():
    await place()
    a.set_dimensions(1.35,1.)
    for button in [KEY_F4,KEY_F5]:
        var goal:float=1.42 if button==KEY_F4 else .87
        for mode in ["e","jump","through","late"]:
            await keytap(button)
            await tick(12)
            visits={}
            var pos:Vector3=a.position
            var target:=Vector3.RIGHT if button==KEY_F4 else Vector3.LEFT
            if mode in ["through","late"]:
                Input.action_press("forward")
                Input.action_press("sprint")
                await tick(6)
            if mode!="e":
                await tap("jump")
                await tick(26 if mode=="late" else 10)
            var tap_at:Vector3=a.position
            Input.action_press("vault")
            await tick()
            Input.action_release("vault")
            var peak:=0.
            var ticks:=0
            var top:=false
            while ticks<176:
                if a.chooser.visible:a.chooser.choose(0)
                await tick()
                ticks+=1
                peak=maxf(peak,a.position.y)
                if a.is_on_floor() and absf(a.position.y-goal)<.02:top=true
                if top and (mode not in ["through","late"] or (a.position-pos).dot(target)>4.58):break
            Input.action_release("forward")
            Input.action_release("sprint")
            await tick(4)
            print("ENTER ",a._marked_place," ",mode," START ",pos," TAP ",tap_at," ",visits.keys()," END ",a.position," TOP ",top," REASON ",a._notice)
            var crossed:bool=(a.position-pos).dot(target)>4.14 if mode in ["through","late"] else true
            expect(top and crossed,"deck "+mode)
            if button==KEY_F5 and mode=="late":expect("已经落在" in a._notice,"late tap on roof")
            await keytap(KEY_0)
            await tick(6)
            expect(a.position.distance_to(pos)<.02,"reset")

func negatives():
    for idx in [15,16]:
        await place(idx)
        var hit:Dictionary=a.terrain.forward_hit(a,-a.orbit.transform.basis.z)
        expect(not hit.is_empty(),"outer wall identified")
        if hit.is_empty():continue
        var roof:StaticBody3D=hit.collider
        roof.add_to_group("no_traversal")
        await tap("jump")
        await tick(5)
        await tap("vault")
        await tick(88)
        expect(a.position.y<.01 and visits.keys()==[""] and not a.chooser.visible,"forbidden roof "+str(idx))
        roof.remove_from_group("no_traversal")
    await place(15)
    var extra:=Vector3(4.14,2.,4.5)
    var block=obstacle("RoofBlocked",extra,Vector3(1.39,1.1,2.4))
    block.add_to_group("no_traversal")
    await tick(3)
    await tap("jump")
    await tick(8)
    await tap("vault")
    await tick(93)
    expect(a.is_on_floor() and a.position.y<.02 and visits.keys()==[""],"unrelated collider stays solid")
    block.free()
    for lane in 2:
        await place(3+lane)
        await tap("crouch" if lane==0 else "prone")
        await tick(53)
        a.position.z=4.5
        await tick(4)
        visits.clear()
        await tap("vault")
        await tick(35)
        expect(a.stance!=0 and a.position.y<.01 and visits.keys()==[""],"no roof grab from inside "+str(lane))

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var quick:=OS.get_cmdline_user_args().has("--quick")
    for lane in 2:
        for wall in 4:
            var margin:=1.2 if wall<2 else 1.66
            for mode in ["run","walk","stand"]:
                for delay in ([12] if quick else [4,16,28]):
                    await outside(lane,1.35,wall,delay,.82 if mode!="stand" else .217,mode)
            for sign_j in [-1.,1.]:
                await outside(lane,1.35,wall,12,.55,"stand",sign_j*(margin-.045))
                await outside(lane,1.35,wall,12,.65,"stand",sign_j*(margin-.38),sign_j*.36)
            for lateral in ["left","right"]:await outside(lane,1.35,wall,8,.66,lateral)
            if lane==1:await outside(lane,1.35,wall,0,.55,"flip")
        await outside(lane,1.35,2,8,2.3,"run")
        await outside(lane,1.35,2,10,2.3,"walk")
    if not quick:
        for h in [1.2,1.35,1.5,1.65,1.68,1.8]:
            for lane in 2:
                for wall in [0,2]:
                    for delay in [0,4,12,20,29]:
                        await outside(lane,h,wall,delay,.22 if h<=1.35 else .30)
                    for off in [-1.,1.]:
                        await outside(lane,h,wall,11,.48,"walk",off*(1.14 if wall==0 else 1.60))
                    var dist:=.75 if wall==0 and lane==1 else 1.42
                    await outside(lane,h,wall,13,dist,"run")
                    for arm in [.9,1.1]:
                        await outside(lane,h,wall,10,.72,"stand",0.,0.,arm)
    await stations()
    await negatives()
    var path:=OS.get_environment("REF02_OUTER_CSV")
    if path!="":
        var out:=FileAccess.open(path,FileAccess.WRITE)
        out.store_csv_line(["lane","height_m","edge_0L_1R_2Near_3Far","approach","input_tick","distance_m","offset_m","yaw_rad","arm","motion","landing_y_m","depth_m","wrist_mm","largest_tick_m","air_entry","already_landed","landed_on_deck"])
        for row in entries:out.store_csv_line(PackedStringArray(row))
        out.close()
    print("OUTER ",n," CHECKS ",entries.size()," PATHS ",already," ALREADY LANDED FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
