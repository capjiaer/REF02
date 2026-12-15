extends RefCounted
# A low shoulder roll uses the crouch collider throughout. Its direction is
# fixed at launch. Check the full path as well as live movement and support.
const KEY:=&"SneakRoll"
var distance:=0.
var previous:=0.
var error:=""
var interrupted:=false

func _clear(a:CharacterBody3D,dir:Vector3,span:float) -> bool:
    var f:float=a.fit.factor
    var end:=a.position+dir*span
    if Vector2(end.x,end.z).length()>a.MAX_RADIUS-.15:return false
    var cap:=CapsuleShape3D.new()
    cap.radius=.282*f
    cap.height=1.115*f
    var q:=PhysicsShapeQueryParameters3D.new()
    q.shape=cap
    q.transform=Transform3D(Basis.IDENTITY,a.position+Vector3.UP*(cap.height*.5+.015))
    q.exclude=[a.get_rid()]
    q.collision_mask=1
    var space:=a.get_world_3d().direct_space_state
    if not space.intersect_shape(q,1).is_empty():return false
    q.motion=dir*span
    if space.cast_motion(q)[0]<.9999:return false
    var n:=maxi(8,ceili(span/.105))
    for i in range(1,n+1):
        var p:=a.position.lerp(end,float(i)/n)
        var floor_hit:Dictionary=a.terrain.ground(a,p,.07,.08)
        if floor_hit.is_empty() or absf(floor_hit.position.y-a.position.y)>.04:return false
    return a._room(end,1,a.model.rotation.y,.025)

func plan(a:CharacterBody3D,dir:Vector3) -> bool:
    error=""
    previous=0.
    interrupted=false
    var target:float=a.tuning.get_value(KEY,"distance")*a.fit.factor
    for amount in [1.,.9,.8]:
        distance=target*amount
        if _clear(a,dir,distance):return true
    distance=0.
    error="潜行翻滚需要平整地面和足够净空"
    return false

func step(a:CharacterBody3D,dir:Vector3,t:float,dt:float) -> bool:
    var phase:=.24*t+.76*smoothstep(0.,1.,t)
    var delta:float=(phase-previous)*distance
    previous=phase
    var next:=a.position+dir*delta
    if a.terrain.ground(a,next,.069,.090).is_empty() or not a._room(next,1,a.model.rotation.y,.02):
        interrupted=true
        return true
    a.velocity=dir*delta/dt+Vector3.DOWN
    a.move_and_slide()
    if a.is_on_wall() or a.is_on_ceiling() or not a.is_on_floor():
        interrupted=true
        return true
    return false
