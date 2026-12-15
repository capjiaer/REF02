extends "res://library/tools/obstacles.gd"
# Both signs of the slope, its two joins, and real staircase starts. Measure
# support at the destination, including the capsule offset on sloping ground.
var rows:=[]
const MODES:={"F_A":"flip_forward","F_B":"flip_forward","G":"flip_back","X":"roll"}
const ACTIONS:={"F_A":"FrontFlip","F_B":"FrontFlip","G":"BackFlip","X":"Roll"}

func ramp_y(z:float) -> float:
    return clampf((-z-1.5)*.32,0.,1.6)

func perform(mode:String,label:String,dir:Vector3,target_y:float,allow:=true):
    a.tuning.choice=int(mode=="F_B")
    var start:Vector3=a.position
    visits={}
    await tap(MODES[mode])
    Input.action_release("back")
    await tick(85)
    var seen:bool=visits.has(ACTIONS[mode])
    var travel:float=(a.position-start).dot(dir)
    var expected_y:=ramp_y(a.position.z) if target_y<0. else target_y
    var okay:bool=a.is_on_floor() and a.action=="" and absf(a.position.y-expected_y)<.027
    if allow:
        okay=okay and seen and travel>.40 and not visits.has("Drop") and (mode=="X" or not a.flight.interrupted)
    else:
        okay=okay and not seen and travel<.07
    var note:=str([label,mode,a.fit.height,start,a.position,a._notice])
    expect(okay,note)
    rows.append([label,mode,a.fit.height,start.x,start.y,start.z,a.position.x,a.position.y,a.position.z,travel,expected_y,allow,seen,okay])

func incline(z:float,up:bool,mode:String):
    await place(5)
    a.position=Vector3(7.,ramp_y(z)+.034,z)
    a.orbit.rotation.y=0. if up!=(mode=="G") else PI
    a.model.rotation.y=a.orbit.rotation.y+PI
    await tick(8)
    await perform(mode,"up" if up else "down",Vector3.FORWARD if up else Vector3.BACK,-1.)

func stair(h:float,station:int,mode:String,retreat:=false):
    await place(station)
    if absf(a.fit.height-h)>.0001:expect(a.set_dimensions(h,1.),"fit")
    if station==9:a.position.x=14.95+.255*h/1.68+.007
    await tick(6)
    if retreat:
        Input.action_press("back")
        await tick(6)
    var allow:=mode!="X" or station!=13 or h>=1.65
    var top:=.42 if station!=13 else (1.20 if allow else .60)
    var label:="F%d" % (station-3)
    await perform(mode,label+(" S" if retreat else ""),Vector3.RIGHT if station==13 else Vector3.LEFT,top,allow)

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var quick:=OS.get_cmdline_user_args().has("--quick")
    for up in [true,false]:
        for z in ([-1.5,-4.,-6.45] if quick else [0.,-1.30,-1.5,-1.7,-2.5,-4.,-5.1,-5.85,-6.45,-7.5]):
            for mode in ["F_A","F_B","G"]:await incline(z,up,mode)
    for h in ([1.35,1.68] if quick else [1.2,1.35,1.50,1.65,1.68,1.8]):
        for point in [9,13]:
            for mode in ["F_A","F_B","X"]:await stair(h,point,mode)
        for retreat in [false,true]:await stair(h,12,"G",retreat)
    var path:=OS.get_environment("REF02_GRADE_CSV")
    if path!="":
        var output:=FileAccess.open(path,FileAccess.WRITE)
        output.store_csv_line(["station","action","height_m","x0","y0","z0","x1","y1","z1","advance_m","expected_ground_m","allowed","started","passed"])
        for row in rows:output.store_csv_line(PackedStringArray(row))
        output.close()
    print("GRADES ",rows.size()," CASES ",n," CHECKS FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
