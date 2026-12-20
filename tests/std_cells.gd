extends "course_driver.gd"
## Exercise named cell joins through the actual input path. Do not create
## poses here. Check playback, physical flight, interruption and fallback.
const COMMANDS:={"jump":KEY_SPACE,"frontflip":KEY_Q,"backflip":KEY_E,"sideflip":KEY_X}
var evidence:={}
var cases:=0
var denied:=0
var per_size:={}
var joined:=0
var inspected:=0
var contacts:=0
var adjacent:={}
var early:={}
var last_from:=""
var last_to:=""
var direct:={}

func tick(k:=0,z:=0,s:=false,x:=0,grab:=false,jog:=false):
    last_from=pose()
    super(k,z,s,x,grab,jog)
    last_to=pose()

func mark(src:String,dst:String,touch:=false):
    var pair:=src+">"+dst
    expect(a.choices.cells.abut(src,dst)=="allowed","不兼容连接 "+pair)
    if not touch:
        # Neither a planned chain nor an airborne capsule proves that the
        # two source intervals were actually consecutive on the player.
        expect(last_from==src and last_to==dst,"实播断点 "+last_from+">"+last_to+" 期待 "+pair)
        if last_from!=src or last_to!=dst:return
        adjacent[pair]=int(adjacent.get(pair,0))+1
        direct[pair]=true
    evidence[pair]=int(evidence.get(pair,0))+1
    per_size[pair]=true

func pose() -> String:
    var part:Dictionary=a.choices.cells.at(a._anim.current_animation,a._anim.current_animation_position if not a._anim.current_animation.is_empty() else 0.)
    return part.get("cell","")

func prepare(tag:String):
    a.choices.company()
    a.footwork.enabled=false
    start(1,tag,false)
    hold(.16)
    expect(a.is_on_floor(),"初始支撑")

func basic(action:String,running:=false):
    prepare(action)
    if running:hold(.78,-1,true)
    var plan:Array=a.choices.cells.actions[action].chain
    var src:=pose()
    if running:expect(src=="stride","输入前应在奔跑")
    var path:=[]
    var minimum:=INF
    var turned:=false
    var up:float=a.position.y
    var target:int=COMMANDS[action]
    var head:=sk.find_bone("head")
    var pelvis:=sk.find_bone("pelvis")
    for i in roundi(hz*2.15):
        var before:Vector3=a.position
        tick(target if i==0 else 0,-1 if running else 0,running)
        var part:=pose()
        up=maxf(up,a.position.y)
        turned=turned or sk.get_bone_global_pose(head).origin.y<sk.get_bone_global_pose(pelvis).origin.y-.11
        minimum=minf(minimum,a.position.y)
        expect(a.position.distance_to(before)/dt<16.,"物理位置突变")
        var same_tick:=false
        if part=="stride" and not path.is_empty() and path.back()=="turn_front" and a.is_on_floor():
            var event:Dictionary=a.ref_links.last_exit
            var contact:Dictionary=event.get("contact",{})
            var genuine:bool=contact.get("cell")=="land" and contact.clip==event.from and event.to=="Run" and event.speed>0. and event.at*60.+.01>=contact.first
            expect(genuine,"续跑必须保留真实触地事件 "+str(event))
            if genuine:
                same_tick=true
                mark(path.back(),contact.cell,true)
                path.append(contact.cell)
                contacts+=1
        if part in plan and (path.is_empty() or path.back()!=part):
            if not path.is_empty():mark(path.back(),part)
            elif running:mark(src,part)
            path.append(part)
        if part=="stride" and not path.is_empty() and path.back()=="land":
            mark("land","stride",same_tick)
            break
    if running:expect(pose()=="stride","奔跑出发应能续跑")
    if path!=plan:print("CELL_MISS ",id," ",a.fit.height," ",label," ",path," ",seen.keys())
    expect(path==plan and a.is_on_floor() and up>.24 and minimum>-.02 and (action=="jump" or turned),"起动、翻转或落地缺失 "+str(path))
    cases+=1

func chain_jump():
    prepare("land_jump")
    tick(KEY_SPACE)
    for i in 2*hz:
        tick()
        if a.is_on_floor() and a._landing>0. and pose()=="land":break
    var landed:=pose()
    tick(KEY_SPACE)
    expect(landed=="land" and pose()=="takeoff","着地再起跳")
    if landed=="land" and pose()=="takeoff":mark("land","takeoff")
    hold(1.55)
    expect(a.is_on_floor(),"再次起跳后未落地")
    cases+=1

