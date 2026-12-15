extends "res://library/tools/obstacles.gd"
# Real input, continuous physics, both sides of the new branch.
var rows:=[]
var quick:=false
const GAPS:=[.258,.50,1.,1.4,1.8,2.38]
const LANES:=[-5.5,-9.2,-12.9]
func setup_case(height:float,form:int,x:float,gap:float,mode:String,rate:float) -> void:
    await place(1)
    if absf(a.fit.height-height)>.0001:expect(a.set_dimensions(height,1.),"change height")
    a.tuning.changes.clear()
    a.tuning.choice=form
    a.tuning.put(a.tuning.variant("FrontFlip"),"rate",rate)
    a.jog_enabled=mode=="Jog"
    a.use_momentum=true
    a.use_matching=true
    a.position.x=x
    a.position.z=gap-.68+(3.7 if mode!="Idle" else 0.)
    await tick(4)
    if mode!="Idle":
        Input.action_press("forward")
        if mode=="Run":Input.action_press("sprint")
        var safety:=0
        while a.position.z>gap-.68+.002 and safety<122:
            await tick()
            safety+=1
    visits={}

func trial(height:float,form:int,lane:int,gap:float,mode:String,rate:=1.) -> void:
    var wall:=.55+.25*lane
    await setup_case(height,form,LANES[lane],gap,mode,rate)
    var requested:float=a.position.z+.68
    var key:String=a.tuning.variant("FrontFlip")
    var id:=str([height,key,wall,gap,mode,rate])
    await tap("flip_forward")
    var guard:=0
    while a.action!="FrontFlip" and guard<22:
        guard+=1
        await tick()
    var started:bool=a.action=="FrontFlip" and a.clip==key and a.flight.hurdle.active
    expect(started,"start "+id)
    if not started:return
    var peak:=0.
    var low:=INF
    var airborne:=false
    var floor_pos:=INF
    var duration:=0
    var start_gap:float=a.flight.hurdle.front
    var took_run:bool=a.flight.stride.active
    var landed_gait:=""
    var blocked:=false
    while duration<185:
        duration+=1
        await tick()
        var p:Vector3=a.position
        peak=maxf(peak,p.y)
        if p.y>.10:airborne=true
        if a.is_on_wall() or a.is_on_ceiling() or a.flight.interrupted:blocked=true
        if p.z<-.68 and p.z> -1.32:low=minf(low,p.y-wall)
        if airborne and a.is_on_floor() and not is_finite(floor_pos):
            floor_pos=p.z
            landed_gait=a.clip
        if airborne and a.action=="":break
    expect(airborne and low>0 and is_finite(low) and not blocked and not visits.has("Drop") and not visits.has("Vault"),"cross "+id)
    expect(floor_pos< -1.32-a.collider.shape.radius and a.is_on_floor() and a.action=="","land "+id)
    if took_run:expect(landed_gait==mode,"resume "+id)
    rows.append([height,key,wall,mode,rate,requested,start_gap,peak,low,-1.32-floor_pos,landed_gait])

func bad_routes() -> void:
    await setup_case(1.68,0,-9.2,1.2,"Idle",1.)
    var ceiling=obstacle("Overhead",Vector3(-9.2,2.03,-1.),Vector3(4.,.21,1.6))
    await tick(3)
    await tap("flip_forward")
    expect(not visits.has("FrontFlip") and a.flight.hurdle.attempted and not a.flight.active,"blocked above fence")
    ceiling.free()
    await setup_case(1.68,0,-9.2,1.2,"Idle",1.)
    var blocked=obstacle("NoLanding",Vector3(-9.2,1.8,-2.15),Vector3(4.,3.6,1.45))
    await tick(3)
    await tap("flip_forward")
    expect(not visits.has("FrontFlip") and not a.flight.active,"no landing behind fence")
    blocked.free()
    await setup_case(1.68,0,-9.2,1.2,"Idle",1.)
    await tap("flip_forward")
    await tick(19)
    var late=obstacle("Late",Vector3(-9.2,1.95,-1.25),Vector3(4.,3.9,.24))
    await tick(61)
    expect(a.flight.interrupted and visits.has("Drop") and a.position.z> -1.13,"late wall blocks crossing")
    late.free()
    await setup_case(1.68,0,-9.2,.95,"Idle",1.)
    await tap("vault")
    if a.chooser.visible:a.chooser.choose(a.chooser.options.find_custom(func(r):return r.kind==&"Vault"))
    await tick(65)
    expect(visits.has("Vault") and not visits.has("FrontFlip") and a.position.z< -1.32,"E is still a vault")
    await setup_case(1.20,0,-12.9,1.1,"Idle",1.)
    await tap("flip_forward")
    expect(not visits.has("FrontFlip") and not a.flight.active,"height limit for small body")
    await setup_case(1.68,0,-9.2,1.15,"Idle",1.)
    a.tuning.put("FrontFlip","distance",.35)
    await tap("flip_forward")
    expect(a.action=="FrontFlip" and not a.flight.hurdle.active and a.flight.distance<.36,"respect short distance override")
    await setup_case(1.68,0,-9.2,.35,"Idle",1.)
    Input.action_press("forward")
    await tick(21)
    await tap("flip_forward")
    await tick(85)
    expect(visits.has("FrontFlip") and a.is_on_floor() and a.position.z< -1.62 and not a.flight.interrupted,"F while holding against wall")

