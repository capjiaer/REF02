extends RefCounted
# Raise the physics capsule only after an upward sweep, a horizontal sweep
# and a surface test. Keep the visible body and camera continuous at the lip.
var supported:=false
var lip:=Vector3.ZERO
var towards:=Vector3.ZERO
var visual:=0.
var last_rise:=0.
var lower_floor:=0.
var count:=0

func reset(a:CharacterBody3D):
    supported=false
    visual=0.
    count=0
    last_rise=0.
    a._model.position.y=0.

func smooth_body(a:CharacterBody3D,dt:float):
    if a._action!=&"" or a._pose!=a.HEIGHT:supported=false
    visual=move_toward(visual,0.,dt*maxf(1.8,a.speed_mps*.95))
    a._model.position.y=visual

func _start(a:CharacterBody3D,dir:Vector3,travel:float,height:float) -> bool:
    var r:float=a._shape.shape.radius
    var at:=a.position+Vector3.UP*.033
    var face:Dictionary=a._floor_ray(at,at+dir*(travel+r+.020))
    if face.is_empty() or face.normal.y>.18 or face.normal.dot(dir)>-.43:return false
    if not face.collider is StaticBody3D or face.collider.is_in_group("no_traversal"):return false
    var offset:Vector3=face.position-face.normal*.057
    offset.y=a.position.y
    var top:Dictionary=a._floor_ray(offset+Vector3.UP*(height+.018),offset+Vector3.UP*.022)
    if top.is_empty() or top.normal.y<.94:return false
    var rise:float=top.position.y-a.position.y
    if rise<.029 or rise>height+.001:return false
    var perpendicular:=dir.cross(Vector3.UP)
    for k in [-1.,0.,1.]:
        var toe:Vector3=top.position+dir*(r*.50)+perpendicular*r*.51*float(k)
        var support:Dictionary=a._floor_ray(toe+Vector3.UP*.056,toe-Vector3.UP*.052)
        if support.is_empty() or support.normal.y<.94 or absf(support.position.y-toe.y)>.021:return false
    var lift:=Vector3.UP*(rise+.003)
    if a.test_move(a.global_transform,lift):return false
    var elevated:=a.global_transform
    elevated.origin+=lift
    if a.test_move(elevated,dir*(travel+.015)):return false
    if not a._surface_room(top.position+dir*r*.42,0,a._model.rotation.y):return false
    # Preserve the visible pose for this tick; the body follows over
    # several frames instead of jumping the entire riser in 1/60 s.
    lower_floor=a.position.y
    a.position+=lift
    visual=maxf(visual-lift.y,-.32)
    last_rise=rise
    lip=top.position
    towards=-face.normal
    count+=1
    supported=true
    return true

func walk(a:CharacterBody3D,dt:float,gait:StringName):
    var delta:=a.velocity.slide(Vector3.UP)*dt
    var limit:float=a.surfaces.get_value(gait,"step_height",.26)
    if supported:
        var test:Dictionary=a._floor_ray(lip+Vector3.UP*.04,lip-Vector3.UP*.05)
        if test.is_empty() or delta.dot(towards)<-.00001 or delta.length_squared()<.00000001:
            supported=false
    if not supported and delta.length_squared()>.00000001 and a.is_on_floor():
        _start(a,delta.normalized(),delta.length(),limit)
    var snap:=a.floor_snap_length
    var old:=a.position
    a.floor_snap_length=0. if supported else maxf(snap,limit+.013)
    if supported:a.velocity.y=0.
    a.move_and_slide()
    a.floor_snap_length=snap
    if supported:
        var foot:Dictionary=a._floor_ray(a.position+Vector3.UP*.018,a.position-Vector3.UP*.024)
        if not foot.is_empty() or a.is_on_wall() or a.is_on_ceiling():
            supported=false
            a.apply_floor_snap()
    var descent:=old.y-a.position.y
    if not supported and a.is_on_floor() and descent>.042 and descent<limit+.04:
        visual=minf(.31,visual+descent)
    a._model.position.y=visual
