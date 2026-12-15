extends "res://library/tools/clearance.gd"
class Observe extends "res://library/tools/skin_probe.gd":
    var minimum:=INF
    var worst_bone:=""
    var worst_frame:=0.
    func _process_modification_with_delta(_dt:float):
        if not sampling or host.action not in ["FrontFlip","BackFlip"] or host._clock/host._duration>.78:return
        var sk:=get_skeleton()
        update_transforms()
        var dist:=INF
        var id:=-1
        for i in verts.size():
            var p:=vertex(i)
            var near:=maxf(absf(p.z+1.)-.32,p.y-high)
            if near<dist:
                id=indices[i*4]
                dist=near
        if dist<minimum:
            minimum=dist
            worst_frame=36.*host._clock/host._duration
            worst_bone=sk.get_bone_name(bones[id])

# Optional regression: skin the main body mesh after the animation and
# IK modifiers. The lanes are axis-aligned; use a signed L-infinity gap to
# the wall section, i.e. negative means an actual vertex inside the box.
# This is intentionally a test-only CPU calculation.
func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var monitor:=Observe.new()
    monitor.bind(a)
    var quick_test:=OS.get_cmdline_user_args().has("--quick")
    var heights:=[1.68] if quick_test else [1.20,1.35,1.50,1.65,1.68,1.80]
    var history:=[]
    var worst:=INF
    var count:=0
    for h in heights:
        var lanes:=[0,1,2] if h==1.68 else [2 if h>=1.35 else 1]
        for lane in lanes:
            for form in 2:
                for mode in ["Idle","Run"]:
                    var distances:=[.255*h/1.68+.002,.78*h/1.68,1.3,2.38]
                    if quick_test:distances=[.258,1.3]
                    for gap in distances:
                        monitor.high=.55+.25*lane
                        monitor.minimum=INF
                        monitor.samples=0
                        monitor.sampling=true
                        await trial(h,form,lane,gap,mode)
                        monitor.sampling=false
                        worst=minf(worst,monitor.minimum)
                        count+=monitor.samples
                        var item:=[h,a.tuning.variant("FrontFlip"),monitor.high,mode,gap,monitor.minimum,monitor.worst_frame,monitor.worst_bone,monitor.samples]
                        expect(monitor.samples>35 and monitor.minimum>=0.,"skin "+str(item))
                        history.append(item)
    var path:=OS.get_environment("REF02_SKIN_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","variant","wall_m","gait","gap_m","min_separation_m","phase_0_to_36","nearest_bone","samples"])
        for row in history:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("BODY SKIN ",history.size()," CASES ",count," SAMPLES ",monitor.verts.size()," VERTS MIN ",worst," FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
