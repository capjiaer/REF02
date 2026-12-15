extends SceneTree
## Drive the modal panel with real key and mouse events. Exercise the clip
## selected by each family, using the live collision shape and ground tests.
var scene
var menu
var a
var hz:=60
var dt:=1./60.
var bad:=0
var cases:=0
var seen:={}
var id:=""
var phase:=""

func _initialize():
    if not OS.get_cmdline_user_args().is_empty():
        hz=int(OS.get_cmdline_user_args()[0])
    dt=1./hz
    Engine.physics_ticks_per_second=hz
    run.call_deferred()

func expect(ok:bool,label:String):
    cases+=1
    if ok:return
    if bad<14:
        push_error("%s @ %s Hz %s %s | %s | %s"%[id,hz,phase,label,a._action,seen.keys()])
    bad+=1

func key(code:int):
    for press in [true,false]:
        var ev:=InputEventKey.new()
        ev.keycode=code
        ev.physical_keycode=code
        ev.pressed=press
        root.push_input(ev,true)

func step(k:=0,x:=0,z:=0,shift:=false,jog:=false):
    a._key=k
    a._drive(dt,x,z,shift,false,jog)
    seen[a._anim.current_animation]=true

func hold(t:float,x:=0,z:=0,shift:=false,jog:=false):
    for i in roundi(t*hz):step(0,x,z,shift,jog)

func home(lane:=0):
    a.footwork.enabled=a.office
    a.reset_player(lane)
    hold(.1)
    seen.clear()

func ui():
    phase="菜单"
    a.choices.mixed()
    home()
    var pos:Vector3=a.position
    var was:Dictionary=a.choices.selected.duplicate()
    key(KEY_F4)
    expect(paused and menu.visible,"未暂停")
    key(KEY_1)
    key(KEY_DOWN)
    key(KEY_DOWN)
    key(KEY_LEFT)
    expect(menu.draft.run=="company" and a.choices.selected==was,"草稿或切换错误")
    key(KEY_ESCAPE)
    expect(not paused and not menu.visible and a.choices.selected==was,"取消误覆盖")
    key(KEY_F4)
    key(KEY_2)
    key(KEY_RIGHT)
    key(KEY_ENTER)
    expect(not paused and a.choices.selected.front=="scissor","前空翻设置")
    key(KEY_F4)
    key(KEY_1)
    key(KEY_DOWN)
    key(KEY_DOWN)
    key(KEY_LEFT)
    expect(a.position==pos,"打开菜单时角色移动")
    key(KEY_ENTER)
    expect(a.choices.selected.run=="company" and a.choices.selected.front=="scissor","跨页保留")
    key(KEY_T)
    expect(scene.profile==1 and a.choices.selected.front=="scissor","换体型丢失组合")
    key(KEY_T)
    key(KEY_T)
    key(KEY_F4)
    key(KEY_1)
    key(KEY_DOWN)
    key(KEY_F4)
    expect(not paused and not menu.visible,"未退出")
    a.choices.mixed()

func acrobat():
    for entry in [["front","tuck",KEY_Q,"ref_043"],["front","scissor",KEY_Q,"ref_061"],
        ["back","company",KEY_E,"ref_044"],["side","company",KEY_X,"ref_059"],
        ["roll","company",KEY_V,"ref_045"],["dodge","company",KEY_J,"ref_054"]]:
        a.choices.set_one(entry[0],entry[1])
        for sprint in [false,true]:
            phase=entry[3]+(" run" if sprint else " stand")
            home()
            if sprint:hold(.51,0,-1,true)
            var before:Vector3=a.position
            step(entry[2],0,-1 if sprint else 0,sprint)
            var actual:String=a._action
            expect(actual.begins_with(entry[3]),"未进入")
            if entry[0]=="front":
                expect(actual.contains("flow")==sprint,"错误的助跑入口")
            var peak:=0.
            for j in 3*hz:
                if not a._action:break
                step(0,0,-1 if sprint else 0,sprint)
                peak=maxf(peak,a.position.y)
            expect(a._action==&"" and a.is_on_floor() and absf(a.position.y)<.015,"未落地")
            if entry[0]=="front" or entry[0]=="back":
                expect(peak>.7,"高度丢失")
                expect((a.position.z-before.z)*(1 if entry[0]=="back" else -1)>.91,"位移方向错误")
                if sprint and entry[0]=="front":
                    step(0,0,-1,true)
                    expect(a.speed_mps>4.,"丢失续跑")
            hold(.3)
    for lane in [4,5]:
        for button in [KEY_Q,KEY_E]:
            phase="高台 %s %s"%[lane,button]
            home(lane)
            if button==KEY_E:
                a._facing=Vector3.BACK
                a._model.rotation.y=0.
                a._yaw=PI
            step(button)
            expect(a._flight!=null,"未按真实高度适配")
            hold(2.)
            expect(a.is_on_floor() and absf(a.position.y)<.02,"未落地")
    a.choices.mixed()
    home()
    phase="Q → V"
    step(KEY_Q)
    hold(.67)
    step(KEY_V)
    hold(1.7)
    expect("landing_roll" in seen,"触地接滚翻")

