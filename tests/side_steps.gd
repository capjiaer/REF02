extends "terrain_sweep.gd"
## Both input directions on the same path. Use the actual station keys,
## the motor and a real inverted skeleton, not the planned endpoint alone.
var cm:=0
var completed:=0
var stationary:=0
var guards:=0
var peak_drift:=0.
var head:int
var hips:int

func _turn(tag:String,dir:int,kind:String,record:=false):
    label=tag
    if dir<0:
        a._yaw+=PI
        a._facing=-a._facing
        a._model.rotation.y=a._yaw+PI
    hold(.20)
    expect(a.is_on_floor(),"起点没有支撑")
    var origin:Vector3=a.global_position
    var direction:Vector3=a._facing.cross(Vector3.UP)*dir
    key(KEY_D if dir>0 else KEY_A)
    if save and record:capture("side%d_%s_%d"%[cm,tag,dir])
    tick(KEY_X,0,false,dir)
    a.recent.record(a,dt)
    var f=a._flight
    var info_x:Dictionary=a.recent.last_flip()
    if kind=="deny":
        expect(f==null and a._blocked>0. and not a._obstruction.is_empty(),"障碍没有拦截")
        guards+=1
        return
    var expected:=&"ref_059" if dir>0 else &"ref_058"
    if a.choices.selected.side=="local":expected=&"sideflip" if dir>0 else &"sideflip_left"
    expect(f!=null and a._action==expected,"未按方向接入侧翻 "+str(info_x))
    if not f:
        stop()
        return
    var inverted:=false
    var drift:=0.
    var retreat:=0.
    var peak:=0.
    for i in range(1,roundi(1.8*hz)):
        tick()
        a.recent.record(a,dt)
        var shift:Vector3=a.position-origin
        var across:=shift.dot(direction)
        drift=maxf(drift,absf(shift.dot(direction.cross(Vector3.UP))))
        retreat=maxf(retreat,-across)
        peak=maxf(peak,shift.y)
        inverted=inverted or sk.get_bone_global_pose(head).origin.y<sk.get_bone_global_pose(hips).origin.y-.10
    stop()
    var final:Vector3=a.position-origin
    var along:=final.dot(direction)
    var note:Dictionary=a.recent.last_flip()
    expect(a.is_on_floor() and a._action==&"" and inverted and not note.has("exit"),"翻转被截断 "+str(note))
    expect(drift<.02,"横向改道")
    peak_drift=maxf(peak_drift,drift)
    if kind=="stay":
        expect(f.stationary and info_x.get("in_place",false) and info_x.has("long_obstruction"),"应收成原地翻")
        expect(final.length()<.01 and peak>.26 and retreat<=a._capsule.radius*1.25+.005,"原地翻漂移或未离地")
        stationary+=1
    else:
        expect(along>1.23 and not f.stationary and retreat<.02,"可前进时被缩成原地")
        if kind=="green":
            expect(absf(a.position.y-.87)<.005 and absf(info_x.get("rise_m",0.)-.87)<.006,"绿台高度")
        if kind=="step":expect(absf(a.position.y-.84)<.005,"白阶")
        if kind=="incline":expect(f.side_rise() and final.y>.70 and final.y<.79,"坡侧登台")
        if kind=="up" or kind=="down":
            expect(info_x.has("grade_m") and absf(final.y-along*.32*(1. if kind=="up" else -1.))<.014,"坡面落点")
        if kind=="cross":expect(absf(final.y)<.01 and info_x.has("grade_m"),"横穿斜坡")
        if kind=="out":expect(info_x.has("drop_m") and a.position.y<.005,"向坡外翻落")
    completed+=1

func _point(tag:String,at:Vector3,yaw:float,dir:int,kind:String,record:=false):
    start(1,tag,false)
    a.position=at
    a._yaw=yaw
    a._facing=Vector3.FORWARD.rotated(Vector3.UP,yaw)
    a._model.rotation.y=yaw+PI
    _turn(tag,dir,kind,record)

func _station(code:int,dir:int,kind:String):
    key(code,true)
    expect(a.station==a.Office.SHIFT_KEYS[code],"练习点按键")
    var tag:=kind if code!=KEY_4 else "far"
    _turn(tag,dir,kind,dir>0 or code in [KEY_5,KEY_8,KEY_0])

func _obstacle(tag:String):
    shape(Vector3(0.,BASE-.2,0.),Vector3(9.,.4,8.))
    if tag=="roof":
        shape(Vector3(0.,BASE+a._capsule.height+.10,0.),Vector3(9.,.11,8.))
    elif tag=="tall":
        shape(Vector3(2.5,BASE+.72,0.),Vector3(3.,1.44,6.))
    else:
        shape(Vector3(2.9,BASE+.435,0.),Vector3(4.,.87,6.))
    start(1,tag,false)
    a.position=Vector3.UP*(BASE+.014)
    hold(.19)
    if tag in ["roof","tall"]:
        _turn(tag,1,"deny" if tag=="roof" else "stay")
    else:
        tick(KEY_X,0,false,1)
        var changed:=false
        for i in 2*hz:
            if not a._flight:break
            if not changed and a._elapsed>a._flight.push+.1:
                if tag=="vanish":solids.pop_back().free()
                else:shape(Vector3(1.66,BASE+2.,0.),Vector3(.14,4.,5.))
                changed=true
            tick()
            a.recent.record(a,dt)
        if tag=="vanish":expect(changed and a._carry_fall and a.velocity.y<0. and a.velocity.x>0.,"升台后支撑消失")
        else:expect(changed and a.recent.last_flip().has("impact") and a.position.x<1.59,"途中新增高墙")
        guards+=1
    clear_shapes()

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    head=sk.find_bone(&"head")
    hips=sk.find_bone(&"pelvis")
    for h in [0.,1.2,1.35,1.5,1.65,1.8]:
        start(1,"size",false)
        expect(a.fit.set_at_rest(a,h),"设定身高")
        cm=roundi(100*h)
        for dir in [1,-1]:
            _station(KEY_4,dir,"green")
            _station(KEY_5,dir,"green")
            _station(KEY_8,dir,"incline")
            _station(KEY_9,dir,"up")
            _station(KEY_0,dir,"stay")
            _point("down",Vector3(7.,1.362,-5.6),-PI*.5,dir,"down",dir<0)
            _point("cross",Vector3(5.87,.85,-4.),0.,dir,"cross")
            _point("out",Vector3(8.13,1.01,-4.5),0.,dir,"out")
            _point("step",Vector3(14.,.435,-8.5),PI,dir,"step")
            _point("narrow",Vector3(7.2336,.022,5.1057),0.,dir,"deny")
        for kind in ["roof","tall","vanish","late"]:_obstacle(kind)
        a.choices.set_one("side","local")
        _obstacle("roof")
        _obstacle("tall")
        a.choices.company()
    a.fit.apply(a,0.)
    scene.switch_course()
    _obstacle("tall")
    scene.switch_course()
    a.footwork.enabled=true
    print("SIDE_STEPS ",id," hz=",hz," completed=",completed," stationary=",stationary," guards=",guards," drift_mm=",peak_drift*1000.," errors=",errors)
