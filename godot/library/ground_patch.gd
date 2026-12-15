extends RefCounted
## Check the actual support polygon, independent of the decoration or lane.
## All distances are expressed in world metres. The five contact points
## match the REF02 terrain test and scale with the current body.
const MIN_UP:=.93
const TOLERANCE:=.088

static func safe_surface(collider: Object) -> bool:
    if not collider is StaticBody3D or collider is AnimatableBody3D:
        return false
    var body:=collider as StaticBody3D
    return not body.is_in_group(&"no_traversal") and body.constant_linear_velocity.is_zero_approx() and body.constant_angular_velocity.is_zero_approx()

static func supported(actor: CharacterBody3D, at: Vector3, facing: Vector3, scale: float, flat:=false) -> bool:
    var across:=Vector3.UP.cross(facing).normalized()
    var side:=across*.19*scale
    var along:=facing*.215*scale
    var span:=.045 if flat else TOLERANCE*scale
    var state:=actor.get_world_3d().direct_space_state
    var ray:=PhysicsRayQueryParameters3D.create(at,at,actor.collision_mask,[actor.get_rid()])
    var low:=INF
    var high:=-INF
    for shift: Vector3 in [Vector3.ZERO,side,-side,along,-along]:
        ray.from=at+shift+Vector3.UP*(span+.025)
        ray.to=at+shift-Vector3.UP*(span+.025)
        var hit:=state.intersect_ray(ray)
        if hit.is_empty() or hit.normal.y<MIN_UP or not safe_surface(hit.collider):
            return false
        var y:float=hit.position.y
        if absf(y-at.y)>span:
            return false
        low=minf(low,y)
        high=maxf(high,y)
    return high-low<=span

static func grounded_path(actor: CharacterBody3D,clip: Animation,facing: Vector3,scale: float) -> bool:
    var axis:=Basis(Vector3.UP,atan2(facing.x,facing.z))
    var path:PackedVector3Array=clip.get_meta("trajectory",PackedVector3Array())
    if path.size()<2:
        return false
    var last:=Vector3.INF
    for i in path.size():
        var point:=actor.global_position+axis*path[i]
        if i!=path.size()-1 and point.distance_squared_to(last)<.09*.09:
            continue
        if not supported(actor,point,facing,scale,true):
            return false
        last=point
    return true
