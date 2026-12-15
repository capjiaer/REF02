extends "res://library/tools/obstacles.gd"
# Change wall height at a fixed depth per action. Verify the last passing whole
# centimetre and the very next one using gameplay input and real collisions.
var results:=[]
func sample(h:float,reach:float,what:String,cm:int,expected:bool):
    await place(0)
    if absf(a.fit.height-h)>.0001 or absf(a.fit.reach_ratio-reach)>.0001:
        expect(a.set_dimensions(h,reach),"height and reach")
    a.tuning.changes.clear()
    a.tuning.choice=1 if what=="F_B" else 0
    var m:=cm/100.
    var deep:bool=what in ["LedgeUp","ReachUp","Roll"]
    if what=="BackFlip":
        a.orbit.rotation.y=PI
        a.model.rotation.y=0.
    var bounds:=Vector3(3.1,m,2.4 if deep else .64)
    var wall=obstacle("MeasuredFence",Vector3(0.,m*.5,5.5-bounds.z*.5),bounds)
    await tick(5)
    var y:float=a.position.y
    visits={}
    var flip:=what in ["F_A","F_B"]
    var input_key:String={"BackFlip":"flip_back","Roll":"roll"}.get(what,"flip_forward" if flip else "vault")
    await tap(input_key)
    if a.chooser.visible:
        var route:int=a.chooser.options.find_custom(func(r):return r.kind==what and (what!="StepUp" or r.across))
        a.chooser.choose(route)
        await tick(3)
    var started:bool=a.action==("FrontFlip" if flip else what)
    var hint:String=a.hint
    if started:await tick(92)
    else:await tick(4)
    var landed:bool=absf(a.position.y-m)<.023 if deep else a.position.z<4.86-a.collider.shape.radius
    var passed:bool=started and a.is_on_floor() and landed and a.action=="" and not visits.has("Drop")
    var id:=str([h,reach,what,cm,"start_y",snappedf(y,.00001),"started",started,"passed",passed,hint])
    expect(passed if expected else not started,"boundary "+id)
    results.append([h,reach,what,cm,started,passed,y])
    wall.free()

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var quick:=OS.get_cmdline_user_args().has("--quick")
    for height in [1.20,1.35,1.50,1.65,1.68,1.80]:
        for reach in ([1.] if quick else [.9,1.,1.1]):
            await place(0)
            if absf(a.fit.height-height)>.0001 or absf(a.fit.reach_ratio-reach)>.0001:expect(a.set_dimensions(height,reach),"height and reach")
            a.tuning.changes.clear()
            for what in ["F_A","F_B","BackFlip","Roll","Vault","StepUp","LedgeUp","ReachUp"]:
                var action_key:StringName={"F_A":"FrontFlip","F_B":"FrontFlipB"}.get(what,what)
                var limit:=floori(100.*a.tuning.base_value(action_key,"max_wall")+.00001)
                await sample(height,reach,what,limit,true)
                await sample(height,reach,what,limit+1,false)
    var path:=OS.get_environment("REF02_LIMIT_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["height_m","arm_ratio","input","wall_cm","started","landed_beyond","floor_y"])
        for row in results:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("LIMITS ",results.size()," CASES ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