func extra_routes() -> void:
    # These are plain static collision boxes without the trial course tags.
    await place()
    var rail=obstacle("Diagonal",Vector3(0.,.36,4.85),Vector3(3.3,.72,.48))
    rail.rotation.y=deg_to_rad(23.)
    await tick(3)
    await tap("flip_forward")
    expect(a.flight.hurdle.active and a.flight.hurdle.back-a.flight.hurdle.front>.54,"diagonal wall measured across body width")
    await tick(81)
    expect(not a.flight.interrupted and a.is_on_floor() and a.position.z<4.18,"diagonal landing")
    rail.free()
    await place()
    var broad=obstacle("Broad",Vector3(0.,.4,4.70),Vector3(4.,.8,2.80))
    await tick(4)
    await tap("flip_forward")
    await tick(85)
    expect(visits.has("FrontFlip") and a.flight.hurdle.raised and absf(a.position.y-.80)<.015 and a.is_on_floor(),"land on top of a wide platform")
    broad.free()
    await place()
    a.position.z=-18.95
    var end_rail=obstacle("Edge",Vector3(0.,.33,-19.83),Vector3(3.,.66,.4))
    await tick(3)
    await tap("flip_forward")
    expect(not visits.has("FrontFlip") and not a.flight.active,"landing outside arena")
    end_rail.free()
    await setup_case(1.68,1,-9.2,.94,"Run",1.)
    # Input.action_press at physics_frame can become just_pressed on the next
    # physics tick. Allow that tick of locomotion, but no extra footfall wait.
    var d:float=a.position.z+.68
    var one_tick:float=a.speed/Engine.physics_ticks_per_second
    await tap("flip_forward")
    expect(a.action=="FrontFlip" and a.flight.hurdle.active and a.flight.stride.active and a.flight.hurdle.front>=d-one_tick-.001,"close sprint responds before hitting fence")
    Input.action_release("forward")
    Input.action_release("sprint")
    await tick(84)
    expect(a.is_on_floor() and not a.flight.interrupted and a.clip=="Idle" and a.position.z< -1.6,"release over fence to stop")
    await place()
    a.tuning.choice=0
    await tap("flip_forward")
    expect(not a.flight.hurdle.active and absf(a.flight.distance-2.)<.001 and absf(a.flight.height-.90)<.001,"flat ground keeps original tuning")

func run():
    quick=OS.get_cmdline_user_args().has("--quick")
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    for lane in 3:
        for form in 2:
            for mode in (["Idle","Run"] if quick else ["Idle","Jog","Run"]):
                for gap in ([.5,2.38] if quick else GAPS):
                    await trial(1.68,form,lane,gap,mode)
    if not quick:
        for height in [1.20,1.35,1.50,1.65,1.80]:
            for form in 2:
                await trial(height,form,1,1.2,"Idle")
                await trial(height,form,1,1.8,"Run")
        for form in 2:
            for rate in [.5,1.75]:
                await trial(1.68,form,1,1.2,"Run",rate)
    await bad_routes()
    await extra_routes()
    var path:=OS.get_environment("REF02_CLEARANCE_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","variant","wall_m","gait","rate","request_gap_m","start_gap_m","peak_m","axis_clearance_m","beyond_m","contact_clip"])
        for row in rows:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("CLEARANCE ",rows.size()," CASES ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
