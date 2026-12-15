extends SceneTree
## Exercise the actual input, controller, animation clock and skinned soles.
## Positive/negative headings deliberately leave the same edge via Q and E.
var world
var actor
var dt: float
var errors:=0
var count:=0
var slowest:=INF
var worst:=0.

func _initialize():
    var args:=OS.get_cmdline_user_args()
    var hz:=int(args[0]) if args.size() else 60
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func check(ok: bool,why: String):
    if not ok:
        if errors<12:
            push_error(why)
        errors+=1

func tick(key:=0,x:=0,z:=0,run_up:=false):
    actor._key=key
    actor._drive(dt,x,z,run_up)

func place(point: Vector3,facing: Vector3):
    actor.reset_player()
    actor.global_position=point
    actor._facing=facing
    actor._model.rotation.y=atan2(facing.x,facing.z)
    actor._yaw=atan2(-facing.x,-facing.z)
    for n in 3:
        tick()
    check(actor.is_on_floor(),"高台起点没有支撑 "+str(point))

func cross_edge(high: bool,key: int,side: int,fast: bool,roll:=false,change:=false):
    var top:=1.85 if high else 1.20
    var edge:=-2.55 if high else -6.
    var base:=Vector3(4. if high else -4.,top+.001,edge+.24)
    var heading:=Vector3.FORWARD if key in [KEY_Q,KEY_I] else Vector3.BACK
    if key==KEY_X:
        heading=Vector3.LEFT*side
    place(base,heading)
    # A running entry is sampled independently of whether the narrow wall
    # has a long enough runway to reach full sprint from rest.
    if fast:
        actor._exit_pace=4.9
    var title: String="%s %.2f %s%s"%[world.body.get_meta("profile"),top,"run " if fast else "",OS.get_keycode_string(key)]
    tick(key,side)
    var flight=actor._flight
    if not flight:
        check(false,title+" 未规划落差 "+actor.hint)
        return
    var name: String=actor._action
    check(name.begins_with("run_")==fast and absf(flight.drop-top)<.004,title+" 错误的切入或落差")
    var before: Vector3=actor.position
    var previous_speed:=INF
    var landed:=false
    var last_at: float=actor._elapsed
    var sent:=false
    var met_roll:=false
    var did_swap:=false
    var low:=INF
    for i in ceili(4.8/dt):
        var queue: bool=roll and not sent and flight.phase(actor._elapsed)>.67
        sent=sent or queue
        if change and not did_swap and flight.phase(actor._elapsed)>.42:
            check(world.choose((world.profile+1)%3),title+" 半空换模失败")
            did_swap=true
        tick(KEY_V if queue else 0)
        var pos: Vector3=actor.position
        var sole: float=actor._model.global_position.y+actor._sole.lowest(false)
        low=minf(low,sole)
        if actor._action==&"landing_roll":
            met_roll=true
            check(landed and pos.y<.02,title+" 未落地就接滚翻")
        if actor._action==name:
            var at: float=actor._elapsed
            check(absf(at-actor._anim.current_animation_position)<.001,title+" 动画和物理不同步")
            if at<=flight.push:
                check(pos.z>=edge+.08,title+" 还在准备就踏空")
            if last_at>flight.push and at<flight.touch:
                var speed: float=(pos.y-before.y)/dt
                check(speed<previous_speed+.001,title+" 腾空阶段下落减速或二次弹起")
                if pos.y<top and pos.y>.04:
                    check(speed<-2.5,title+" 下落中悬停")
                previous_speed=speed
            if not landed and at>=flight.touch:
                landed=true
                check(pos.y<.035 and sole<.065 and pos.z<edge-.48,title+" 落点或触地姿势错位 "+str([pos,sole]))
                slowest=minf(slowest,-previous_speed)
                check(previous_speed< -5.,title+" 触地前失速")
            if landed:
                check(pos.y<.04,title+" 收势时又浮起")
            var expected: Vector3=actor._start+Basis(Vector3.UP,atan2(heading.x,heading.z))*flight.sample(at)
            worst=maxf(worst,expected.distance_to(pos))
            check(expected.distance_to(pos)<.006,title+" 未通过碰撞体预检 "+str([at,expected,pos]))
            last_at=at
        before=pos
        if actor._action==&"":
            break
    check(landed and actor._action==&"" and actor._flight==null and actor.is_on_floor() and absf(actor.position.y)<.004,title+" 没有落地结束")
    check(low>-.008,title+" 脚底穿过地面 "+str(low))
    check(met_roll==roll,title+" 落地衔接不符")
    count+=1

func run():
    world=load("res://main.tscn").instantiate()
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for index in 3:
        if index:
            check(world.choose(index),"无法换体型")
        for high in [false,true]:
            for fast in [false,true]:
                cross_edge(high,KEY_Q,0,fast)
                cross_edge(high,KEY_I,0,fast)
                cross_edge(high,KEY_E,0,fast)
                cross_edge(high,KEY_X,-1,fast)
                cross_edge(high,KEY_X,1,fast)
            cross_edge(high,KEY_Q,0,false,true)
    cross_edge(true,KEY_Q,0,false,false,true)
    place(Vector3(4,1.851,-2.275),Vector3.FORWARD)
    tick(KEY_U)
    check(actor._action==&"","窄墙上不应凌空做踺子支撑")
    print("DROP_FLIPS_%s hz=%d cases=%d errors=%d slowest=%.2f m/s path_error=%.2f mm"%[
        "OK" if errors==0 else "FAILED",Engine.physics_ticks_per_second,count,errors,slowest,1000.*worst])
    quit(0 if not errors else 1)
