extends "res://library/tools/terrain.gd"
# Replay identical physical inputs with and without airborne F or G. The
# controller must not add a second impulse or delay the first ground hit.
var samples:=[]
var biggest:=0.
var max_peak:=0.
var max_tick:=0

func fly(h:float,mode:String,form:int,delay:int) -> Dictionary:
    await place()
    if absf(a.fit.height-h)>.001:a.set_dimensions(h,1.)
    a.tuning.choice=1 if form==1 else 0
    var button:="flip_back" if form==2 else "flip_forward"
    var motion:="forward" if mode in ["walk","sprint"] else mode
    await tick(5)
    if mode!="idle":
        Input.action_press(motion)
        if mode=="sprint":Input.action_press("sprint")
        await tick(25)
    var start:Vector3=a.position
    var peak:=0.
    var took:=false
    var entry:=-1
    var steps:=0
    var prev:=0.
    var kick:=false
    var name_id:=""
    var running:=false
    var feel:=""
    for i in 95:
        if i==0:Input.action_press("jump")
        if i==2:Input.action_release("jump")
        if form>=0 and i==delay:Input.action_press(button)
        if i==delay+1:Input.action_release(button)
        await tick()
        if a.velocity.y>.01 and took and a.velocity.y>prev+.001:kick=true
        if a.jump_flip.active and entry<0:
            entry=a.jump_flip.first
            name_id=a.animator.current_animation
        if not a.is_on_floor():took=true
        peak=maxf(peak,a.position.y-start.y)
        prev=a.velocity.y
        if took and a.is_on_floor():
            steps=i
            running=a.clip=="Run" and a.flight.stride.resumed
            feel=a._notice
            break
    if mode!="idle":Input.action_release(motion)
    Input.action_release("sprint")
    var p:Vector3=a.position-start
    return {"step":steps,"peak":peak,"offset":p,"kick":kick,"entry":entry,"asset":name_id,"run":running,"note":feel,"support":a.last_pair.get("support","")}

func compare_jump(h:float,mode:String,delay:int,which:int,control:Dictionary):
    var link:=await fly(h,mode,which,delay)
    var dp:float=link.offset.distance_to(control.offset)
    var dy:float=absf(link.peak-control.peak)
    var frames:int=absi(link.step-control.step)
    biggest=maxf(biggest,dp)
    max_peak=maxf(max_peak,dy)
    max_tick=maxi(max_tick,frames)
    var valid:bool=link.entry>1 and link.support=="air" and link.step>0 and not link.kick
    valid=valid and (link.run or mode!="sprint") and (["JogToFlip","ScissorFlip","BackFlip"][which] in link.asset)
    var row:=[h,mode,which,delay,link.entry,link.asset,link.step,link.peak,-link.offset.z,dp*1000.,dy*1000.,frames,link.run,link.offset.x]
    samples.append(row)
    expect(valid and dp<.003 and dy<.003 and frames==0,str(row)+" "+link.note)

