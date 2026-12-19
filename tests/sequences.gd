extends SceneTree
## Exhaust the donor handoffs plus the office additions using real ground
## contacts. Rejected actions must never fire as a late, unrelated press.
var lab
var a
var sk:Skeleton3D
var id:=""
var hz:=60
var dt:=1./60.
var events:=[]
var count:=0
var bad:=0
var cases:=0
var label:=""
var worst:=0.
var last_angles:={}
var watching:=false
var benches:=[]
const SOURCE={&"Roll":KEY_V,&"Slide":KEY_N,&"BackFlip":KEY_E,&"FrontFlip":KEY_Q,
    &"Cartwheel":KEY_Y,&"Aerial":KEY_X,&"Dodge":KEY_J,&"SneakRoll":KEY_V}
const TARGET={KEY_Q:"ref_043",KEY_E:"ref_044",KEY_SPACE:"jump",KEY_V:"ref_045",KEY_N:"ref_slide",KEY_C:"stance",
    KEY_J:"ref_053",KEY_X:"ref_058",KEY_Z:"stance",KEY_F:"ref_036"}
func _initialize():
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func check(ok:bool,reason:String):
    count+=1
    if ok:return
    bad+=1
    if bad<=30:push_error("%s %s %d %s %s %s"%[id,label,hz,reason,events,a.position])

func step(k:=0,z:=0,run:=false,x:=0,jog:=false):
    a._key=k
    a._drive(dt,x,z,run,false,jog)
    var clip:String=a._anim.current_animation
    if not events or events[-1]!=clip:events.append(clip)
    if not watching:return
    for bone in [&"pelvis",&"head",&"hand_l",&"hand_r",&"foot_l",&"foot_r"]:
        var mat:Basis=sk.global_basis*sk.get_bone_global_pose(sk.find_bone(bone)).basis
        var q:=mat.orthonormalized().get_rotation_quaternion()
        if bone in last_angles:worst=maxf(worst,rad_to_deg(last_angles[bone].angle_to(q)))
        last_angles[bone]=q

func hold(s:float,z:=0,run:=false,x:=0,jog:=false):
    for i in roundi(hz*s):step(0,z,run,x,jog)

func reset(lane:=1):
    watching=false
    a.footwork.enabled=false
    a.reset_player(lane)
    hold(.09)
    events.clear()

func benches_for_safe_exits():
    # The courtyard's 1.54 m treads cannot support a whole shoulder roll.
    # Keep the .50 and 1.60 m benches to check the same world geometry
    # at every height. The .36 and 1.30 m pair is in reach of all bodies
    # and lets even the shortest enter both source actions on foot.
    for n in 4:
        var platform:=StaticBody3D.new()
        var shape:=CollisionShape3D.new()
        var box:=BoxShape3D.new()
        box.size=Vector3(6.,[.50,1.60,.36,1.30][n],5.8)
        shape.shape=box
        platform.add_child(shape)
        platform.position=Vector3([-6.,6.,-12.4,12.4][n],box.size.y*.5,14.9)
        platform.set_meta("station","Platform")
        lab.add_child(platform)
        benches.append(platform)

func approach_bench(n:int):
    reset()
    a.position=Vector3(benches[n].position.x,.003,10.94)
    a._yaw=PI
    a._facing=Vector3.BACK
    a._model.rotation.y=0.
    hold(.09)

func start(kind:StringName,target:int):
    if kind==&"Vault":
        reset(2)
        hold(.31,-1,true)
        step(KEY_F,-1,true)
    elif kind in [&"Mantle",&"StepUp"]:
        var pair:=2 if a.fit.override_m>0. else 0
        approach_bench(pair+int(kind==&"Mantle"))
        step(KEY_F)
    else:
        reset(3 if target==KEY_F else 1)
        if kind==&"Cartwheel":a.position.z=10.5
        if target==KEY_F:
            var key:=&"ref_045" if kind==&"Roll" else &"ref_slide"
            var path:PackedVector3Array=a._anim.get_animation(key).get_meta("trajectory")
            a.position.z=-8.30+path[-1].z+.91
        if kind==&"SneakRoll":
            step(KEY_C)
            hold(.81)
        step(SOURCE[kind])

