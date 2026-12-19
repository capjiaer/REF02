extends "course_driver.gd"
## Check what K would describe at the selected frame. No user captures are
## written. Choose checkpoints from the button and the physical response,
## independently of what the history claims happened.
const Command=preload("terrain_input.gd")

func _stages(frame:int) -> Array:
    a.recent.seek(a._model,a.recent.frames.size()-1-frame)
    var sample:Dictionary=scene.feedback.describe(scene)
    var flip:Dictionary=sample.get("last_flip",{})
    var stages:=[]
    for event in flip.get("roll_link",[]):
        stages.append(event.stage)
        if event.stage=="blocked":expect(not event.get("reason","").is_empty(),"K 丢失滚翻受阻原因")
    return stages

func _roll(lane:int,expected:String):
    start(lane,"front_roll_"+expected,false)
    hold(.42 if lane==a.mountain.edge_station else .13)
    var cmd:=Command.new("front_roll",hz)
    var sent:=-1
    var response:=-1
    var result:=""
    for i in roundi(2.8*hz):
        var pressed:=cmd.step(self,i)
        if pressed==KEY_V:sent=i
        if sent>=0 and response<0:
            if a._action==&"landing_roll":result="entered"
            elif a._blocked>0.:result="blocked"
            if not result.is_empty():response=i
        a.recent.record(a,dt)
    expect(sent>0 and response>sent and result==expected,"未观察到预期的 V 和接入结果")
    if response<=sent or sent<=0:return
    var live:Vector3=a.global_position
    var time:float=a._anim.current_animation_position
    a.freeze(true)
    expect(_stages(response)==["queued",expected],"回看到接入点时缺少最终响应")
    expect(_stages(sent-1).is_empty(),"按 V 之前已有后续输入")
    expect(_stages(sent)==["queued"],"排队时读到了未来的结果")
    expect(_stages(response-1)==["queued"],"接入前一帧的状态错误")
    a.freeze(false)
    expect(a.recent.offset==0 and a.global_position==live and a._anim.current_animation_position==time,
        "回看改变了角色位置或片段时间")
    expect(_stages(a.recent.frames.size()-1)==["queued",expected],"恢复实时画面后丢失衔接")
    print("ROLL_HISTORY ",id," hz=",hz," site=",lane," queued=",sent," response=",response," ",result)

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    a.choices.company()
    for actor in 3:
        if actor:scene.choose(actor)
        id=scene.body.get_meta("profile")
        _roll(10,"entered")
        _roll(a.mountain.edge_station,"blocked")
        start(10,"reset",false)
        expect(not scene.feedback.describe(scene).has("last_flip"),"复位后残留上一次衔接")
    print("LINK_HISTORY hz=",hz," checks=",checks," errors=",errors)
    quit(int(errors>0))
