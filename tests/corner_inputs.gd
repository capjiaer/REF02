extends "course_driver.gd"
## Exercise the real shortcuts and physics input queue. Only vary the number
## of ticks before pressing Q / E. A change in broad-phase order is not input.
func _attempt(lane:int,delay:int):
    if lane==21:key(KEY_7,true)
    elif lane==23:key(KEY_3,true)
    else:key(KEY_F6)
    for i in roundi(.34*hz)+delay:await physics_frame
    label="delay=%d"%delay
    expect(a.station==lane and a.is_on_floor() and a._action==&"","初始站位或姿态异常")
    var y:float=a.position.y
    var command:=KEY_E if lane==23 else KEY_Q
    key(command)
    expect(a._key==command,"窗口没有接收按键")
    await physics_frame
    var seek:bool=a.surfaces.grip.pending() and a._takeoff>0.
    var note:Dictionary=a.recent.last_flip()
    var flip:bool=a._action!=&""
    var blocked:bool=a._blocked>0.
    var top:=0.
    var hung:=false
    for i in ceili(1.65*hz):
        top=maxf(top,a.position.y-y)
        hung=hung or a.surfaces.grip.holding or a.surfaces.active
        await physics_frame
    print("CORNER_INPUT station=",lane," delay=",delay," seek=",seek," blocked=",blocked," peak=",snappedf(top,.001))
    if lane==10:
        expect(flip and not seek and not blocked,"平地前翻被拒或改成试抓")
    else:
        expect(seek and not blocked and top>.4,"两墙交线应允许起跳试抓")
        var wall:Dictionary=note.get("grip_check",{})
        expect(wall.get("confirmed",false) and wall.get("shared_edge",false),"K 缺少共边复核记录")
        expect(not hung,"高于可达范围却挂上了墙")
    expect(a.is_on_floor() and a._action==&"" and a._takeoff<=0. and not a.surfaces.grip.pending(),"落地后未恢复")

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    for i in 8:await physics_frame
    scene.choose(1)
    id=scene.body.get_meta("profile")
    a.choices.company()
    a.footwork.enabled=true
    key(KEY_F6)
    for i in ceili(.5*hz):await physics_frame
    expect(id=="woman" and a.fit.set_at_rest(a,1.2),"未切换到女灰模 120 cm")
    expect(a.is_physics_processing(),"必须使用正常物理时钟")
    for lane in [21,23,10]:
        for delay in (2 if lane==10 else 8):
            await _attempt(lane,delay)
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