func fire(kind:StringName,button:int):
    label="%s > %s"%[kind,OS.get_keycode_string(button)]
    start(kind,button)
    var initial:StringName=a._action
    if initial==&"" or a.ref_links.family(initial)!=kind:
        check(false,"无法进入起始片段")
        return
    var sent:=false
    var ticks:=-1
    var expected:String=TARGET[button]
    var done:=false
    events.clear()
    for j in hz*4:
        var press:=0
        if not sent and a._action==initial and (a._duration-a._elapsed)/a._action_rate<=.088:
            sent=true
            press=button
        # The straight return over the same rail is checked separately.
        # Keep this variant to exercise camera-relative turning.
        var turn:=kind==&"Vault" and button==KEY_E
        if turn and sent:a._yaw=PI*.5
        step(press,-int(turn and sent),false,-1 if press in [KEY_X,KEY_J] else 0)
        if not sent or a._action==initial:continue
        ticks+=1
        var next:String=a._action
        if (expected=="jump" and a._takeoff>0.) or (expected=="stance" and a._goal>0.) or next.begins_with(expected) or (button==KEY_V and next=="landing_roll"):
            done=true
            break
        if ticks>ceili((.92 if kind==&"SneakRoll" else .23)*hz):break
    cases+=1
    check(sent and done,"预输入丢失")
    if done:
        check((ticks<=2 or kind==&"SneakRoll" and "ref_022" in events) and "ref_001" not in events and "" not in events,"接续多出停顿 "+str(ticks))

func chains():
    var all:Dictionary={}
    var rules=a.ref_links.RULES
    for kind in rules.finishes:
        all[kind]=[]
        for code in rules.finishes[kind].to:
            all[kind].append(a.ref_links.TARGET.find_key(StringName(code)))
    for kind in a.ref_links.FLOW.MORE:
        if not all.has(kind):all[kind]=[]
        all[kind].append_array(a.ref_links.FLOW.MORE[kind])
    for kind in all:
        for key in all[kind]:fire(kind,key)

func strides():
    label="走、慢跑、冲刺、慢跑、走"
    reset()
    hold(.70,-1)
    hold(.73,-1,false,0,true)
    hold(.72,-1,true)
    hold(.74,-1,false,0,true)
    hold(.70,-1)
    check(events==["walk_start","ref_002","ref_060","ref_010","ref_060","ref_002"],"变速时插入了无关片段")
    for key in [KEY_J,KEY_E,KEY_V,KEY_N,KEY_X]:
        label="冲刺 "+OS.get_keycode_string(key)+" 续跑"
        reset()
        hold(.71,-1,true)
        events.clear()
        step(key,-1,true)
        var swapped:=false
        for i in hz*2:
            step(0,-1,true)
            if a._action==&"":
                hold(.25,-1,true)
                swapped=a._anim.current_animation==&"ref_010" and a.speed_mps>4.
                break
        check(swapped and "" not in events and "ref_001" not in events,"未恢复跑姿")
    label="跳跃接肩滚"
    reset()
    hold(.71,-1,true)
    step(KEY_SPACE,-1,true)
    hold(.57,-1,true)
    step(KEY_V,-1,true)
    hold(1.62,-1,true)
    check("ref_045" in events and events[-1]=="ref_010" and "" not in events,"跳接滚未接入")
    label="跳跃中过早输入"
    reset()
    step(KEY_SPACE)
    hold(.18)
    step(KEY_N)
    hold(1.32)
    check("ref_slide" not in events and a.is_on_floor(),"过早按键在落地后复现")
    label="前翻接滚"
    reset()
    hold(.71,-1,true)
    step(KEY_Q,-1,true)
    hold(.69,-1,true)
    step(KEY_V,-1,true)
    for j in hz:
        if a.roll_link.queued and a._elapsed>.89:break
        step(0,-1,true)
    last_angles.clear()
    watching=true
    worst=0.
    hold(.22,-1,true)
    watching=false
    check("landing_roll" in events and worst<maxf(28.,2450.*dt),"触地过渡过急 "+str(worst))
    print("ROLL_BLEND ",id," ",snappedf(worst,.01)," deg/tick")
    hold(2.2,-1,true)
    check(a.speed_mps>4. and a.is_on_floor(),"滚翻未接续跑")

