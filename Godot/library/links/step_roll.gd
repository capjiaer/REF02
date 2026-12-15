extends RefCounted
# Reuse the dive, tuck and crouch recovery of Roll. A raised landing must
# contain the shoulder-to-heel contact interval, not just the capsule axis.
const TERRAIN=preload("res://library/links/terrain.gd")
var active:=false
var origin:=Vector3.ZERO
var target:=Vector3.ZERO
var lip:=Vector3.ZERO
var direction:=Vector3.ZERO
var stride:=0.
var approach:=0.
var rise:=0.
var reason:=""

func clear():
    active=false
    reason=""

func _at(t:float) -> Vector3:
    var start:=approach*smoothstep(0.,.18,t)
    var advance:=(stride-approach)*smoothstep(.145,.655,t)
    var height:=rise*smoothstep(.015,.191,t)
    return origin+direction*(start+advance)+Vector3.UP*height

func plan(a:CharacterBody3D,dir:Vector3) -> bool:
    clear()
    var hit:=TERRAIN.forward_hit(a,dir)
    if hit.is_empty():return false
    var probe:=TERRAIN.new()
    var fits:=probe.inspect(a,hit)
    var limit:float=a.tuning.get_value("Roll","max_wall")
    if not fits or probe.rise>limit+.00001:
        reason="前滚上阶上限 %.0f 厘米   F 前翻或 E 登台" % (limit*100.)
        return false
    var f:float=a.fit.factor
    if probe.depth<1.38*f:
        reason="台面太窄，前滚无法收势   试试 F 或 E"
        return false
    origin=a.position
    lip=probe.top
    direction=-probe.normal
    var gap:float=(lip-origin).dot(direction)
    var depth:=minf(probe.depth-.71*f,1.31*f)
    var travel:float=a.tuning.get_value("Roll","distance")
    stride=minf(gap+depth,travel)
    if gap<.20*f or stride-gap<.64*f:
        reason="前滚距离不够，靠近台阶再试"
        return false
    approach=maxf(-.06*f,gap-.335*f)
    rise=lip.y-origin.y
    target=_at(1.)
    if not TERRAIN.supported(a,target,direction):
        reason="台面没有安全的起身位置"
        return false
    # Live physics keeps all collisions enabled. Preflight at close
    # intervals using the standing height on entry and exit.
    var before:=origin
    for i in range(1,65):
        var t:=i/64.
        var p:=_at(t)
        var stance:=0 if t<.095 or t>.725 else 1
        if not a._room(p,stance,a.model.rotation.y,.026):
            reason="前滚上阶的路径受阻"
            return false
        var tr:=a.global_transform
        tr.origin=before+Vector3.UP*.012
        if p.distance_squared_to(before)>.0000001 and a.test_move(tr,p-before,null,.0002):
            reason="前滚上阶的路径受阻"
            return false
        before=p
    active=true
    return true

func advance(a:CharacterBody3D,t:float,dt:float) -> bool:
    if not TERRAIN.supported(a,target,direction):return false
    var desired:=_at(t)
    var delta:=desired-a.position
    a.velocity=delta/dt
    if t>.355:a.velocity.y=-.74
    var snap:=a.floor_snap_length
    if t<.355:a.floor_snap_length=0.
    a.move_and_slide()
    a.floor_snap_length=snap
    if a.is_on_ceiling() or (a.is_on_wall() and t>.19):return false
    if t>.70 and not a.is_on_floor():a.apply_floor_snap()
    return a.position.distance_to(desired)<.047
