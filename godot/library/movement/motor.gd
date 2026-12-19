extends RefCounted
## Owns character displacement. The animation clock can propose a delta,
## never a destination to catch up to after a blocked step.
const TOUCH_GAP:=.004
var _body:CharacterBody3D
var _foot:CollisionShape3D

func _init(body:CharacterBody3D) -> void:
    _body=body

func slide(snap:=-1.) -> bool:
    var original:=_body.floor_snap_length
    if snap>=0.:_body.floor_snap_length=snap
    var blocked:=_body.move_and_slide()
    _body.floor_snap_length=original
    return blocked

# This ray lives entirely inside the standing capsule. Enable it only for
# a confirmed landing, never for a wall test or to bridge a missing floor.
func _touch_floor() -> void:
    if not _foot:
        var ray:=SeparationRayShape3D.new()
        ray.length=.10
        _foot=CollisionShape3D.new()
        _foot.name="LandingProbe"
        _foot.shape=ray
        _foot.rotation.x=PI*.5
        _foot.position.y=ray.length
        _body.add_child(_foot)
    _foot.disabled=false
    var snap:=_body.floor_snap_length
    _body.floor_snap_length=3.*TOUCH_GAP
    snap_to_floor()
    _body.floor_snap_length=snap
    _foot.disabled=true

# Match CharacterBody3D::_move_and_slide_grounded after a verified floor
# hit. An almost vertical descent stops on the slope. Projecting its unused
# gravity step down the hill would invent lateral motion in the jump plan.
func landing_point(at:Transform3D,velocity:Vector3,hit:KinematicCollision3D) -> Vector3:
    var travel:=hit.get_travel()
    if _body.floor_stop_on_slope and _body.motion_mode==CharacterBody3D.MOTION_MODE_GROUNDED:
        if (velocity.normalized()+_body.up_direction).length()<.01:
            return at.origin if travel.length()<=_body.safe_margin+.00001 else at.origin+travel
    at.origin+=travel
    var rest:=hit.get_remainder().slide(hit.get_normal())
    if not rest.is_zero_approx() and not _body.perception.test(at,rest):at.origin+=rest
    return at.origin

# Use the same last step for the live body and for midair predictions.
func approach(at:Vector3,level:float) -> float:
    return minf(0.,level+TOUCH_GAP-at.y)

# Only the final millimetres of an actual level crossing use vertical
# floor snap. Preserve the horizontal slide and the normal gravity step
# whenever a wall redirects the motion away from the measured support.
func descend(dt:float) -> void:
    var feet:=_body.global_position
    var speed:=_body.velocity.y
    var level:float=_body.perception.level_crossing(feet,_body.velocity*dt)
    if not is_finite(level):
        slide()
        return
    _body.velocity.y=approach(feet,level)/dt
    slide()
    if not _body.is_on_floor():_touch_floor()
    _body.velocity.y=0. if _body.is_on_floor() else speed

func snap_to_floor() -> void:
    _body.apply_floor_snap()

# The trajectory has already placed the body. Refresh floor flags, then
# snap only to a real support within the normal floor tolerance. A second
# gravity impulse here used to add more downward travel at low tick rates.
func settle() -> void:
    _body.velocity=Vector3.ZERO
    slide(0.)
    snap_to_floor()

func move(delta:Vector3) -> KinematicCollision3D:
    return _body.move_and_collide(delta)

func step(lift:Vector3,advance:Vector3) -> bool:
    if _body.perception.test(_body.global_transform,lift):return false
    var above:=_body.global_transform
    above.origin+=lift
    if _body.perception.test(above,advance):return false
    return move(lift)==null

# Resolve the upward segment before horizontal movement, and descent
# afterwards. This keeps ascending feet clear of a riser. Report a real
# interruption instead of accumulating the untravelled distance.
func advance(delta:Vector3) -> KinematicCollision3D:
    if delta.y>0.:
        var ceiling:=move(Vector3.UP*delta.y)
        if ceiling and ceiling.get_normal().y<-.55:return ceiling
    var planar:=delta.slide(Vector3.UP)
    if not planar.is_zero_approx():
        var wall:=move(planar)
        # Across a convex seam the capsule can touch the walkable side
        # of a tread before the horizontal step is complete. Only slide
        # this tick's remainder, with a second real collision sweep.
        var up:=cos(_body.floor_max_angle)
        if wall and wall.get_normal().y>=up and wall.get_remainder().length()>.002:
            wall=move(wall.get_remainder().slide(wall.get_normal()))
        if wall and wall.get_normal().y<up and wall.get_remainder().length()>.002:return wall
    if delta.y<0.:move(Vector3.UP*delta.y)
    return null

# Hand-supported movement can intentionally intersect the supporting
# shape with the upright capsule. A smaller, separately swept body is
# used only during this phase. The support must still exist each tick.
func transfer(target:Vector3,contacts:Dictionary) -> bool:
    if contacts.is_empty() or not _body.perception.clear_transfer(target,contacts):return false
    _body.global_position=target
    return true
