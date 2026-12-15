extends "res://library/tools/obstacles.gd"
# Sample the skinned body after all runtime modifiers. World Y is the floor
# for the flat jump. For a mount, the signed distance to the outer lip
# should stay positive even as the collider itself moves through that lip.
class Measure extends "res://library/tools/skin_probe.gd":
    var deck:=false
    var lip:=0.
    var facing:=1.
    var minimum:=INF
    var excess:=0.
    var outside:=[]
    var largest:=0.
    var total:=0.
    var previous:=0.
    var reverse:=0.
    var seen:=false

    func reset(station:int):
        deck=station>0
        lip=3.34 if station==15 else 11.16
        facing=1. if station==15 else -1.
        high=1.42 if station==15 else .87
        samples=0
        minimum=INF
        largest=0.
        total=0.
        reverse=0.
        excess=0.
        outside.clear()
        seen=false
        sampling=true

    func _process_modification_with_delta(_dt:float):
        if not sampling:return
        if deck:
            if not host._on_surface(host.action):return
            update_transforms()
            for i in verts.size():
                var p:=vertex(i)
                minimum=minf(minimum,maxf((lip-p.x)*facing,p.y-high))
            return
        if not host.jump_flip.active:return
        update_transforms()
        var sk:=get_skeleton()
        var v:=sk.get_bone_global_pose(sk.find_bone("Head")).origin-sk.get_bone_global_pose(host.fit.pelvis).origin
        var pitch:=atan2(v.z,v.y)
        if not seen:previous=host.jump_flip.initial_angle
        seen=true
        var step:=rad_to_deg(angle_difference(previous,pitch))
        total+=step
        reverse=maxf(reverse,step if host.jump_flip.backward else -step)
        largest=maxf(largest,absf(step))
        previous=pitch
        var bands:Array=host.links.air_flips[host.jump_flip.key].sweep
        var band:=mini(bands.size()-1,floori(host.jump_flip.elapsed/host.jump_flip.turn_time*bands.size()))
        var b:Array=bands[band]
        var low:=Vector3(INF,INF,INF)
        var upper:=-low
        for i in verts.size():
            var p:=vertex(i)
            minimum=minf(minimum,p.y)
            low=low.min(p)
            upper=upper.max(p)
        low=(low-host.position)/host.fit.factor
        upper=(upper-host.position)/host.fit.factor
        var error:=maxf(maxf(upper.z-b[0],-low.z-b[1]),maxf(b[2]-low.y,upper.y-b[3]))
        error=maxf(error,maxf(upper.x,-low.x)-b[4])
        if error>excess:
            excess=error
            outside=[band,low,upper]

var measure:Measure
var rows:=[]
var quick:=false
var closest:=INF
var fastest:=0.
var frames:=0

func record(h:float,station:int,delay:int,kind:String,run_up:bool):
    measure.sampling=false
    var ok:bool=measure.samples>12 and measure.minimum>=-.001 and a.is_on_floor()
    if station==0:
        var degrees:float=-measure.total if kind=="G" else measure.total
        ok=ok and degrees>300. and degrees<380. and measure.largest<21. and measure.reverse<.5 and measure.excess<.001
    else:ok=ok and absf(a.position.y-measure.high)<.02
    var row:=[h,station,delay,kind,run_up,measure.samples,measure.minimum*1000.,measure.total,measure.largest,measure.excess*1000.,a.fit.reach_ratio,measure.reverse]
    rows.append(row)
    closest=minf(closest,measure.minimum)
    fastest=maxf(fastest,measure.largest)
    frames+=measure.samples
    expect(ok,str(row)+" "+str(measure.outside))

func deck(h:float,station:int,delay:int,arm:=1.):
    await place(station)
    if absf(a.fit.height-h)>.001 or absf(a.fit.reach_ratio-arm)>.001:a.set_dimensions(h,arm)
    if arm!=1. and station==15:a.position.x=3.34-.72
    await tick(5)
    if delay>0:
        await tap("jump")
        await tick(delay-2)
    measure.reset(station)
    await tap("vault")
    if a.chooser.visible:a.chooser.choose(0)
    var kind:String=a.action
    for i in 105:
        await tick()
        if i>4 and not a._on_surface(a.action) and a.is_on_floor():break
    record(h,station,delay,kind,false)

func turn(h:float,variant:int,delay:int,run_up:bool):
    await place()
    if absf(a.fit.height-h)>.001 or absf(a.fit.reach_ratio-1.)>.001:a.set_dimensions(h,1.)
    a.tuning.choice=variant%2
    if run_up:
        Input.action_press("forward")
        Input.action_press("sprint")
    await tick(25)
    measure.reset(0)
    await tap("jump")
    await tick(delay-2)
    await tap("flip_back" if variant==2 else "flip_forward")
    for i in 70:
        await tick()
        if i>4 and a.is_on_floor():break
    Input.action_release("forward")
    Input.action_release("sprint")
    record(h,0,delay,["A","B","G"][variant],run_up)

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    measure=Measure.new()
    measure.bind(a)
    quick=OS.get_cmdline_user_args().has("--quick")
    for h in ([1.35] if quick else [1.2,1.35,1.5,1.65,1.68,1.8]):
        for station in [15,16]:
            for delay in ([0,6,12] if quick else [0,3,6,9,12,20,28]):await deck(h,station,delay)
            for arm in [.9,1.1]:await deck(h,station,10,arm)
        for f in 3:
            for delay in ([7] if quick else [2,7,12]):
                for run_up in [false,true]:await turn(h,f,delay,run_up)
    var path:=OS.get_environment("REF02_JUMP_SKIN_CSV")
    if path!="":
        var out:=FileAccess.open(path,FileAccess.WRITE)
        out.store_csv_line(["height_m","station_0Flat_15High_16Low","input_tick","motion","running","skin_frames","min_clearance_mm","turn_deg","peak_deg_per_tick","outside_sweep_mm","arm_ratio","reverse_deg"])
        for row in rows:out.store_csv_line(PackedStringArray(row))
        out.close()
    print("JUMP SKIN ",n," CHECKS ",frames," FRAMES nearest ",closest," fastest ",fastest," FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
