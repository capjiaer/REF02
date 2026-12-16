extends "terrain_sweep.gd"
## Exercise the public requests and live physics, including transitions
## across the last frame of a clip. No virtual wall contacts or snap points.
var prefix:=""
var cases:=0
var peak_shift_rate:=0.
var peak_hip_rate:=0.
var direct:=0
var jumped:=0
var too_high:=0
var local_trials:=0

func shortcut(tag:String,code:int,lane:int,film:=true) -> void:
    stop()
    label=prefix+tag
    key(code,true)
    expect(a.station==lane,"没有到达复测点")
    hold(.25)
    seen.clear()
    cases+=1
    if save and film:capture(prefix+tag)

func place(tag:String,at:Vector3,yaw:float,aim:=0.,film:=true) -> void:
    start(1,prefix+tag,false)
    a.position=at
    a._yaw=deg_to_rad(yaw)
    a._model.rotation.y=a._yaw+PI+deg_to_rad(aim)
    a._facing=a._model.global_basis.z.normalized()
    hold(.25)
    seen.clear()
    cases+=1
    if save and film:capture(prefix+tag)

func turn(keycode:int,forward:int,cap:=false) -> void:
    var name:=("cap" if cap else "face")+("_e" if keycode==KEY_E else "_q")+("_w" if forward else "")
    if cap:place(name,Vector3(4.957,.022,6.3064),-5.9144)
    else:shortcut(name,KEY_F7,a.Office.WALL_FACE)
    var frame:=roundi((.30 if cap else .10)*hz)
    var linked:=false
    var shift:=Vector3.ZERO
    var peak:=0.
    var y:float=a.position.y
    var desired:="ref_044" if keycode==KEY_E else "ref_043"
    for j in roundi(1.55*hz):
        tick(KEY_SPACE if j==0 else (keycode if j==frame else 0),forward)
        if a.air_link.active and not linked:
            expect(String(a.air_link.clip).begins_with(desired),"空中动作不符")
            linked=true
        peak=maxf(peak,a.position.y-y)
        var next:Vector3=a._model.position.slide(Vector3.UP)
        peak_shift_rate=maxf(peak_shift_rate,next.distance_to(shift)*hz)
        shift=next
        if j>hz*.28 and a.is_on_floor() and a._takeoff<=0.:break
    hold(.32)
    stop()
    expect(linked and peak>.51,"正对墙起跳后没能接翻转")
    expect(not a.air_link.active and not a.air_link.armed and a.is_on_floor() and absf(a.position.y-y)<.01,"翻转后未落回原平面")
    expect(a._model.position.slide(Vector3.UP).length()<.005,"收势后残留墙面修正")

func side_mount(right:bool,air:bool,z:float) -> void:
    var main:=is_equal_approx(z,-4.64)
    var film:=main or (is_equal_approx(z,-5.85) and not air)
    var name:=("incline" if main else "grade%d"%roundi(-100.*z))+("_r" if right else "_l")+("_air" if air else "")
    if right:place(name,Vector3(9.3125,.022,z),88.28,8.25,film)
    elif main:shortcut(name,KEY_F9,a.Office.RAMP_SIDE)
    else:place(name,Vector3(4.6875,.022,z),-91.72,8.25,film)
    var rise:float=-.32*(z+1.5)
    if not air and rise>a.surfaces.get_value("ReachUp","max_wall")+.00001:
        tick(KEY_F)
        expect(a.hint.contains("空格") and a.hint.contains("F"),"高沿未提示先跳再抓")
        hold(.4)
        expect(not a.surfaces.active and a.is_on_floor() and a.position.y<.01,"直接抓上了过高的坡沿")
        stop()
        too_high+=1
        return
    if air:jumped+=1
    else:direct+=1
    var entered:=false
    var hip:=sk.find_bone(&"pelvis")
    var before:=sk.to_global(sk.get_bone_global_pose(hip).origin)
    var f:=roundi(.13*hz) if air else 0
    for j in roundi(2.2*hz):
        tick(KEY_SPACE if j==0 and air else (KEY_F if j==f else 0))
        if a.surfaces.active and not entered:
            entered=true
            expect(air==a.surfaces.terrain.entering_from_air and a.surfaces.terrain.top_up.y<.99,"没有测到实际坡面")
        var at:=sk.to_global(sk.get_bone_global_pose(hip).origin)
        peak_hip_rate=maxf(peak_hip_rate,before.distance_to(at)*hz)
        before=at
        if entered and not a.surfaces.active:break
    hold(.32)
    stop()
    var level:float=-.32*(a.position.z+1.5)
    expect(entered and a.is_on_floor() and not a.surfaces.active and absf(a.position.y-level)<.04,"从坡侧攀上后落脚偏移")
    expect(a.position.x>5.45 and a.position.x<8.55,"未站稳在坡上")

