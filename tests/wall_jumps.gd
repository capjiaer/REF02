extends SceneTree
## Press Space before, during and after the approach brake. Testing only the
## nearest and furthest positions misses the two-foot handoff in mid-stride.
const AT_CS:=[0,8,14,17,20,22,24,25,26,27,28,29,30,31,32,33,34,35,36,37,39,42,46,49,55,68,75,95]
var a
var lab
var hz:=60
var dt:=1./60.
var errors:=0
var count:=0
var label:=""
var context:=""
var slowest:=0.
var min_floor:=INF
var max_lift:=0.
var last_contact:=0.

func _initialize() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func check(ok:bool,why:String) -> void:
    if ok:return
    if errors<12:push_error("%s %s"%[context,why])
    errors+=1

func settle(seconds:float) -> void:
    for j in roundi(seconds*hz):
        a._key=0
        a._drive(dt,0,0,false)

func attempt(h:float,lane:int,cs:int) -> void:
    a.reset_player(lane)
    check(not a._bridge.busy() and not a.air_link.armed and not a.air_link.active,"复位残留动作")
    settle(.08)
    context="%s %.0f cm / %d Hz / station %d / %.2f s"%[label,100.*h,hz,lane,.01*cs]
    check(is_equal_approx(a.fit.height,h),"身高被重置")
    var first:=roundi(hz*cs*.01)
    var gap:=INF
    var launch:=-1.
    var rise:=0.
    var toe:=0.
    var lift:=0.
    for n in first+roundi(.56*hz)+1:
        a._key=KEY_SPACE if n==first else 0
        a._drive(dt,0,-1,true)
        var y:float=a.position.y
        var floor_y:float=y+a._sole.lowest(false)*a.fit.ratio+a._model.position.y
        gap=minf(gap,floor_y)
        lift=maxf(lift,a._model.position.y)
        if n<first:continue
        if y>.015:
            if launch<0.:launch=(n-first)*dt
            rise=maxf(rise,y)
        elif launch<0.:
            toe=floor_y
        if y>.75:break
    check(launch>=0. and launch<=a.PRELOAD_TIME+dt+.001 and rise>.32,"吞跳或延迟 %.3f s"%launch)
    check(gap>=0.,"穿地 %.2f mm"%(gap*1000.))
    check(toe<=.05,"离地前提前缩腿 %.2f mm"%(toe*1000.))
    check(lift<.065,"整体抬升过大 %.2f mm"%(lift*1000.))
    slowest=maxf(slowest,launch)
    min_floor=minf(min_floor,gap)
    max_lift=maxf(max_lift,lift)
    last_contact=maxf(last_contact,toe)
    count+=1

func run() -> void:
    lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    a=lab.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    for i in 3:
        if i:lab.choose(i)
        label=lab.body.get_meta("profile")
        a.choices.company()
        a.footwork.enabled=true
        for h in a.fit.sizing.heights:
            a.reset_player(1)
            settle(.20)
            if not a.fit.set_at_rest(a,h):
                check(false,"身高设置失败")
                continue
            for lane in [2,3,4,5]:
                for cs in AT_CS:attempt(h,lane,cs)
    check(count==1680,"起跳组合有遗漏")
    print("WALL_INPUT hz=%d count=%d launch=%.3fs min=%.3fmm lift=%.2fmm preflight=%.2fmm errors=%d"%[
        hz,count,slowest,min_floor*1000.,max_lift*1000.,last_contact*1000.,errors])
    if not errors:print("WALL_INPUT_OK")
    quit(1 if errors else 0)
