extends SceneTree
## Real REF02 station coordinates, independent of editor input bindings.
var scene
var a
var hz:=60
var dt:=1./60.
var id:=""
var label:=""
var seen:={}
var errors:=0
var checks:=0
var save:=false
var folder:=""
var info:={}
var out:FileAccess
var sk:Skeleton3D
var bind:Array[Transform3D]=[]

func _initialize():
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
        if arg=="skin":save=true
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func expect(ok:bool,why:String):
    checks+=1
    if ok:return
    if errors<18:push_error("%s %s station=%s %s %s | %s | %s"%( [id,label,a.station,why,a.position,seen.keys(),a.surfaces.failed_at] ))
    errors+=1

func key(code:int,shift:=false):
    for press in [true,false]:
        var event:=InputEventKey.new()
        event.keycode=code
        event.physical_keycode=code
        event.shift_pressed=shift
        event.pressed=press
        root.push_input(event,true)

func tick(k:=0,z:=0,s:=false,x:=0,grab:=false,jog:=false):
    a._key=k
    a._drive(dt,x,z,s,grab,jog)
    var name:String=a._anim.current_animation
    seen[name]=true
    if not out:return
    if name in ["ref_062","ref_063"]:
        info.pressure.append([info.frames,a._anim.current_animation_position*60.])
    var record:=PackedVector3Array()
    if not info.clips.has(name):info.clips[name]=info.frames
    if info.events.is_empty() or info.events[-1][1]!=name:info.events.append([info.frames,name])
    var space:=sk.global_transform
    for i in sk.get_bone_count():
        var t:=space*sk.get_bone_global_pose(i)*bind[i]
        record.append(t.basis.x)
        record.append(t.basis.y)
        record.append(t.basis.z)
        record.append(t.origin)
    out.store_buffer(record.to_byte_array())
    info.frames+=1

func hold(seconds:float,z:=0,s:=false):
    for i in roundi(seconds*hz):tick(0,z,s)

func stop():
    if not out:return
    out.close()
    out=null
    var meta:=FileAccess.open(folder+"/"+id+"."+info.name+".json",FileAccess.WRITE)
    meta.store_string(JSON.stringify(info))
    meta.close()

func start(lane:int,episode:String,record:=true):
    stop()
    a.reset_player(lane)
    label=episode
    hold(.08)
    seen.clear()
    if not save or not record:return
    capture(episode)

func bind_capture():
    bind.clear()
    var labels:=[]
    for bone in sk.get_bone_count():
        bind.append(sk.get_bone_global_rest(bone).affine_inverse())
        if save:labels.append(sk.get_bone_name(bone))
    if save:
        # Standalone motion checks must carry their own bone order.
        var names:=FileAccess.open(folder+"/"+id+".json",FileAccess.WRITE)
        names.store_string(JSON.stringify(labels))
        names.close()

func capture(episode:String):
    info={"name":"court_"+episode,"hz":hz,"frames":0,"ratio":a.fit.ratio,"height":a.fit.height,"clips":{},"events":[],"pressure":[]}
    out=FileAccess.open(folder+"/"+id+"."+info.name+".bin",FileAccess.WRITE)

func wall_jumps(prefix:=""):
    # Moving towards a wall used to discard Space for an entire stride.
    for mode in ["dash","step","brake","flush","diagonal","rail","rail_brake","lintel","low"]:
        # Sizes also cover a full climb at the braking distance and a longer diagonal below.
        if prefix!="" and mode in ["brake","diagonal"]:continue
        var station:=int({"rail":2,"rail_brake":2,"lintel":4,"low":5}.get(mode,3))
        var dash:bool=mode!="step"
        start(station,prefix+mode)
        var lead:float={"dash":.17,"step":.91,"brake":.31,"diagonal":.35,"rail":.26,"rail_brake":.35,"lintel":.31,"low":.31}.get(mode,1.0)
        hold(lead,-1,dash)
        var start_at:Vector3=a.position
        var side:=int(mode=="diagonal")
        tick(KEY_SPACE,-1,dash,side)
        expect(a._takeoff>0. and a._blocked<=0.,"正对障碍时吞掉起跳")
        var max_y:float=start_at.y
        var airborne:=false
        for j in roundi(1.55*hz):
            tick(0,-1,dash,side)
            max_y=maxf(max_y,a.position.y)
            airborne=airborne or not a.is_on_floor()
        expect(airborne and max_y-start_at.y>.32,"没有实际离地")
        expect(a.is_on_floor() and a._takeoff<=0. and a._air_time<=0. and a._action==&"","撞墙后悬空")
        if side:expect(a.position.x>start_at.x+.9,"墙面切向移动被截断")
        elif station==3:
            expect(a.position.z> -7.98 and a.speed_mps<.02,"落地后卡墙")
            if mode=="flush":
                tick(KEY_SPACE,-1,true)
                hold(.32,-1,true)
                tick(KEY_F,-1,true)
                hold(.9)
                expect(a.practice.active,"贴墙二次跳接抓墙")
    stop()