func gap_launch(tag:String) -> void:
    match tag:
        "gap_flush":shortcut(tag,KEY_BRACKETLEFT,a.Office.GAP_FLUSH)
        "gap_middle":shortcut(tag,KEY_BRACKETRIGHT,a.Office.GAP_MIDDLE)
        _:
            # At the opposite wall a hand may be closer than the shoe.
            var near:=Vector3(6.66+a._capsule.radius+.001,.016,4.5)
            place(tag,near,90.+(24. if tag=="gap_right" else -24.))
    var head:=sk.find_bone(&"head")
    var hip:=sk.find_bone(&"pelvis")
    var origin:Vector3=a.position
    var side:Vector3=a._facing.cross(Vector3.UP)
    var inverted:=false
    var contact:=false
    for j in roundi(1.38*hz):
        tick(KEY_E if j==0 else 0)
        if j==0 or (not a._flight and not contact):
            a.recent.record(a,dt)
            if not a._flight:contact=true
        if sk.get_bone_global_pose(head).origin.y<sk.get_bone_global_pose(hip).origin.y-.15:inverted=true
    stop()
    var result:Dictionary=a.recent.last_flip()
    expect(inverted and seen.has("ref_044") and result.get("result","")=="已接入" and not result.has("exit"),"夹缝后翻提前中断")
    var tread:=Rect2(7.84,3.30,3.32,2.4).grow(-a._capsule.radius)
    expect(a.is_on_floor() and absf(a.position.y-.87)<.01 and
        tread.has_point(Vector2(a.position.x,a.position.z)),"夹缝后翻未落上矮台")
    expect(absf((a.position-origin).dot(side))<.01,"夹缝后翻横向改道")

func late_contact() -> void:
    shape(Vector3.UP*(BASE-.25),Vector3(8.,.5,8.))
    place("late_face",Vector3.UP*(BASE+.022),0.,0.,false)
    tick(KEY_E)
    a.recent.record(a,dt)
    hold(.27)
    # A new obstacle enters after launch. A real contact must interrupt
    # the turn, and its coordinates survive deletion of the shape.
    var wall:=shape(Vector3(0.,BASE+1.9,a.position.z+a._capsule.radius+.18),Vector3(5.,3.8,.1))
    var face:float=wall.position.z-.05
    for j in hz:
        tick()
        a.recent.record(a,dt)
    clear_shapes()
    var result:Dictionary=a.recent.last_flip()
    var impact:Dictionary=result.get("impact",{})
    expect(result.get("exit","")=="碰撞后收势" and impact.get("phase","")=="空中","延迟反馈遗漏实际碰撞")
    if not impact.is_empty():
        expect(absf(impact.position_m[2]-face)<.015 and impact.normal[2]<-.95 and impact.clip_seconds>.27,"碰撞快照坐标或动作时刻错误")
    a.recent.offset=hz
    expect(not a.recent.last_flip().has("impact"),"碰撞信息出现在接触前的帧")
    a.recent.offset=0

func check_dimensions() -> void:
    # The bank overwrites rotations but not scale. A single action can
    # hide a tiny scale change that grows after many IK passes.
    var worst:=0.
    for b in sk.get_bone_count():
        worst=maxf(worst,sk.get_bone_pose_scale(b).distance_to(sk.get_bone_rest(b).basis.get_scale()))
    expect(worst<.00001,"关节长度或比例发生变化 "+str(worst))

func climb(tag:String,film:=true) -> void:
    # Start with a real grab and climb; do not seed a fake airborne state.
    if a.office:shortcut(tag,KEY_F11,a.Office.CLIMB_START,false)
    else:
        start(6,prefix+tag,false)
        hold(.25)
        cases+=1
        local_trials+=1
    tick(KEY_F)
    hold(.93)
    for j in 3*hz:
        if a.position.y>1.62:break
        tick(0,-1)
    hold(.10)
    expect(a.practice.active and a._action==a.practice.CLING and a.position.y>1.61,"没爬到测试高度")
    seen.clear()
    if save and film and a.office:capture(prefix+tag)