func safety():
    await place()
    a.set_dimensions(1.35,1.)
    a.tuning.choice=0
    await tick(4)
    await keytap(KEY_K)
    await tap("jump")
    await tick(6)
    await tap("flip_forward")
    expect(a.jump_flip.active and a.clip=="FrontFlipB","K selects B")
    var t:float=a.jump_flip.elapsed
    await tap("flip_forward")
    await tap("vault")
    expect(a.jump_flip.active and a.jump_flip.elapsed>t+.035 and not a._jump_can_vault and not a.chooser.visible,"cannot spend the jump twice")
    await tick(54)
    expect(a.is_on_floor() and not a.jump_flip.active and a.action=="","single landing")
    await place()
    a.tuning.choice=0
    await tap("jump")
    await tick(25)
    await tap("flip_forward")
    expect(not a.jump_flip.active and a._jump_can_vault and "来不及" in a._notice,"late F stays in normal jump")
    await tick(38)
    expect(a.is_on_floor() and not visits.has("FrontFlip"),"no late F after landing")
    await place()
    var head=obstacle("AirHead",a.position+Vector3.UP*2.12,Vector3(4.,.16,3.))
    await tick(3)
    await tap("jump")
    await tap("flip_forward")
    expect(not a.jump_flip.active and a._jump_can_vault,"headroom test")
    head.free()
    await place(15)
    Input.action_press("forward")
    await tick(12)
    await tap("jump")
    await tap("flip_forward")
    expect(not a.jump_flip.active and a._jump_can_vault,"wall blocks F safely")
    await tap("vault")
    Input.action_release("forward")
    await tick(96)
    expect(a.is_on_floor() and absf(a.position.y-1.42)<.015 and not visits.has("FrontFlip"),"E still usable after F is denied")
    await place()
    Input.action_press("forward")
    Input.action_press("sprint")
    await tick(25)
    await tap("jump")
    await tick(4)
    await tap("flip_forward")
    var obstruction=obstacle("MovingWall",a.position+Vector3(0.,1.,-.87),Vector3(4.,4.,.14))
    await tick(15)
    expect(visits.has("Drop") and not a.jump_flip.active and not a.flight.active and a.flight.interrupted,"moving obstruction stops flip")
    Input.action_release("forward")
    Input.action_release("sprint")
    await tick(50)
    expect(a.is_on_floor() and a.position.z>obstruction.position.z,"recovered without tunnelling")
    obstruction.free()
    await place()
    await tap("jump")
    await tap("flip_forward")
    a.reset_player(0)
    await tick(6)
    expect(not a.jump_flip.active and not a.flight.active and a.is_on_floor(),"reset midair")

func one_turn():
    for first_key in ["flip_forward","flip_back"]:
        var opposite:="flip_back" if first_key=="flip_forward" else "flip_forward"
        var first_name:="BackFlip" if first_key=="flip_back" else "FrontFlip"
        var other_name:="FrontFlip" if first_key=="flip_back" else "BackFlip"
        await place()
        await tap("jump")
        await tick(4)
        await tap(first_key)
        var initial:float=a.jump_flip.elapsed
        await tap(opposite)
        await tap(first_key)
        await tap("vault")
        expect(a.action==first_name and a.jump_flip.active and not a._jump_can_vault and a.jump_flip.elapsed>initial+.07,"one turn for "+first_key)
        Input.action_press(opposite)
        await tick(61)
        Input.action_release(opposite)
        expect(a.is_on_floor() and visits.has(first_name) and not visits.has(other_name) and a.action=="","held key does not repeat "+first_key)
        visits.clear()
        await tap("jump")
        await tick(4)
        await tap(opposite)
        expect(a.jump_flip.active and a.action==other_name,"new jump restores choice")
        await place()
        await tap("jump")
        await tick(25)
        await tap(first_key)
        expect(not a.jump_flip.active and a._jump_can_vault and "来不及" in a._notice,"late "+first_key+" does not spend jump")
        await tick(39)
        expect(a.is_on_floor() and not visits.has(first_name),"no delayed flip on landing")
    await place()
    await tap("jump")
    await tick(5)
    Input.action_press("flip_forward")
    Input.action_press("flip_back")
    await tick(2)
    Input.action_release("flip_forward")
    Input.action_release("flip_back")
    expect(a.action=="FrontFlip" and not visits.has("BackFlip") and not a._jump_can_vault,"simultaneous F and G resolve once")
    await place()
    a.tuning.choice=0
    var rear=obstacle("BackKick",a.position+Vector3(0.,1.5,.62),Vector3(3.,3.,.04))
    await tick(3)
    await tap("jump")
    await tick(3)
    await tap("flip_back")
    expect(not a.jump_flip.active and a._jump_can_vault and "后翻伸展空间" in a._notice,"rear wall denies G")
    await tap("flip_forward")
    expect(a.jump_flip.active and a.action=="FrontFlip","blocked G still allows F")
    rear.free()
    await place()
    Input.action_press("forward")
    Input.action_press("sprint")
    await tick(24)
    await tap("flip_back")
    expect(a.is_on_floor() and a.action!="BackFlip","ground sprint still rejects G")
    await place(15)
    Input.action_press("forward")
    await tick(9)
    await tap("jump")
    await tap("flip_back")
    expect(not a.jump_flip.active and a._jump_can_vault,"obstacle denies G")
    await tap("vault")
    Input.action_release("forward")
    await tick(84)
    expect(a.is_on_floor() and absf(a.position.y-1.42)<.02,"blocked G still allows E")
    await place()
    await tap("jump")
    await tap("flip_back")
    a.reset_player(0)
    await tick(8)
    expect(a.is_on_floor() and not a.jump_flip.active and not a.flight.active,"reset cancels G")