func fixed_platforms():
    # The same 50 cm step must use the hands for shorter actors. A 1.60 m
    # lip that is out of reach must still be accessible after taking off.
    label="固定 50 厘米台阶"
    approach_bench(0)
    step(KEY_F)
    var clip:="ref_062" if .50<=.64*a.fit.ratio else "ref_063"
    hold(1.3)
    check(clip in events and a.is_on_floor() and absf(a.position.y-.50)<.02,"迈步或扶沿登台判断不符")
    label="固定 160 厘米高台"
    approach_bench(1)
    step(KEY_F)
    if 1.60>2.12*a.fit.ratio:
        hold(.32)
        check(a.position.y<.01 and not a.surfaces.active,"从地面抓住过高的台沿")
        step(KEY_SPACE)
        hold(.26)
        step(KEY_F)
    hold(1.75)
    check(("ref_064" in events or "ref_063" in events) and a.is_on_floor() and absf(a.position.y-1.60)<.02,"高台登顶")

func blocked_routes():
    # Never pass an impossible request to the next stance or action.
    label="越栏后后翻越回同一根矮栏"
    start(&"Vault",KEY_E)
    for n in 3*hz:
        if not a.surfaces.active or a._duration-a._elapsed<=.075:break
        step()
    check(a.surfaces.active and a._duration-a._elapsed<=.075,"越栏衔接窗口未到达")
    step(KEY_E)
    var height:=INF
    for j in roundi(1.76*hz):
        step()
        if absf(a.position.z+1.)<.32:height=minf(height,a.position.y)
    check(("ref_044" in events or "ref_044_r" in events) and height>.8 and is_finite(height) and a.is_on_floor() and a.position.z>-.68+a._capsule.radius,"后翻没有完整越过矮栏落回原侧")
    label="窄台拒绝滚翻"
    reset(14)
    step(KEY_F)
    for n in 3*hz:
        if not a.surfaces.active or a._duration-a._elapsed<=.08:break
        step()
    check(a.surfaces.active and a._duration-a._elapsed<=.08,"窄台衔接窗口未到达")
    step(KEY_V)
    hold(.71)
    check("ref_045" not in events and a.is_on_floor() and a.position.y>1.18,"踏步后从窄台滚落")
    label="主动离开高台接肩滚"
    reset(9)
    hold(2.6,-1,false)
    check("ref_045" in events and a.is_on_floor(),"高台落地未接肩滚卸力")
    reset(9)
    hold(2.6,-1,true)
    check("ref_045" not in events and a.position.z< -1.6 and a.is_on_floor(),"落地后滚进矮栏")
    label="短距离跨跳"
    reset()
    hold(.50,-1,true)
    step(KEY_SPACE,-1,true)
    hold(1.59,-1,true)
    check("ref_045" not in events and events[-1]=="ref_010","平地跑跳误接滚翻")
    label="按 C 迅速接低滚"
    reset()
    step(KEY_C)
    hold(.214)
    step(KEY_V)
    hold(.25)
    check(a._action==&"ref_065","蹲下动作尾部吞掉低滚")

func run():
    lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    a=lab.get_node("Runner")
    a.set_physics_process(false)
    benches_for_safe_exits()
    await physics_frame
    await physics_frame
    for j in 3:
        if j:lab.choose(j)
        id=lab.body.get_meta("profile")
        sk=lab.skeleton
        a.choices.company()
        if "sizes" in OS.get_cmdline_user_args():
            for h in a.fit.sizing.heights:
                reset()
                check(a.fit.set_at_rest(a,h),"无法设置身高")
                id=lab.body.get_meta("profile")+" "+str(roundi(h*100.))
                chains()
                strides()
                blocked_routes()
                fixed_platforms()
            reset()
            a.fit.set_at_rest(a,0.)
        else:
            chains()
            strides()
            blocked_routes()
    check(cases==(810 if "sizes" in OS.get_cmdline_user_args() else 162),"衔接组合数量不符")
    print("FLOW_RESULT hz=",hz," pairs=",cases," checks=",count," failures=",bad)
    if not bad:print("SEQUENCES_OK")
    quit(int(bad>0))