func direct_disabled(action:String,unit:String):
    prepare("disabled_"+action+"_"+unit)
    var cells=a.choices.cells
    expect(cells.set_enabled(unit,action,false),"此格应可切换")
    var before:Vector3=a.position
    tick(COMMANDS[action])
    var reason:String=a._obstruction
    hold(.9)
    expect("未启用" in reason and a.position.distance_to(before)<.02 and a.is_on_floor() and a._action==&"" and not a.air_link.armed and a._next_window<=0.,"关闭后仍执行或排队 "+reason)
    denied+=1

func air(link:String,blocked:bool,wait_flight:=false):
    prepare("air_"+link)
    var spin:String=a.choices.cells.actions[link].chain[1]
    # Disabling a *new* takeoff for the flip must not disable the existing
    # jump's airborne segment. Disabling the turn itself must keep the jump.
    a.choices.cells.set_enabled(spin if blocked else "takeoff",link,false)
    tick(KEY_SPACE)
    var sent:=false
    var linked:=false
    var message:=""
    var active:=false
    var previous:=0.
    var measured:=false
    for i in roundi(hz*1.6):
        var request:bool=not sent and not a.is_on_floor() and a.velocity.y>0. and (not wait_flight or pose()=="flight")
        if request:previous=a.velocity.y
        tick(COMMANDS[link] if request else 0)
        if request:
            sent=true
            expect(a.velocity.y<=previous+.001,"接翻不能增加向上速度")
        if a.air_link.reason!="":message=a.air_link.reason
        if a.air_link.active:
            linked=true
            if pose()==spin and not active:
                active=true
                if wait_flight:
                    mark("flight",spin)
                    measured=last_from=="flight" and last_to==spin
                else:
                    var observed:=last_from+">"+last_to
                    early[observed]=int(early.get(observed,0))+1
                    measured=last_from in ["takeoff","flight"] and last_to==spin
    expect(sent and linked!=blocked and active==linked and a.is_on_floor() and a._action==&"" and not a.air_link.armed and a._next_window<=0.,"空中用途或回退不正确 "+message)
    if blocked:
        expect("未启用" in message and seen.has("ref_019"),"应继续普通跳并正常落地")
        denied+=1
    else:
        expect(measured,"未观察到实际起始单元或翻转段")
        if wait_flight:joined+=1

func toggles():
    prepare("sprint_off")
    a.choices.cells.set_enabled("stride","",false)
    hold(1.,-1,true)
    expect(not seen.has("ref_010") and seen.has("ref_002") and a.speed_mps>0.,"关奔跑后应保留步行")
    denied+=1
    prepare("turn_off_midway")
    tick(KEY_Q)
    hold(.30)
    a.choices.cells.set_enabled("land","",false)
    hold(1.45)
    expect(seen.has("ref_043") and a.is_on_floor() and a._action==&"","切换开关不能中止已发出的动作")
    tick(KEY_SPACE)
    expect("未启用" in a._obstruction and a._takeoff==0.,"下一次请求应生效")
    denied+=1

func real_course():
    for h in [1.20,1.35,1.50,1.65,1.80]:
        prepare("setup")
        expect(a.fit.set_at_rest(a,h),"不能换身高")
        per_size.clear()
        direct.clear()
        for action in COMMANDS:
            basic(action)
            for unit in a.choices.cells.actions[action].chain:direct_disabled(action,unit)
        basic("jump",true)
        basic("frontflip",true)
        chain_jump()
        for action in ["frontflip","backflip"]:
            air(action,false)
            air(action,false,true)
            air(action,true)
        toggles()
        var missing:=[]
        var book=a.choices.cells
        for src in book.units:
            for dst in book.units:
                inspected+=1
                if book.abut(src,dst)=="allowed" and not per_size.has(src+">"+dst):missing.append(src+">"+dst)
        expect(missing.is_empty(),"未覆盖的已配置连接 "+str(missing))
        expect(direct.size()==per_size.size(),"某个允许方向只有接触事件，缺少实播相邻帧")
        print("CELL_HEIGHT ",id," ",roundi(h*100)," pairs=",per_size.size()," errors=",errors)
    a.choices.company()
    if id=="man":
        print("CELL_ABUT hz=%d pairs=%d checked=%d moves=%d linked=%d denied=%d contacts=%d errors=%d"%[hz,evidence.size(),inspected,cases,joined,denied,contacts,errors])
        print("CELL_EDGES ",JSON.stringify(evidence))
        print("CELL_ADJACENT ",JSON.stringify(adjacent))
        print("CELL_EARLY ",JSON.stringify(early))
