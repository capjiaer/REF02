extends "course_driver.gd"
## Measure flat-ground displacement and the actual animation clock. All
## directions share a walk reference, including diagonal and camera strafes.
var samples:=0
var worst:=0.
var drift:=0.
var lowest:=INF
var crawl_ticks:=0
var interrupted:=0
var passage_count:=0
var wing_step:=0.

func check_support(moving:bool):
    var contact:float=sk.global_position.y+a._sole.lowest(true)*a.fit.ratio
    lowest=minf(lowest,contact)
    if moving and a._anim.current_animation==&"ref_027":interrupted+=1
    crawl_ticks+=1

func cycle(keycode:int,ratio:float,walk:float) -> void:
    start(1,"基准步速",false)
    tick(keycode)
    hold(1.45)
    var stance:float=a.DUCK if keycode==KEY_C else a.PRONE
    expect(a._pose==stance and a._action==&"","未进入低姿")
    var origin:Vector3=a.position
    for direction in [Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT,Vector2i(-1,-1),Vector2i(1,1)]:
        label="%s %s %s %s cm=%d"%["公司场" if a.office else "本地场",a.choices.selected.sneak,"潜行" if keycode==KEY_C else "匍匐",direction,roundi(a.fit.height*100)]
        var sprint:bool=direction.x!=0
        for i in roundi(.36*hz):
            tick(0,direction.y,sprint,direction.x)
            if keycode==KEY_Z:check_support(true)
        var first:Vector3=a.position
        var from:float=a._anim.current_animation_position
        var clip:String=a._anim.current_animation
        var time:=roundi(.28*hz)
        var elapsed:=0.
        for i in time:
            tick(0,direction.y,sprint,direction.x)
            elapsed+=fposmod(a._anim.current_animation_position-from,a._anim.current_animation_length)
            from=a._anim.current_animation_position
        var move:Vector3=a.position-first
        var speed:=move.slide(Vector3.UP).length()/(time*dt)
        var error:=absf(speed-walk*ratio)
        worst=maxf(worst,error)
        expect(error<.001 and move.normalized().dot(Vector3(direction.x,0.,direction.y).normalized())>.999,"实际 %.5f 目标 %.5f"%[speed,walk*ratio])
        var anim:Animation=a._anim.get_animation(clip)
        var step_m:float=elapsed*anim.get_meta("speed_mps")*a.fit.ratio
        var delta:=absf(step_m-move.slide(Vector3.UP).length())
        drift=maxf(drift,delta)
        expect(a._anim.current_animation==clip and delta<.001,"动画周期与路程不符 %s %.4f / %.4f"%[clip,step_m,move.length()])
        samples+=1
    for i in roundi(.26*hz):
        tick()
        if keycode==KEY_Z:check_support(false)
    expect(a.is_on_floor() and a.speed_mps<.015 and a._pose==stance,"松开未停稳")
    expect(origin.distance_to(a.position)<.4,"相反方向距离不匹配")

func passage():
    start(5,"5 号通道 %s %d cm"%[a.choices.selected.crawl,roundi(a.fit.height*100)],false)
    tick(KEY_Z)
    hold(1.35)
    hold(2.62,-1)
    expect(a.position.z<5.2 and a.is_on_floor(),"匍匐被挡在通道外")
    tick(KEY_Z,-1)
    expect(a._pose==a.PRONE and a._goal==0.,"顶板下起身")
    # Reversing under the roof captures a pose with the wing fold already
    # applied. Measure wing roots after the new contact pass.
    var previous:Dictionary[int,Quaternion]={}
    for i in roundi(1.06*hz):
        tick(0,-1 if i<roundi(.39*hz) else 1)
        for wing in a._wings:
            var bone:int=wing._bone
            var q:=sk.get_bone_global_pose(bone).basis.orthonormalized().get_rotation_quaternion()
            if previous.has(bone):
                wing_step=maxf(wing_step,rad_to_deg(previous[bone].angle_to(q)))
            previous[bone]=q
    hold(1.38,1)
    expect(a.position.z>6.50 and a._pose==a.PRONE,"未能倒退出通道")
    passage_count+=1

func real_course():
    var args:=OS.get_cmdline_user_args()
    if "first" in args and id!="dragonkin":return
    passage_count=0
    wing_step=0.
    for company in [true,false]:
        for courtyard in [true,false]:
            if a.office!=courtyard:scene.switch_course()
            if company:a.choices.company()
            else:a.choices.apply({})
            a.footwork.enabled=courtyard
            for h in [0.,1.2,1.35,1.5,1.65,1.80]:
                if h and "native" in args:continue
                start(1,"walk",false)
                if courtyard:expect(a.fit.set_at_rest(a,h),"未切换身高")
                else:a.fit.apply(a,h)
                hold(.55,-1)
                var start:Vector3=a.position
                var ticks:=roundi(.33*hz)
                for i in ticks:tick(0,-1)
                var walk:float=(start.z-a.position.z)/(ticks*dt)
                expect(absf(walk-float(a._anim.get_animation(&"walk").get_meta("speed_mps")))<.001,"未得到稳态步速")
                cycle(KEY_C,.80,walk)
                cycle(KEY_Z,.70,walk)
                if courtyard:passage()
    a.fit.apply(a,0.)
    if not a.office:scene.switch_course()
    a.choices.company()
    expect(lowest>=-.0005 and crawl_ticks>0 and interrupted==0,"匍匐换向时支撑点穿地或短暂切到待机")
    expect(passage_count==12,"未覆盖两个动作库和六档身高的通道进退")
    expect(wing_step<12.*120./hz,"匍匐换向时翼根转角过大")
    print("LOW_PASSAGE ",id," count=",passage_count," max_wing_deg=",wing_step)
    print("CRAWL_BLEND ",id," frames=",crawl_ticks," min_mm=",lowest*1000.," interrupted=",interrupted)
    if id=="man":print("LOW_GAITS hz=%d samples=%d speed_error=%.6f stride_error=%.6f errors=%d"%[hz,samples,worst,drift,errors])