func release() -> void:
    tick(KEY_F)
    expect(a._action==a.practice.LET_GO,"F 未松手")
    a.recent.record(a,dt)

func regrip() -> void:
    var y:float=a.position.y
    tick(KEY_F)
    a.recent.record(a,dt)
    expect(a.practice.active and a._action==a.practice.GRAB and a.practice.climb_state(a)=="重新抓墙","在范围内未抓回原墙")
    hold(.20)
    expect(a.position.y<=y+.001 and a.practice.active,"重新抓墙后获得额外高度或脱落")
    var gap:float=a.position.z-a.practice.box.end.z
    expect(absf(gap-a.practice.CLIMB_GAP*a.body_scale)<.002,"抓回墙面的距离错误")

func descent() -> void:
    climb("regain")
    var start_y:float=a.position.y
    for delay in [.05,.25,.31,.31]:
        release()
        hold(delay)
        regrip()
    var trace:Array=a.recent.wall_sequence()
    expect(trace.size()==8 and trace[-1].state=="重新抓墙","速降反馈缺少松手或再抓")
    a.recent.offset=1
    expect(a.recent.wall_sequence()[-1].state=="松手下落","回看包含将来的抓取")
    a.recent.offset=0
    var y:float=a.position.y
    expect(y<start_y-.55 and y>.12,"连续抓放高度不合理")
    hold(.17,-1)
    expect(a.position.y>y+.05,"抓回后不能及时继续上攀")
    hold(.3)
    stop()

    climb("late")
    release()
    hold(.55)
    expect(not a.practice.active and a.practice.recovering and not a.is_on_floor(),"离墙动作结束后没有继续下落")
    regrip()
    hold(.52)
    expect(a._action==a.practice.CLING,"下落中重新抓取后没有保持")
    stop()

    climb("kick")
    tick(KEY_SPACE)
    var still_free:=true
    var pressed:=0
    for j in roundi(hz*1.75):
        if a.is_on_floor():break
        var press:=j%maxi(2,roundi(.08*hz))==0
        if press:pressed+=1
        tick(KEY_F if press else 0,-1)
        still_free=still_free and not a.practice.active and not a.surfaces.active
    hold(.32)
    stop()
    expect(pressed>=3 and still_free and a.is_on_floor() and not a.practice.active and not a.surfaces.active,"蹬离途中按 F 重新吸墙或落地后补抓")
    tick(KEY_F)
    expect(a.practice.active,"落地后抓墙能力没有恢复")

func lost_contact() -> void:
    climb("far",false)
    release()
    hold(.55)
    a.position.z+=1.5
    tick(KEY_F)
    hold(.38)
    expect(a.is_on_floor() and not a.practice.active and not a.surfaces.active,"超出抓距后被拉回")
    climb("hands_off",false)
    release()
    hold(1.)
    expect(a.is_on_floor() and not a.practice.active,"没再按 F 就自动抓回")
    expect(a.recent.wall_sequence().size()==1,"重置没有清掉上次攀爬记录")

func corner() -> void:
    for side in [-1,1]:
        place("corner",Vector3(7.2336,.022,5.1057),-174.5006,0.,false)
        tick(KEY_X,0,false,side)
        a.recent.record(a,dt)
        var report:Dictionary=a.recent.last_flip()
        expect(a._blocked>0. and a._obstruction.contains("受阻") and a._obstruction.contains("帧"),"狭缝侧翻未指出碰撞部位和区间")
        expect(report.get("result","")==a._obstruction,"侧翻反馈和屏幕不一致")

func jump_release() -> void:
    place("jump_release",Vector3(-6.,.022,-7.52),0.,0.,false)
    tick(KEY_SPACE)
    hold(.21)
    tick(KEY_F)
    hold(.20)
    expect(a._action==a.practice.GRAB,"跳接抓墙")
    release()
    hold(.18)
    regrip()
    tick(KEY_SPACE)
    tick(KEY_F)
    expect(not a.practice.active and a.practice.recovering,"再抓后立即蹬离仍可抓回")
    hold(1.6)
    expect(a.is_on_floor() and not a.practice.active,"蹬离后未落地")

