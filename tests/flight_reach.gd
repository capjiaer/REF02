extends "terrain_sweep.gd"
## Measure the live controller, not just the stored trajectory. Standing,
## walking and running all start at the same point in each comparison.
var side_count:=0
var drop_count:=0
var drop_guards:=0
var pairs:=0
var retained:=0
var limits:=0
var side_error:=0.
var crest_error:=0.
var gain_error:=0.
var peak_duration:=0.
var head_index:int
var hip_index:int
var size_cm:=0
var level_jump:=0.

func prepare(tag:String,mode:int):
    start(1 if a.office else 0,tag,false)
    hold(.12)
    if mode:hold(.60,-1,mode==2)

func inverted() -> bool:
    return sk.get_bone_global_pose(head_index).origin.y<sk.get_bone_global_pose(hip_index).origin.y-.12

func side(sign_x:int,run:bool):
    var code:=&"ref_058" if sign_x<0 else &"ref_059"
    prepare("side_%s_%s_%s_%d"%[a.office,run,code,roundi(a.fit.height*100)],2 if run else 0)
    if save and a.office:capture("side%d_%s_%s"%[size_cm,"run" if run else "stand",code])
    var start_pos:Vector3=a.position
    var raw:PackedVector3Array=a._anim.get_animation(code).get_meta("trajectory")
    var original:=raw.duplicate()
    var cells:Dictionary=a.choices.cells.turn_span(code)
    var back:PackedVector3Array=a._anim.get_animation(&"ref_044").get_meta("trajectory")
    var ref:Dictionary=a.choices.cells.turn_span(&"ref_044")
    var distance:float=back[ref.first].distance_to(back[ref.limit])
    var rise:=0.
    for p in back:rise=maxf(rise,p.y)
    var total_move:=absf(raw[cells.first].x)+distance+absf(raw[-1].x-raw[cells.limit].x)
    var flipped:=false
    var started:=false
    var highest:=0.
    var air:=0.
    var done:=false
    for t in roundi(2.25*hz):
        tick(KEY_X if t==0 else 0,0,false,sign_x if not t else 0)
        if a._action==code and not started:
            started=true
            a.recent.record(a,dt)
            expect(a._flight!=null and a._flight.matched() and a.recent.last_flip().get("matched_turn",false),"空旷处没有采用长侧翻")
        flipped=flipped or inverted()
        var h:float=a.position.y-start_pos.y
        highest=maxf(highest,h)
        if h>.005:air+=dt
        if started and a._action==&"":
            done=true
            break
    stop()
    var shift:Vector3=a.position-start_pos
    var error:=absf(sign_x*shift.x-total_move)
    side_error=maxf(side_error,error)
    crest_error=maxf(crest_error,absf(highest-rise))
    var duration:=absf(air-(ref.limit-ref.first)/60.)
    peak_duration=maxf(peak_duration,duration)
    if error>.003 or absf(highest-rise)>.008 or duration>1.6*dt or not flipped:
        print("SIDE_DIFF ",label," ",shift," vs ",total_move," peak=",highest," vs ",rise," air=",air," inverted=",flipped)
    expect(started and done and flipped and a.is_on_floor(),"侧翻未完整倒置、落稳")
    expect(error<.003 and absf(shift.z)<.003 and absf(shift.y)<.004,"侧翻位移或方向")
    expect(absf(highest-rise)<.008 and duration<1.6*dt,"侧翻腾空高度或时长")
    expect(a._anim.get_animation(code).get_meta("trajectory")==original,"污染了源动作")
    side_count+=1

# The neighbouring tread is higher. Its corner falls between the hand
# at takeoff and the head on descent. Mirror both the corner and input.
func side_drop(dir:int):
    var code:=&"ref_058" if dir<0 else &"ref_059"
    start(1,"side%d_drop_%s"%[size_cm,code],false)
    a.position=Vector3(11.51,.841,-8.50-dir*.574)
    var yaw:=deg_to_rad(-90.+14.5*dir)
    var face:=Vector3.BACK.rotated(Vector3.UP,yaw)
    var axis:Vector3=-dir*Vector3.UP.cross(face)
    a._facing=face
    a._yaw=yaw-PI
    a._model.rotation.y=yaw
    hold(.23)
    expect(a.is_on_floor(),"白阶起点")
    if save:capture(label)
    var origin:Vector3=a.position
    tick(KEY_X,0,false,-1 if dir<0 else 0)
    a.recent.record(a,dt)
    var decision:Dictionary=a.recent.last_flip()
    var started:bool=a._action==code and decision.get("matched_turn",false)
    var flipped:=false
    var drift:=0.
    var interrupted:=false
    for t in range(1,2*hz):
        tick()
        flipped=flipped or inverted()
        interrupted=interrupted or a._carry_fall
        drift=maxf(drift,absf((a.position-origin).dot(face)))
    stop()
    expect(started and absf(decision.get("drop_m",0.)-.84)<.003,"侧翻误判台角")
    expect(flipped and not interrupted and a._action==&"" and a.is_on_floor(),"未完整翻转落稳")
    expect(drift<.003 and (a.position-origin).dot(axis)>2.3 and absf(a.position.y)<.003,"偏离侧翻方向或未到下层")
    drop_count+=1

