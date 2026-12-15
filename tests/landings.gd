extends SceneTree
## Level-ground counterparts to drop_flips.gd. Measure the skinned soles,
## independently of whether the character capsule still needs separation.
var hz:=60
var dt:=1./60.
var world
var actor
var count:=0
var failures:=0
var minimum:=INF
var lowest_touch:=INF
var highest_touch:=-INF

func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    if not args.is_empty():
        hz=int(args[0])
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    _run.call_deferred()

func _step(forward:=false,fast:=false,key:=0) -> void:
    actor._key=key
    actor._drive(dt,0,-1 if forward else 0,fast)

func _jump(x: float,pace: int,keep: bool) -> void:
    actor.reset_player()
    actor.position.x=x
    for i in 5:
        _step()
    if pace:
        for i in roundi(.60*hz):
            _step(true,pace==2)
    _step(pace>0,pace==2,KEY_SPACE)
    var family: String=["jump_","walk_jump_","run_jump_"][pace]
    var airborne:=false
    var touched:=false
    var correct_clip:=false
    var low:=INF
    var first:=INF
    for i in 3*hz:
        _step(keep and pace>0,keep and pace==2)
        airborne=airborne or not actor.is_on_floor()
        if not airborne:
            continue
        var gap: float=1000.*(actor._model.global_position.y+actor._sole.lowest(false))
        low=minf(low,gap)
        if actor.is_on_floor() and not touched:
            touched=true
            first=gap
            var take: String=actor._anim.current_animation
            correct_clip=take.begins_with(family) and take.ends_with("_land")
        if touched and actor._landing<=0.:
            break
    minimum=minf(minimum,low)
    lowest_touch=minf(lowest_touch,first)
    highest_touch=maxf(highest_touch,first)
    if not touched or not correct_clip or not is_finite(low) or low<-.5 or first>12.:
        failures+=1
        push_error("平地跳跃接触异常 "+str([world.profile,hz,x,pace,keep,actor.sprint_clip(),low,first,correct_clip]))
    count+=1

func _run() -> void:
    world=load("res://main.tscn").instantiate()
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for n in 3:
        if n and not world.choose(n):
            quit(1)
            return
        # A vertical jump is valid on all lanes. A travelling jump needs
        # the open outer lanes to keep safety braking out of this test.
        for x in [-7.85,-4.,0.,4.,7.85]:
            _jump(x,0,false)
        for x in [-7.85,7.85]:
            for keep in [false,true]:
                _jump(x,1,keep)
                for parkour in [true,false]:
                    actor.parkour_sprint=parkour
                    _jump(x,2,keep)
                actor.parkour_sprint=true
    var result:="OK" if failures==0 else "FAILED"
    print("LANDINGS_%s hz=%d cases=%d errors=%d contact=%.3f..%.3f mm low=%.3f mm"%[
        result,hz,count,failures,lowest_touch,highest_touch,minimum])
    quit(1 if failures else 0)