func pocket() -> void:
    # A free capsule alone is insufficient. Even a second shape on the
    # front wall's static body must block the space reserved behind us.
    for mode in ["open","back","sibling","roof"]:
        for k in [KEY_Q,KEY_E]:
            shape(Vector3.UP*(BASE-.20),Vector3(8.,.4,8.))
            var wall:=shape(Vector3(0.,BASE+1.95,-.715),Vector3(4.,3.9,.20))
            if mode=="back":shape(Vector3(0.,BASE+1.9,1.),Vector3(4.,3.8,.18))
            if mode=="sibling":add_box(wall,Vector3(0.,-.05,1.715),Vector3(4.,3.8,.18))
            if mode=="roof":shape(Vector3(0.,BASE+2.6,0.),Vector3(5.,.2,6.))
            place(mode,Vector3(0.,BASE+.022,0.),0.,0.,false)
            tick(KEY_SPACE)
            if mode=="roof":expect(a._takeoff<=0. and a._blocked>0. and not a.air_link.armed,"低顶不应放行完整起跳")
            var linked:=false
            var airborne:=false
            for i in roundi(hz*1.2):
                tick(k if i==roundi(.11*hz) else 0)
                linked=linked or a.air_link.active
                airborne=airborne or a.position.y>BASE+.16
            expect(airborne==(mode!="roof") and linked==(mode=="open"),"前后墙或低顶干扰了空中翻转判定")
            expect(a.is_on_floor() and absf(a.position.y-BASE)<.01 and not a.practice.active,"起跳没有正常收势")
            clear_shapes()

func obstructed_catch() -> void:
    climb("covered",false)
    release()
    hold(.37)
    # A newly interposed solid leaves the target within linear reach
    # but obstructs the ray. Never grab through it or queue F for later.
    shape(Vector3(-6.,1.77,-8.23),Vector3(1.4,3.2,.04))
    tick(KEY_F)
    expect(a._action==a.practice.LET_GO,"隔着实体抓墙")
    clear_shapes()
    hold(.10)
    expect(a._action==a.practice.LET_GO,"未重新按键就吸回墙面")
    regrip()

func real_course() -> void:
    var args:=OS.get_cmdline_user_args()
    if "first" in args and id!="dragonkin":return
    a.choices.company()
    a.footwork.enabled=true
    if save:
        var names:=[]
        for bone in sk.get_bone_count():names.append(sk.get_bone_name(bone))
        var file:=FileAccess.open(folder+"/"+id+".json",FileAccess.WRITE)
        file.store_string(JSON.stringify(names))
        file.close()
    for h in [0.,1.20,1.35,1.50,1.65,1.80]:
        if "native" in args and h>0.:continue
        prefix="t%d_"%roundi(h*100.)
        start(1,"fit",false)
        if h>0.:expect(a.fit.set_at_rest(a,h),"切换身高失败")
        if "wallonly" not in args:
            for tag in ["gap_flush","gap_middle","gap_right","gap_left"]:gap_launch(tag)
            if h==0.:late_contact()
            if "gaponly" in args:continue
            for k in [KEY_Q,KEY_E]:
                turn(k,0)
                turn(k,-1)
                turn(k,0,true)
            for z in [-2.25,-2.90,-3.70,-4.64,-5.40,-5.85,-6.08]:
                for right in [false,true]:
                    for air in [false,true]:side_mount(right,air,z)
        if "edgesonly" not in args:
            descent()
            if h==0.:
                lost_contact()
                jump_release()
                obstructed_catch()
                pocket()
        if h==0. and id=="dragonkin":corner()
        check_dimensions()
    if "edgesonly" not in args and "gaponly" not in args:
        scene.switch_course()
        a.choices.apply({})
        for h in [0.,1.20,1.35,1.50,1.65,1.80]:
            if "native" in args and h>0.:continue
            prefix="local%d_"%roundi(h*100.)
            start(6,"local_fit",false)
            a.fit.apply(a,h)
            descent()
        a.choices.company()
        scene.switch_course()
    if id=="man":
        print("CONTACT_TEST hz=",hz," cases=",cases," direct=",direct," jumped=",jumped,
            " too_high=",too_high," local=",local_trials," shift=%.3f hip=%.3f errors=%d"%[peak_shift_rate,peak_hip_rate,errors])
    print("CONTACT_BODY ",id," hz=",hz," cases=",cases," max_shift=%.3f max_hip=%.3f errors=%d"%[peak_shift_rate,peak_hip_rate,errors])