func drop_guard(kind:String):
    # A low landing beyond a 1.43 m takeoff platform. Change the world
    # after the last plant to exercise physical contact during playback.
    shape(Vector3(1.43-3.,BASE-.25,0.),Vector3(6.,.50,6.))
    var end:=2.41 if kind=="narrow" else 6.
    shape(Vector3(end-6.,BASE-.84-.25,0.),Vector3(12.,.50,6.))
    if kind=="beam":
        shape(Vector3(1.23,BASE+a._capsule.height+.70,0.),Vector3(.42,.06,6.))
    obstacle_start("drop_"+kind)
    tick(KEY_X)
    a.recent.record(a,dt)
    var decision:Dictionary=a.recent.last_flip()
    if kind in ["narrow","beam"]:
        expect(a._action==&"ref_059" and not decision.get("matched_turn",true) and decision.has("long_obstruction"),"落点过短或有梁时未退回短版")
        hold(1.6)
        expect(a._action==&"" and a.is_on_floor() and absf(a.position.y-BASE)<.003,"短版未在原平台落稳")
    else:
        expect(decision.get("matched_turn",false),"空旷下层未触发长侧翻")
        var changed:=false
        for t in 2*hz:
            if a._action==&"":break
            if not changed and a._flight and a._elapsed>a._flight.push+.1:
                if kind=="vanish":solids.pop_back().free()
                else:shape(Vector3(1.94,BASE+1.,0.),Vector3(.1,4.,7.))
                changed=true
            tick()
            a.recent.record(a,dt)
        var result:Dictionary=a.recent.last_flip()
        if kind=="vanish":
            expect(changed and a._carry_fall and a.velocity.x>0. and a.velocity.y<0.,"支撑消失未接下落")
        else:
            expect(changed and result.has("impact") and a.position.x<1.89,"未在新出现的墙前收势")
    clear_shapes()
    drop_guards+=1

func leap(mode:int,turn:bool,release:bool,x:int) -> Dictionary:
    var tag:="leap_%s_%s_%s_%s_%d_%d"%[a.office,mode,release,turn,roundi(a.fit.height*100),x]
    if x:
        start(1,tag,false)
        for n in roundi(.65*hz):tick(0,-1 if mode else 0,false,x)
    else:prepare(tag,mode)
    var start_pos:Vector3=a.position
    var left:=false
    var done:=false
    var linked:=false
    var once:=0.
    var flipped:=false
    var path:=PackedVector3Array()
    var before:=0
    var fire:=roundi((.28 if x else .14)*hz)
    for t in roundi(1.55*hz):
        var keycode:=KEY_SPACE if not t else (KEY_Q if turn and t==fire else 0)
        tick(keycode,-1 if mode and not (release and t>0) else 0,mode==2,x)
        path.append(a.position-start_pos)
        if not a.is_on_floor():left=true
        if a.air_link.active and not linked:
            linked=true
            before=t
            once=a.air_link.gain
        flipped=flipped or inverted()
        if left and a.is_on_floor():
            done=true
            break
    expect(done and linked==turn and flipped==turn and not a.air_link.active and a.air_link.gain==0.,"起跳或收势")
    expect(absf(path[-1].y)<.003,"平地跳跃落地时脚底偏离地面")
    return {"path":path,"end":path[-1].slide(Vector3.UP),"v":a.velocity,"gain":once,"through":before}

func pair(mode:int,release:=false,x:=0):
    var base:=leap(mode,false,release,x)
    if mode==2 and not release and a.office:level_jump=-base.end.z
    var combo:=leap(mode,true,release,x)
    var axis:Vector3=base.end.normalized() if x else Vector3.FORWARD
    var expected:float=.20*base.end.length() if mode or x else .38*a.body_scale
    var diff:float=(combo.end-base.end).dot(axis)
    var speed_error:float=base.v.distance_to(combo.v)
    var worst:=0.
    for j in mini(combo.path.size(),base.path.size()):
        var delta:Vector3=combo.path[j]-base.path[j]
        if j>combo.through:delta=delta.slide(axis)
        worst=maxf(worst,delta.length())
    gain_error=maxf(gain_error,absf(diff-expected))
    if absf(diff-expected)>.003 or worst>.003 or speed_error>.02:
        print("LEAP_DIFF ",label," ",base.end,"/",combo.end," vs ",expected," v=",base.v,"/",combo.v," drift=",worst)
    expect(combo.path.size()==base.path.size() and worst<.003,"接入前、横向、竖直轨迹或落地时机")
    expect(absf(diff-expected)<.003 and absf(combo.gain-diff)<.003,"平地飞跃增程不符")
    expect(speed_error<.02,"落地残留额外速度")
    pairs+=1

func obstacle_start(tag:String):
    start(1,tag,false)
    a.position=Vector3.UP*(BASE+.014)
    hold(.19)
    expect(a.is_on_floor(),"离地测试场起点")

