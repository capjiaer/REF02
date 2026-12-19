extends RefCounted
## Check the actual support polygon, independent of the decoration or lane.
## All distances are expressed in world metres. The five contact points
## match the REF02 terrain test and scale with the current body.
const MIN_UP:=.93
const Grade=preload("res://library/links/grade.gd")
const Field=preload("res://library/movement/height_field.gd")
const TOLERANCE:=.088

static func continuous_grid(hit:Dictionary) -> bool:
    return not hit.is_empty() and hit.collider is Field and hit.collider.is_ground_shape(hit.shape) and safe_surface(hit.collider)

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
    var low:=INF
    var high:=-INF
    for shift: Vector3 in [Vector3.ZERO,side,-side,along,-along]:
        var hit:Dictionary=actor.perception.ground(at+shift,span+.025,span+.025,MIN_UP)
        if hit.is_empty() or not safe_surface(hit.collider):
            return false
        var y:float=hit.position.y
        if absf(y-at.y)>span:
            return false
        low=minf(low,y)
        high=maxf(high,y)
    return high-low<=span

# A moving landing can plant the leading foot while the trailing foot
# is still over the lip. Compare to the local grade, not a level plane.
static func moving_landing(actor:CharacterBody3D,at:Vector3,facing:Vector3,travel:Vector3,scale:float) -> Dictionary:
    # A sweep already found a walkable contact. Check under the sole,
    # including heel and toe, without changing the position of the body.
    var tip:=travel.normalized()*.075*scale
    var slope_limit:=maxf(Grade.MIN_UP,cos(actor.floor_max_angle))
    for offset:Vector3 in [Vector3.ZERO,tip,-tip]:
        var mid:Dictionary=actor.perception.ground(at+offset,.065,.085,slope_limit)
        if mid.is_empty() or not safe_surface(mid.collider):continue
        if stance(actor,mid,facing,scale,slope_limit):return mid
    return {}

static func stance(actor:CharacterBody3D,mid:Dictionary,facing:Vector3,scale:float,min_up:=MIN_UP) -> bool:
    var side:=Vector3.UP.cross(facing)*.19*scale
    var ahead:=facing*.215*scale
    var support:=0
    for offset:Vector3 in [side,-side,ahead,-ahead]:
        var pos:Vector3=mid.position+offset
        var hit:Dictionary=actor.perception.ground(pos,.16,.16,min_up)
        if hit.is_empty() or not safe_surface(hit.collider):continue
        var slope:=maxf(absf(offset.dot(mid.normal))/mid.normal.y,absf(offset.dot(hit.normal))/hit.normal.y)
        if absf(hit.position.y-pos.y)<=slope+.026:support+=1
    return support>=3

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