func boundaries():
    await place()
    a.set_dimensions(1.35,1.)
    # A leg can clear a narrow shaft in one variant but not the other.
    # This wall is behind the normal capsule and outside A's tight tuck.
    var rear=obstacle("Behind",a.position+Vector3(0.,1.75,.63),Vector3(2.1,3.5,.045))
    for f in 2:
        await place()
        a.tuning.choice=f
        await tap("jump")
        await tick(6)
        await tap("flip_forward")
        if f==0:expect(a.jump_flip.active,"A tucks inside narrow rear gap")
        else:expect(not a.jump_flip.active and "伸展空间" in a._notice,"split needs room behind")
    rear.free()
    for f in 3:
        var button:="flip_back" if f==2 else "flip_forward"
        await place(8)
        a.tuning.choice=f%2
        Input.action_press("forward")
        Input.action_press("sprint")
        await tick(5)
        await tap("jump")
        await tick(8)
        await tap(button)
        expect(a.jump_flip.active and a.jump_flip.landing.y<a._jump_floor-3.,"drop predicted")
        await tick(74)
        expect(visits.has("BackFlip" if f==2 else "FrontFlip") and visits.has("Drop") and visits.has("Roll") and a.is_on_floor(),"finish turn then fall and roll")
        await place(8)
        Input.action_press("forward")
        Input.action_press("sprint")
        await tick(24)
        await tap(button)
        expect(not a.is_on_floor() and not a.jump_flip.active and not a._jump_can_vault,"walk-off is not a jump")
    await place()
    a.tuning.choice=0
    var original:Dictionary=a.tuning.changes.duplicate(true)
    a.tuning.put(&"FrontFlip","distance",4.4)
    a.tuning.put(&"FrontFlip","height",1.28)
    var jump:=await fly(1.35,"idle",0,8)
    expect(jump.entry>1 and absf(jump.offset.z)<.002 and jump.peak<1.01,"ground settings cannot boost the jump")
    a.tuning.put(&"FrontFlip","rate",.5)
    var slow:=await fly(1.35,"idle",0,12)
    expect(slow.entry<0 and slow.step==jump.step,"slow preset respects time budget")
    a.tuning.changes=original

func run():
    world=load("res://Playground.tscn").instantiate()
    root.add_child(world)
    a=world.get_node("Character")
    var short:=OS.get_cmdline_user_args().has("--quick")
    for h in ([1.35,1.68] if short else [1.2,1.35,1.5,1.65,1.68,1.8]):
        for mode in ["idle","walk","sprint","back","left","right"]:
            var control:=await fly(h,mode,-1,6)
            for form in 3:
                for k in ([7] if short else [2,7,12]):
                    await compare_jump(h,mode,k,form,control)
    await safety()
    await boundaries()
    await one_turn()
    var path:=OS.get_environment("REF02_JUMP_FLIP_CSV")
    if path!="":
        var out:=FileAccess.open(path,FileAccess.WRITE)
        out.store_csv_line(["height_m","gait","variant_0A_1B_2G","input_tick","entry_frame","animation","touchdown_tick","peak_m","travel_m","landing_delta_mm","peak_delta_mm","tick_difference","resumed_run","lateral_m"])
        for row in samples:out.store_csv_line(PackedStringArray(row))
        out.close()
    print("JUMP FLIP ",n," CHECKS ",samples.size()," COMPARISONS max m ",biggest," y ",max_peak," ticks ",max_tick," FAILURES ",failures.size()," ",failures)
    quit(int(not failures.is_empty()))
