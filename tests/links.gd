extends SceneTree
## Integration test at each supported physics rate. Use the real course,
## the fitted mannequin, the actual root sweeps and held / released inputs.
var lab
var a
var hz:=60
var dt:=1./60.
var failed:=0
var checks:=0
var worst_wait:=0.
var first_speed:=INF
var markers:={}
var context:=""
var id:=""
var clips:={}

func _initialize() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func test(ok:bool,reason:String):
    checks+=1
    if ok:return
    if failed<14:push_error("%s %s %s Hz | %s | %s | %s" % [id,context,hz,reason,clips.keys(),a.ref_links.last_entry])
    failed+=1

func step(key:=0,x:=0,z:=0,shift:=false,jog:=false):
    a._key=key
    a._drive(dt,x,z,shift,false,jog)
    clips[a._anim.current_animation]=true

func reset(lane:=0):
    a.footwork.enabled=false
    a.reset_player(lane)
    for n in 5:step()
    clips.clear()

func run_up(phase:int,name:String,release:bool):
    context="冲刺接翻 %s / %d / %s"%[name,phase,release]
    reset()
    a.choices.set_one("front",name)
    for j in roundi(.68*hz):step(0,0,-1,true)
    test(a._anim.current_animation==&"ref_010","没有进入公司冲刺")
    a._anim.seek((phase-1)/30.,true)
    var airborne:=false
    var touchdown:=-1
    var first:=-1
    var paces:=[]
    var selected:=""
    var min_speed:=INF
    for j in roundi(1.85*hz):
        var move:=not release or j<roundi(hz*.39)
        step(KEY_Q if j==0 else 0,0,-int(move),move)
        if first<0 and a._action!=&"":
            first=j
            selected=a._action
        if a.position.y>.45:airborne=true
        if airborne and a.position.y<.004 and touchdown<0:touchdown=j
        if touchdown>=0:
            paces.append(a.speed_mps)
            min_speed=minf(min_speed,a.speed_mps)
    var label:="ref_043_flow" if name=="tuck" else "ref_061_flow"
    test(first>=0 and first*dt<.19+dt and selected.begins_with(label),"未进入助跑片段")
    if a.choices.selected.links=="instant":
        test(first==0 and a.ref_links.last_entry.has("support"),"即时衔接没有当帧匹配支撑脚")
    worst_wait=maxf(worst_wait,first*dt)
    test(touchdown>=0 and a.is_on_floor() and absf(a.position.y)<.01,"落地")
    var matchdata:Dictionary=a.ref_links.last_entry
    test(matchdata.has("support"),"助跑未选中支撑脚")
    if matchdata.has("support"):
        test((matchdata.support=="R")==selected.ends_with("_r"),"支撑脚")
        markers[matchdata.support]=true
    if release:
        test(min_speed<.02 and a._ground_speed()<.05 and a.ref_links.last_exit.is_empty(),"松键强制续跑")
        test(paces.size()>4 and paces[1]>2. and paces[4]>.2 and paces[1]>=paces[4],"收步曲线")
    else:
        first_speed=minf(first_speed,min_speed)
        test(min_speed>3.55 and a._anim.current_animation==&"ref_010","落地停顿 "+str(min_speed))
        var exit_data:Dictionary=a.ref_links.last_exit
        test(not exit_data.is_empty() and exit_data.to=="Run" and exit_data.frame==(1 if selected.ends_with("_r") else 11),"落脚帧不符")
        test(absf(exit_data.get("speed",0.)-4.9*(.92 if name=="tuck" else .88))<.045,"助跑来速保留")

func after_action(source:int,target:int,expected:String):
    context="预输入 %d → %d"%[source,target]
    reset()
    a.choices.company()
    step(source)
    test(a._action!=&"","首动作")
    var pressed:=false
    var ok:=false
    for j in 4*hz:
        var key:=0
        if not pressed and a._action!=&"" and (a._duration-a._elapsed)/a._action_rate<=.075:
            key=target
            pressed=true
        step(key)
        if pressed and (String(a._action).begins_with(expected) or String(a._anim.current_animation).begins_with(expected)):
            ok=true
            break
    test(pressed and ok,"没有接出 "+expected)

func airborne():
    for code in [KEY_Q,KEY_E]:
        for shift in [false,true]:
            context="跳跃接翻 %d %s"%[code,shift]
            reset()
            a.choices.company()
            if shift:
                for j in roundi(hz*.71):step(0,0,-1,true)
            var start:Vector3=a.position
            step(KEY_SPACE,0,-int(shift),shift)
            var key_sent:=false
            var linked:=false
            for i in 2*hz:
                var key:=0
                if not key_sent and not a.is_on_floor():
                    key_sent=true
                    key=code
                step(key,0,-int(shift),shift)
                linked=linked or a.air_link.active
            test(linked and a.is_on_floor() and absf(a.position.y)<.015,"跳接或恢复失败")
            if shift:test(a.position.z<start.z-3.5,"空翻丢失水平方向")

func run():
    lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    a=lab.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    var data=a.ref_links.RULES
    var rows:=0
    for lines in data.windows.values():rows+=lines.size()
    test(rows==56 and data.finishes.size()==8 and data.air_flips.size()==3,"REF02 原表不完整")
    for i in 3:
        if i:lab.choose(i)
        id=lab.body.get_meta("profile")
        a.choices.company()
        for name in ["tuck","scissor"]:
            for phase in ([1,3,4,5,6,8,11,14,15,16,19] if not i else [1,4,6,11,15]):
                run_up(phase,name,false)
            run_up(13,name,true)
        a.choices.set_one("links","instant")
        for name in ["tuck","scissor"]:
            for phase in (range(1,21) if not i else [3,6,14,19]):
                run_up(phase,name,false)
            run_up(8,name,true)
        a.choices.company()
        for side in [-1,1]:
            for code in [KEY_Q,KEY_E]:
                reset()
                step(code,side)
                var lateral:int=(56 if side==-1 else 57)+int(code==KEY_E)*2
                test(a._action==StringName("ref_%03d"%lateral),"横移接侧手翻或侧空翻")
        airborne()
        after_action(KEY_V,KEY_Q,"ref_043")
        after_action(KEY_N,KEY_V,"ref_045")
        after_action(KEY_N,KEY_SPACE,"ref_017")
        after_action(KEY_V,KEY_SPACE,"ref_017")
        after_action(KEY_Q,KEY_SPACE,"ref_017")
        after_action(KEY_E,KEY_SPACE,"ref_017")
        after_action(KEY_X,KEY_SPACE,"ref_017")
        after_action(KEY_Y,KEY_SPACE,"ref_017")
        context="原地前翻→触地滚"
        reset()
        step(KEY_Q)
        for n in roundi(.69*hz):step()
        step(KEY_V)
        for n in hz*2:step()
        test("landing_roll" in clips,"丢失专用触地滚翻")
    test(markers.has("L") and markers.has("R"),"没有覆盖两侧支撑脚")
    print("HANDOFF_STATS hz=",hz," max wait=",snappedf(worst_wait,.001)," min pace=",snappedf(first_speed,.001)," checks=",checks," failures=",failed)
    if not failed:print("LINKS_OK")
    quit(int(failed>0))