func restricted(kind:String):
    var raw:PackedVector3Array=a._anim.get_animation(&"ref_059").get_meta("trajectory")
    var short_move:=absf(raw[-1].x)
    var floor_end:=short_move+.23 if kind=="edge" else 6.
    shape(Vector3(floor_end-6.,BASE-.25,0.),Vector3(12.,.5,10.))
    var top:float=BASE+a._capsule.height
    if kind=="wall":
        shape(Vector3(short_move+.74,BASE+1.9,0.),Vector3(.14,3.8,8.))
    elif kind=="beam":
        shape(Vector3(1.,top+.65,0.),Vector3(.60,.20,6.))
    elif kind=="low":
        shape(Vector3(0.,top+.28,0.),Vector3(7.,.20,6.))
    obstacle_start(kind)
    tick(KEY_X)
    a.recent.record(a,dt)
    if kind=="low":
        expect(a._action==&"" and a._blocked>0. and a._obstruction.contains("受阻") and a._obstruction.contains("帧"),"低顶仍启动侧翻或未指出阻挡位置")
        expect(a.recent.last_flip().get("result","")==a._obstruction,"侧翻受阻记录不同步")
    else:
        expect(a._action==&"ref_059" and not a.recent.last_flip().get("matched_turn",true),"空间紧张时应回退原侧翻")
        retained+=1
    hold(1.53)
    var x:=0. if kind=="low" else short_move
    expect(absf(a.position.x-x)<.003 and a.is_on_floor() and a._action==&"","回退后动作没有完成")
    clear_shapes()
    limits+=1

func platform(extended:bool):
    # Two equal islands. Only one of the two ranges has support.
    shape(Vector3(0.,BASE-.25,0.),Vector3(6.,.5,12.))
    obstacle_start("far_island" if extended else "near_island")
    hold(.68,-1,true)
    var p:Vector3=a.position
    clear_shapes()
    var target:=level_jump*(1.20 if extended else 1.)
    shape(Vector3(0.,BASE-.25,p.z+4.),Vector3(6.,.5,10.))
    shape(Vector3(0.,BASE-.25,p.z-target),Vector3(6.,.5,.81))
    var turned:=false
    var upside_down:=false
    var bonus:=0.
    var lifted:=false
    for n in roundi(hz*1.35):
        tick(KEY_SPACE if n==0 else (KEY_Q if n==roundi(hz*.12) else 0),-1,true)
        if not a.is_on_floor():lifted=true
        if a.air_link.active:
            turned=true
            bonus=a.air_link.gain
        upside_down=upside_down or inverted()
        if lifted and a.is_on_floor():break
    expect(turned and upside_down and (bonus>.50 if extended else bonus==0.),"未选中有支撑的飞跃距离")
    expect(a.is_on_floor() and absf(a.position.y-BASE)<.003 and absf(p.z-a.position.z-target)<.03,"未落在唯一可站的平台")
    clear_shapes()
    limits+=1

func real_course():
    head_index=sk.find_bone(&"head")
    hip_index=sk.find_bone(&"pelvis")
    a.choices.company()
    for courtyard in [true,false]:
        if a.office!=courtyard:scene.switch_course()
        a.footwork.enabled=courtyard
        for h in [0.,1.20,1.35,1.50,1.65,1.80]:
            if "fast" in OS.get_cmdline_user_args() and h!=0.:continue
            size_cm=roundi(100.*h)
            start(1,"setup",false)
            if courtyard:expect(a.fit.set_at_rest(a,h),"切换身高")
            else:a.fit.apply(a,h)
            for run in [false,true]:
                for dir in [-1,1]:side(dir,run)
            for mode in 3:pair(mode)
            pair(2,true)
            if courtyard:
                # Diagonal sweeps once missed a flat floor on the contact tick.
                pair(0,false,1)
                pair(1,false,1)
                for lane in ["wall","beam","edge","low"]:restricted(lane)
                for extended in [false,true]:platform(extended)
                for dir in [-1,1]:side_drop(dir)
                for kind in ["narrow","beam","vanish","late"]:drop_guard(kind)
    a.fit.apply(a,0.)
    if not a.office:scene.switch_course()
    a.footwork.enabled=true
    print("REACH_PROFILE ",id," ",side_count," ",pairs," errors=",errors)
    if id=="man":
        var sizes:=1 if "fast" in OS.get_cmdline_user_args() else 6
        expect(retained==9*sizes and limits==18*sizes,"未覆盖长短侧翻和孤台落地")
        expect(drop_count==6*sizes and drop_guards==12*sizes,"未覆盖落差侧翻")
        print("FLIGHT_REACH hz=%d drops=%d guards=%d sides=%d pairs=%d limits=%d retained=%d distance_mm=%.3f peak_mm=%.3f time_ms=%.3f gain_mm=%.3f errors=%d"%[hz,drop_count,drop_guards,side_count,pairs,limits,retained,side_error*1000.,crest_error*1000.,peak_duration*1000.,gain_error*1000.,errors])
