extends "res://library/tools/handoff.gd"
# Use the same one-based source frames as the reference handoff tests.
func run():
    var world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var file=FileAccess.open("user://handoff_heights.csv",FileAccess.WRITE)
    file.store_csv_line(["height_m","from","form","request","match","wait_ticks","asset","exit","entry","side","max_raw_mm","max_lock_mm","samples","dz"])
    for h in [1.2,1.35,1.5,1.65,1.8]:
        for k in a.BINDINGS:Input.action_release(k)
        a.reset_player()
        await tick(8)
        if not a.set_dimensions(h,1.):bad.append(["height",h])
        await tick(4)
        rows.clear()
        peak_latency=0
        peak_lock=0.
        for test in [["Run",0,20],["Run",1,20],["Jog",0,24],["Jog",1,24],["Back",0,40],["Walk",0,40],["Walk",1,40]]:
            for frame in range(test[2]):
                await trial(test[0],test[1],frame,true)
        var support=0
        for row in rows:
            if row[8] in ["L","R"] and row[11]>0:support+=1
            var vals:=PackedStringArray([str(h)])
            for v in row:vals.append(str(v))
            file.store_csv_line(vals)
        print("HEIGHT ",h," cases ",rows.size()," support ",support," peak_mm ",peak_lock*1000," ticks ",peak_latency)
        file.flush()
        if support!=208 or peak_latency>15 or peak_lock>.022:bad.append([h,support,peak_latency,peak_lock])
    file.close()
    print("HEIGHTS ",firings," locked ",locked," FAILURES ",bad.size()," ",bad.slice(0,8))
    quit(int(not bad.is_empty()))
