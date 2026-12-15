extends "res://library/tools/clearance_skin.gd"
# Repeat the checked static fence geometry with the character facing away.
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
        for lane in [0,1,2]:
            if lane==2 and h<1.35:continue
            for gap in ([.26,.89] if quick_test else [.255*h/1.68+.002,.58*h/1.68,.89,1.27,1.58]):
                await place(1)
                if absf(a.fit.height-h)>.0001:a.set_dimensions(h,1.)
                a.position=Vector3(LANES[lane],.001,gap-.68)
                a.orbit.rotation.y=PI
                a.model.rotation.y=0
                await tick(6)
                monitor.high=.55+.25*lane
                monitor.minimum=INF
                monitor.samples=0
                monitor.sampling=true
                await tap("flip_back")
                await tick(84)
                monitor.sampling=false
                var item:=[h,monitor.high,gap,monitor.minimum,monitor.worst_frame,monitor.worst_bone,monitor.samples,a.position,a._notice]
                history.append(item.slice(0,7))
                expect(monitor.samples>35 and monitor.minimum>=0. and visits.has("BackFlip") and not a.flight.interrupted and a.position.z< -1.32 and a.is_on_floor(),str(item))
                count+=monitor.samples
                worst=minf(worst,monitor.minimum)
    var path:=OS.get_environment("REF02_BACK_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","wall_m","gap_m","min_gap_m","worst_frame","nearest_bone","samples"])
        for row in history:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("BACK SKIN ",n," CASES ",count," SAMPLES MIN ",worst," FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
