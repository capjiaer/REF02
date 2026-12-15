extends "res://library/tools/sneak_roll.gd"
class Observe extends "res://library/tools/skin_probe.gd":

    var bot:=INF
    var up_part:=""
    var low_part:=""
    func _process_modification_with_delta(_dt:float):
        if not sampling:return
        var sk:=get_skeleton()
        update_transforms()
        for i in verts.size():
            var p:=vertex(i)
            if p.y>high:
                up_part=sk.get_bone_name(bones[indices[i*4]])+" "+str(samples)
                high=p.y
            if p.y<bot:
                low_part=sk.get_bone_name(bones[indices[i*4]])+" "+str(samples)
                bot=p.y

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var monitor:=Observe.new()
    monitor.bind(a)
    for params in [[1.68,1.],[1.8,1.],[1.68,1.75],[1.68,.5],[1.20,1.]]:
        var h:float=params[0]
        await reset_pose(h,true)
        a.tuning.put("SneakRoll","rate",params[1])
        Input.action_press("forward")
        await tick(10)
        monitor.high=0.
        monitor.bot=INF
        monitor.samples=0
        monitor.sampling=true
        await tap("roll")
        var iter:=0
        while a.action=="SneakRoll" and iter<130:
            await tick()
            iter+=1
        await tick(10)
        monitor.sampling=false
        Input.action_release("forward")
        print("ROLL MESH ",params," SAMPLES ",monitor.samples," TOP ",monitor.high," ",monitor.up_part," BOT ",monitor.bot," ",monitor.low_part," END ",a.position," ",a.clip)
        expect(monitor.samples>20 and monitor.bot>-.002 and monitor.high<=1.22 and a.clip=="CrouchWalk" and visits.has("SneakRoll") and not a.sneak_roll.interrupted,"crouch mesh "+str(params))
    print("SNEAK SKIN ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