func movement():
    phase="移动与低姿态"
    var suite:Dictionary={}
    for page in menu.Choices.PAGES:
        for line in page:suite[line[0]]=line[-1][0]
    a.choices.apply(suite)
    home()
    hold(.12)
    hold(.60,0,-1)
    hold(.31,1,0)
    hold(.35,-1,0)
    hold(.4,0,1)
    hold(.22)
    hold(.6,0,-1,true)
    hold(.52)
    hold(.4,0,-1,false,true)
    for clip in ["ref_001","ref_002","ref_003","ref_004","ref_005","ref_010","ref_011","ref_012","ref_060_old"]:
        expect(clip in seen,"未播放 "+clip)
    home()
    step(KEY_C)
    hold(1.35)
    hold(.6,0,-1)
    hold(.6,1,0)
    hold(.6,-1,0)
    hold(.6,0,1)
    hold(.4)
    step(KEY_C)
    hold(1.35)
    step(KEY_Z)
    hold(1.)
    hold(.6,0,-1)
    hold(.6,0,1)
    hold(.38)
    step(KEY_Z)
    hold(1.)
    step(KEY_SPACE)
    hold(2.3)
    for i in [20,21,22,23,24,25,26,28,29,32,33,17,18,19]:
        expect("ref_%03d"%i in seen,"未播放 R%03d"%i)
    expect(a._pose==a.HEIGHT and a.is_on_floor(),"未回到站姿")

func timings():
    if a.office:a.choices.company()
    else:a.choices.mixed()
    for shift in [false,true]:
        for change in ["stop","reverse","turn"]:
            phase="响应 "+change
            home()
            var start:=0
            for i in roundi(.62*hz):
                step(0,0,-1,shift)
                if not start and a.speed_mps>=(4.9 if shift else 1.65)*.90:start=i+1
            var drift:=0.
            var first:=0
            for i in roundi(.48*hz):
                var pos:Vector3=a.position
                step(0,int(change=="turn"),int(change=="reverse"),shift)
                var v:Vector3=(a.position-pos)/dt
                drift+=maxf(-v.z,0.)*dt
                if first==0 and ((change=="stop" and a.speed_mps<.05) or (change=="reverse" and v.z>.05) or (change=="turn" and v.x>.4 and v.x>1.5*absf(v.z))):
                    first=i+1
            expect(start>0 and start*dt<=(.20 if shift else .1)+dt,"起步缓慢")
            expect(first>0 and first*dt<=(.19 if shift else .093)+dt,"刹停或转向缓慢")
            expect(drift<(.63 if shift else .09),"多余直行 %.4f"%drift)
            if scene.profile==0 and a.fit.override_m==0.:
                print("RESP ",hz," ",shift," ",change," ",roundi(1000.*start*dt)," ms to 90% / ",roundi(first*dt*1000.)," ms response / ",roundi(drift*1000.)," mm")

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    menu=scene.motion_menu
    await physics_frame
    await physics_frame
    if not a.office:ui()
    for i in 3:
        if i>0:scene.choose(i)
        id=scene.body.get_meta("profile")
        if a.office:
            a.choices.company()
            for h in [0.]+a.fit.sizing.heights:
                home()
                expect(a.fit.set_at_rest(a,h),"响应测试身高未切换")
                timings()
        else:
            a.choices.mixed()
            acrobat()
            movement()
            timings()
    if not bad: print("CHOICES_OK hz=",hz," checks=",cases)
    quit(1 if bad else 0)