func sizes():
    a.choices.company()
    start(1,"height",false)
    key(KEY_HOME)
    expect(is_equal_approx(a.fit.native,a.fit.height),"还原身高")
    for meters in a.fit.sizing.heights:
        var cm:=roundi(meters*100.)
        var prefix:="h%d_"%cm
        start(3,prefix+"setup",false)
        key(KEY_PAGEUP)
        expect(is_equal_approx(a.fit.height,meters),"PageUp 没有切换")
        expect(is_equal_approx(sk.global_basis.y.length()*a.fit.native,meters),"骨架尺寸未变")
        expect(a._capsule.height>=meters+.034 and a._capsule.height<meters*1.13,"站立碰撞未跟随身高")
        wall_jumps(prefix)
        start(3,prefix+"wall")
        hold(.31,-1,true)
        tick(KEY_SPACE,-1,true)
        expect(a._takeoff>0.,"带速贴墙跳未触发")
        var apex:=0.
        for i in roundi(1.4*hz):
            tick(0,-1,true)
            apex=maxf(apex,a.position.y)
        var goal:float=a.COURT_IMPULSE*a.COURT_IMPULSE*a.body_scale/(2.*a.COURT_GRAVITY)
        expect(absf(apex-goal)<.035,"跳高没有按身高改变")
        expect(apex>.31 and a.is_on_floor() and a.position.z> -7.97 and a.speed_mps<.03,"贴墙跳未回落")
        tick(KEY_SPACE,-1,true)
        hold(.37,-1,true)
        expect(not a.is_on_floor() and not a.fit.set_at_rest(a,0.),"空中换身高")
        tick(KEY_F,-1,true)
        hold(1.10)
        expect(a.practice.active and "ref_036" in seen,"跳起抓墙失败")
        for i in hz*6:
            if a.surfaces.active:break
            tick(0,-1)
        hold(1.44)
        expect("ref_042" in seen and absf(a.position.y-3.68)<.03,"登顶")
        start(3,prefix+"angle")
        hold(.37,-1,true)
        tick(KEY_SPACE,-1,true,1)
        var side:float=a.position.x
        for i in roundi(1.37*hz):tick(0,-1,true,1)
        expect(a.position.x>side+.8 and a.is_on_floor(),"斜跳")
        start(1,prefix+"run")
        hold(.71,-1,true)
        tick(KEY_Q,-1,true)
        hold(1.78,-1,true)
        expect(a.is_on_floor() and not a.ref_links.last_exit.is_empty() and a.speed_mps>4.,"落地续跑失败")
        start(2,prefix+"bar")
        hold(.31,-1,true)
        tick(KEY_F,-1,true)
        hold(1.30)
        expect(a.is_on_floor() and ("ref_034" in seen or "ref_063" in seen or "ref_064" in seen),"栏杆")
        for lane in [4,5]:
            start(lane,prefix+("duck" if lane==4 else "crawl"))
            var button:=KEY_C if lane==4 else KEY_Z
            tick(button)
            hold(.88)
            for j in hz*14:
                if a.position.z<4.8:break
                tick(0,-1)
            expect(a.position.z<4.8,"无法进入通道")
            tick(button,-1)
            hold(.16,-1)
            expect(a._pose!=a.HEIGHT and a._goal==0.,"低顶起身")
            for j in hz*11:
                if a.position.z<1.83:break
                tick(0,-1)
            expect(a.position.z<1.85,"无法出通道")
            tick(button)
            hold(1.09)
            expect(a._pose==a.HEIGHT,"出通道起身")
        platforms(prefix)
        stop()
        print("SIZE ",id," ",cm," jump=",snappedf(apex,.001)," failures=",errors)
    start(1,"size_restore",false)
    key(KEY_PAGEDOWN)
    expect(is_equal_approx(a.fit.height,1.65),"PageDown 没有切换")
    key(KEY_HOME)
    expect(is_equal_approx(a.fit.height,a.fit.native) and is_equal_approx(a._model.scale.y,1.),"原生身高未恢复")

