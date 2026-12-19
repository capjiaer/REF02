extends "course_driver.gd"
## Check a real rim with the motor still running, then turn and step off.
## A level pair of tiles is the negative control. A narrow pedestal must
## report one real supporting foot, never an invented second floor.
const Routes=preload("terrain_actions.gd")
const ANGLES:=[96.21146,-96.21146,0.,180.,46.,-46.,135.,-135.]
const CORNERS:=[0,2,4,7]
const SIZES:=[0,120,135,150,165,180]
const RIG:=["thigh_l","calf_l","foot_l","thigh_r","calf_r","foot_r"]
var leg:=PackedInt32Array()
var shelf:AABB
var height:=0
var stands:=0
var departures:=0
var controls:=0
var maximum:=0.
var drift:=0.
var bend:=0.
var step_turn:=0.
var fall_turn:=0.
var along:=0.
var seen_on_deck:=0

func _pad(size:Vector3,at:Vector3,angle:float) -> void:
    var panel:=StaticBody3D.new()
    var part:=CollisionShape3D.new()
    part.shape=BoxShape3D.new()
    part.shape.size=size
    panel.position=at-Vector3.UP*size.y*.5
    panel.rotation.y=angle
    panel.add_child(part)
    scene.add_child(panel)

func _place(at:Vector3,yaw:float) -> void:
    a.reset_player(a.mountain.edge_station)
    a.footwork.enabled=false
    a.global_position=at
    a._model.rotation.y=yaw
    a._facing=a._model.basis.z.normalized()
    a._yaw=yaw-PI

func _joint(j:int) -> Vector3:
    return sk.to_global(sk.get_bone_global_pose(j).origin)

func _legs() -> Array[Quaternion]:
    var pose:Array[Quaternion]=[]
    for j in leg:pose.append(sk.get_bone_global_pose(j).basis.get_rotation_quaternion())
    return pose

func _change(last:Array[Quaternion],now:Array[Quaternion]) -> float:
    var angle:=0.
    for j in now.size():angle=maxf(angle,rad_to_deg(now[j].angle_to(last[j])))
    return angle

func _record(suffix:String) -> void:
    seen.clear()
    label="rim%d_%s"%[height,suffix]
    if not save:return
    capture(label)
    recorder.info.suite_id=suite_id
    recorder.info.top=[[shelf.position.x,shelf.position.y,shelf.position.z],[shelf.end.x,shelf.end.y,shelf.end.z]]

func _stand(index:int,corner:bool) -> void:
    var origin:Vector3=a.mountain.spawn(a.mountain.edge_station)
    if corner:origin.x=shelf.position.x-.018
    _place(origin,deg_to_rad(ANGLES[index]))
    var code:=index+(10 if corner else 0)
    _record("stand%d"%code)
    var old:Array[Quaternion]=[]
    var max_turn:=0.
    var slip:=0.
    var worst:=0.
    var duration:=1.8 if code==0 else .85
    var n:=roundi(hz*duration)
    var secure:=true
    var planted:=[]
    for k in n:
        if code==0 and k==roundi(hz*.91):a._quiet=10. # request the ordinary idle-to-look handoff
        tick()
        var pose:=_legs()
        if old:max_turn=maxf(max_turn,_change(old,pose))
        old=pose
        slip=maxf(slip,(a.global_position-origin).slide(Vector3.UP).length())
        if k<roundi(hz*.5):continue
        var gap:Vector2=a.footing.gap
        worst=maxf(worst,maxf(absf(gap.x),absf(gap.y)))
        secure=secure and a.is_on_floor() and a.footing.rim.active and a.footing.contact==Vector2.ONE
        for i in 2:
            var point:=_joint(leg[3*i+2])
            if planted.size()<=i:planted.append(point)
            # A change of idle pose must not slide an ankle to a new step.
            secure=secure and point.distance_to(planted[i])<.025
            for pos:Vector3 in [point,_joint(sk.find_bone("ball_l" if i==0 else "ball_r"))]:
                var hit:Dictionary=a.perception.ground(pos,.045,.38)
                secure=secure and not hit.is_empty() and absf(hit.position.y-shelf.end.y)<.008
    stop()
    a.recent.record(a,dt)
    var state:Dictionary=a.recent.movement()
    maximum=maxf(maximum,worst)
    drift=maxf(drift,slip)
    bend=maxf(bend,max_turn)
    expect(secure and worst<.012 and slip<.004,"台沿双脚支撑或中心漂移")
    expect(max_turn<maxf(50.,3000./hz),"收脚关节突转 "+str(max_turn))
    expect(state.has("ledge_stance") and state.has("foot_ground_m") and state.plant_weights==[1.,1.],"台沿回看缺少左右支撑")
    if code==0:expect(a._anim.current_animation==&"look","环顾没有接入")
    stands+=1

func _controls() -> void:
    var yaw:=deg_to_rad(31.)
    var axes:=Basis(Vector3.UP,yaw)
    for trial in ["thin","seam","rotated"]:
        label=trial
        var p:=Vector3(6.,13.,6.) if trial=="thin" else Vector3(0.,13.,0.)
        if trial=="rotated":p=Vector3(-5.,13.,-5.)+axes*Vector3(0.,0.,2.05)
        _place(p,yaw+PI*.5)
        hold(.8)
        a.recent.record(a,dt)
        var state:Dictionary=a.recent.movement()
        var single:int=a.footing.rim.free_leg
        var gap:Vector2=a.footing.gap
        expect(state.has("ledge_stance"),"缺少台沿记录")
        if trial=="thin":
            expect(single in [0,1] and a.footing.contact[1-single]==1. and gap[1-single]<.012,"窄台无承重脚")
            expect(single>=0 and a.footing.contact[single]==0. and state.get("feet_mm",[0,0])[single]==null,"无落点被当成脚下有地")
        else:
            expect(single<0 and gap.length()<.017 and a.footing.contact==Vector2.ONE,"旋转台面未支撑双脚")
            if trial=="seam":expect(a._model.position.slide(Vector3.UP).length()<.001,"连续拼缝误触发让位")
        controls+=1

