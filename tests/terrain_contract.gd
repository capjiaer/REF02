extends SceneTree
## Small, deterministic boundary checks. No scenes, terrain or input mocks.
const Command=preload("terrain_input.gd")
const Observation=preload("terrain_observation.gd")
const Roll=preload("res://library/links/landing_roll.gd")
const Verdict=preload("terrain_verdict.gd")
var failures:=0
var checked:=0

func check(ok:bool,description:String):
    checked+=1
    if ok:return
    failures+=1
    push_error(description)

func sample(move:String) -> Observation:
    var o:=Observation.new(Command.new(move,60),true)
    o.done=true
    o.moved=true
    o.grounded=true
    return o

func outcome(o:Observation,expected:String):
    var before:=o.frames.duplicate()
    var result:=Verdict.decide(o)
    check(result.result==expected and result==Verdict.decide(o) and before==o.frames,
        "%s 期望 %s，实际 %s"%[o.cmd.move,expected,result])

func _roll_windows():
    var clip:=Animation.new()
    clip.set_meta("roll_window",Vector2(.43,.90))
    var link:=Roll.new()
    for hz in [30,60,120]:
        var dt:float=1./hz
        for source in [&"frontflip",&"ref_043",&"ref_061_flow"]:
            link.begin(source,clip,true)
            check(link.request(KEY_V,.74,dt)==Roll.Request.PASS and not link.queued,"断边下落不接落地滚翻")
            link.begin(source,clip,false)
            var w:=link.window
            check(w==(Vector2(.43,.90) if source==&"frontflip" else Vector2(.55,.95)),"片源窗口改变")
            check(link.request(KEY_Q,w.x,dt)==Roll.Request.PASS,"截获了其他动作")
            check(link.request(KEY_V,w.x-.51*dt,dt)==Roll.Request.PASS and not link.queued,"过早按 V")
            check(link.request(KEY_V,w.x-.5*dt,dt)==Roll.Request.CAPTURE and link.queued,"窗口首帧")
            check(not link.consume(w.y-.51*dt,dt) and link.queued,"提前接入")
            check(link.consume(w.y-.5*dt,dt) and not link.consume(w.y,dt),"仅触发一次")
            check(link.request(KEY_V,w.y+.5*dt,dt)==Roll.Request.CAPTURE,"窗口末帧")
            link.begin(source,clip,false)
            check(not link.queued and link.request(KEY_V,w.y+.51*dt,dt)==Roll.Request.LATE,"晚按交给落地缓冲")
            link.clear()
            check(not link.queued and link.window==Vector2.ZERO,"动作结束后残留 V")

func _initialize():
    _roll_windows()
    var q:=Quaternion(Vector3.UP,deg_to_rad(.028))
    check(absf(Observation.rotation_degrees(Quaternion.IDENTITY,q)-.028)<.00001,"静止时保留微小转角")
    check(Observation.rotation_degrees(q,-q)<.00001,"同一姿态的相反四元数")
    check(absf(Observation.rotation_degrees(Quaternion.IDENTITY,Quaternion(Vector3.UP,deg_to_rad(190.)))-170.)<.001,"最短转角")
    var o:=sample("jog")
    o.speed=0.
    o.dist=3.
    outcome(o,"stopped")
    o.window_end={"airborne":true,"speed_mps":2.,"horizontal_m":2.}
    o.done=false
    outcome(o,"unfinished")
    o.done=true
    o.frames.floor_again=34 # earlier touchdown cannot settle a later fall
    o.finish_time=.21
    outcome(o,"unfinished")
    o.frames.after_release_floor=89
    o.finish_time=.18
    outcome(o,"unfinished")
    o.finish_time=.21
    outcome(o,"fall")
    o.window_end.airborne=false
    outcome(o,"done")
    o=sample("front_roll")
    o.inverted=true
    outcome(o,"link_missed")
    check(Verdict.follow_up(o)=="not_sent","未发 V")
    o.frames.follow=34
    check(Verdict.follow_up(o)=="missed","已发 V，未接入")
    o.frames.blocked=57
    o.rejected="低顶"
    outcome(o,"blocked")
    check(Verdict.follow_up(o)=="blocked","受阻的是第二段")
    o.done=false
    outcome(o,"unfinished")
    o.done=true
    o.rejected=""
    o.rolling=true
    outcome(o,"done")
    check(Verdict.follow_up(o)=="entered","V 已接入")
    o=sample("right")
    o.fixed=true
    outcome(o,"no_turn")
    o.inverted=true
    outcome(o,"stationary")
    o.fixed=false
    o.shortened=true
    outcome(o,"short")
    o.contact="落地收步"
    outcome(o,"braked")
    o.contact="碰撞后收势"
    outcome(o,"impact")
    o.contact="转入自由下落"
    outcome(o,"fall")
    o.done=false
    outcome(o,"unfinished")
    o=sample("front")
    o.seeking=true
    o.done=false
    outcome(o,"unfinished")
    o.done=true
    outcome(o,"seek")
    o.done=false
    o.catch_edge=true
    o.hanging=true
    outcome(o,"grip")
    o.done=true
    o.hanging=false
    o.travel=Vector3.UP
    outcome(o,"mount")
    o=sample("air_q")
    outcome(o,"link_missed")
    o.chain=true
    outcome(o,"no_turn")
    o.inverted=true
    outcome(o,"done")
    print("TERRAIN_CONTRACT checks=",checked," errors=",failures)
    quit(int(failures>0))