func real_course():
    a.choices.company()
    for lane in range(1,a.Office.ORIGINS.size()+1):
        var shifted:bool=a.Office.SHIFT_KEYS.values().has(lane)
        var keys:Dictionary=a.Office.SHIFT_KEYS if shifted else a.Office.KEYS
        var code:int=KEY_0+lane if lane<=9 else keys.find_key(lane)
        key(code,shifted)
        expect(a.station==lane and a.global_position.is_equal_approx(a.Office.ORIGINS[lane-1]),"出生点错误")
        key(KEY_0)
        expect(a.station==lane,"重试")
        hold(.11)
        expect(a.is_on_floor(),"出生点无支撑")
    wall_jumps()
    start(2,"vault")
    hold(.31,-1,true)
    tick(KEY_F,-1,true)
    hold(1.10)
    expect("ref_034" in seen and a.position.z< -1.75 and a.is_on_floor(),"单手翻越")
    start(2,"top")
    hold(.65,-1)
    hold(.40)
    tick(KEY_F)
    hold(1.18)
    expect("ref_063" in seen and absf(a.position.y-.80)<.02,"静止登顶")
    start(3,"climb")
    hold(1.25,-1)
    tick(KEY_F)
    hold(4.0,-1)
    hold(.32)
    expect("ref_036" in seen and "ref_038" in seen and "ref_042" in seen and absf(a.position.y-3.68)<.03,"攀爬接登顶")
    start(3,"catch")
    hold(1.04,-1)
    hold(.42)
    tick(KEY_SPACE)
    hold(.39)
    expect(not a.is_on_floor() and a.position.y>.48 and a.air_link.armed,"下降前应已有跳跃高度")
    tick(KEY_F)
    hold(1.05)
    expect(a.practice.active and "ref_018" in seen and "ref_036" in seen and "ref_035" in seen,"跳起接挂墙")
    tick(KEY_F)
    hold(1.35)
    expect(a.is_on_floor() and not a.practice.active,"松手")
    for lane in [4,5]:
        start(lane,"duck" if lane==4 else "crawl")
        var button:=KEY_C if lane==4 else KEY_Z
        tick(button)
        hold(1.)
        for j in hz*14:
            if a.position.z<4.72:break
            tick(0,-1)
        expect(a.position.z<4.72,"无法进入低通道")
        tick(button)
        hold(.20)
        expect(a._pose!=a.HEIGHT and a._goal==0.,"通道内强制起身")
        for j in hz*10:
            if a.position.z<1.73:break
            tick(0,-1)
        expect(a.position.z<1.75,"无法离开通道")
        tick(button)
        hold(1.1)
        expect(a._pose==a.HEIGHT,"离开后无法起身")
    start(6,"slope",false)
    hold(5.35,-1)
    expect(a.is_on_floor() and absf(a.position.y-1.60)<.02,"上坡")
    for lane in [7,8]:
        start(lane,"run"+str(lane),false)
        hold(.60,-1,true)
        tick(KEY_F,-1,true)
        hold(.58,-1,true)
        tick(KEY_SPACE)
        hold(1.65)
        var left:bool=lane==7
        expect(("ref_049" if left else "ref_050") in seen and ("ref_051" if left else "ref_052") in seen and a.is_on_floor(),"踏墙跳出")
    start(10,"stairs",false)
    hold(5.4,-1)
    expect(absf(a.position.y-1.60)<.025 and "jump_air" not in seen and a.surfaces.stairs.count==4,"连续走上坡顶")
    platforms()
    stop()

func platforms(prefix:=""):
    for lane in [11,12,14]:
        start(lane,prefix+"rise"+str(lane))
        var height:float={11:1.6,12:.84,14:1.2}[lane]
        var rise:float=height-(.6 if lane==14 else 0.)
        var clip:="ref_062" if rise<=.64*a.fit.ratio else "ref_063" if rise<=1.32*a.fit.ratio else "ref_064"
        var needs_jump:bool=rise>2.12*a.fit.ratio
        tick(KEY_F)
        if needs_jump:
            hold(.33)
            expect(a.is_on_floor() and not a.surfaces.active and a.position.y<.01,"站立时抓住过高的台沿")
            tick(KEY_SPACE)
            hold(.26)
            expect(not a.is_on_floor() and a.position.y>.20 and a.air_link.armed,"高台前跳跃被挡住")
            tick(KEY_F)
        hold(1.72)
        var entered:bool=clip in seen if not needs_jump else ("ref_064" in seen or "ref_063" in seen)
        expect(entered and absf(a.position.y-height)<.02 and a.is_on_floor(),"跨阶或登顶")
    for lane in [16,17]:
        start(lane,prefix+"jump"+str(lane))
        tick(KEY_SPACE)
        hold(.26)
        expect(not a.is_on_floor() and a.position.y>.20 and a.air_link.armed,"F 之前必须已离地")
        tick(KEY_F)
        hold(1.82)
        expect("ref_017" in seen and ("ref_064" in seen or "ref_063" in seen or "ref_062" in seen),"空中接翻越")
        expect(a.is_on_floor() and absf(a.position.y-(1.42 if lane==16 else .87))<.025,"通道顶板")

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    if not a.office:scene.switch_course()
    await physics_frame
    await physics_frame
    folder=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    if save:DirAccess.make_dir_recursive_absolute(folder)
    for i in 3:
        if i:scene.choose(i)
        id=scene.body.get_meta("profile")
        sk=scene.skeleton
        bind_capture()
        if "sizes" in OS.get_cmdline_user_args():sizes()
        else:real_course()
    for j in 2:
        key(KEY_F5)
        await process_frame
        await physics_frame
        expect(a.office==(j==1),"F5 切换失败")
        hold(.09)
        expect(a.is_on_floor() and a.choices.selected==a.choices.COMPANY and not a.practice.active and not a.surfaces.active,"切换后角色状态")
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