func _leave(which:String) -> void:
    key(KEY_BRACKETRIGHT,true)
    a.footwork.enabled=false
    hold(.65)
    expect(a.station==a.mountain.edge_station and a.footing.rim.active,"Shift + ] 未到台沿")
    var origin:Vector3=a.position
    var moving:=which in ["walk","in","out"]
    var preset:Array=Routes.COMMANDS["walk" if moving else which]
    if which=="in":a._yaw=0.
    if which=="out":a._yaw=PI
    _record(which)
    var duration:=2.36 if which in ["right","front","back","jump"] else 1.55
    var last:=_legs()
    var dropped:=false
    var high:=.0
    var inverted:=false
    var skull:=sk.find_bone("head")
    var hip:=sk.find_bone("pelvis")
    var supported:=0
    var max_turn:=0.
    var gap:=0.
    for k in roundi(hz*duration):
        var z:=-1 if moving and k<=.65*hz else 0
        tick(preset[1] if k==0 else 0,z,false,preset[2] if k==0 else 0)
        high=maxf(high,a.position.y-origin.y)
        dropped=dropped or not a.is_on_floor()
        inverted=inverted or _joint(skull).y<_joint(hip).y-.09*a.fit.ratio
        if moving and k<.20*hz:
            var pose:=_legs()
            max_turn=maxf(max_turn,_change(last,pose))
            last=pose
        if which=="walk" and k<=.65*hz and a.footing.rim.active:
            gap=maxf(gap,minf(a.footing.gap.x,a.footing.gap.y))
            supported+=1
    stop()
    var shift:Vector3=a.position-origin
    expect(a.is_on_floor() and a._action==&"","离台后未回到可操作状态 "+str(shift))
    if which in ["walk","in"]:
        expect(not dropped and absf(shift.y)<.04 and shift.length()>.88,"沿台面行走失败")
        if which=="walk":
            seen_on_deck+=supported
            along=maxf(along,gap)
            expect(supported>=.6*hz and gap<.024,"沿边行走时支撑脚悬空 "+str(gap))
    elif which=="out":expect(dropped and shift.y< -1.,"离开平台后未正常下落")
    elif which=="jump":expect(dropped and high>.7 and shift.length()<.05,"原地跳没有回到支撑点")
    elif which=="duck":expect(a._pose==a.DUCK and a.footing.gap.length()<.017,"半蹲未落脚")
    else:
        expect(inverted and shift.length()>1.,"台沿空翻未完成")
        if which!="front":expect(shift.y< -1.,"空翻未落到下层")
    if which=="out":fall_turn=maxf(fall_turn,max_turn)
    else:step_turn=maxf(step_turn,max_turn)
    expect(max_turn*hz<(1850. if which=="out" else 1350.),"起步或跨出台沿时腿部突转 "+str(max_turn))
    departures+=1

var suite_id:String

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    folder=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    DirAccess.make_dir_recursive_absolute(folder)
    var yaw:=deg_to_rad(31.)
    var axes:=Basis(Vector3.UP,yaw)
    _pad(Vector3(.12,.35,.30),Vector3(6.,13.,6.),yaw)
    for side in [-1.,1.]:_pad(Vector3(2.,.32,4.),axes*Vector3(side,13.,0.),yaw)
    _pad(Vector3(4.,.25,4.),Vector3(-5.,13.,-5.),yaw)
    await physics_frame
    await physics_frame
    if save:suite_id=preload("terrain_version.gd").describe(a).id
    var hit:Dictionary=a.perception.ground(Vector3(5.,10.,-19.2),.1,4.)
    shelf=a._panels[hit.collider]
    for actor in 3:
        if actor:scene.choose(actor)
        id=scene.body.get_meta("profile")
        a.choices.company()
        sk=scene.skeleton
        leg.clear()
        for part in RIG:leg.append(sk.find_bone(part))
        bind_capture()
        for cm in SIZES:
            await physics_frame
            height=cm
            start(10,"fit",false)
            hold(.20)
            expect(a.fit.set_at_rest(a,cm*.01),"身高切换")
            for j in ANGLES.size():
                _stand(j,false)
                if j in CORNERS:_stand(j,true)
            _controls()
            for which in Routes.LEDGE_KEYS+["in","out"]:_leave(which)
            key(KEY_0)
            hold(.60)
            expect(a.station==a.mountain.edge_station and a.footing.gap.length()<.017,"台沿重试失败")
            print("BALANCE_SIZE ",id," ",cm," stands=",stands," departures=",departures," errors=",errors)
        a.fit.apply(a,0.)
    print("RIM_BALANCE hz=",hz," stands=",stands," controls=",controls," departures=",departures,
        " max_mm=",snappedf(1000.*maximum,.01)," drift_mm=",snappedf(1000.*drift,.01),
        " walk_mm=",snappedf(along*1000.,.01)," samples=",seen_on_deck," stand_deg=",snappedf(bend,.01),
        " walk_deg=",snappedf(step_turn,.01)," exit_deg=",snappedf(fall_turn,.01)," errors=",errors)
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
