extends RefCounted
## Read-only physics queries for one character. A motion clip supplies
## dimensions or a path, never a map name or a list of privileged objects.
var _body:CharacterBody3D
var _probe:=CapsuleShape3D.new()
var _box:=BoxShape3D.new()
var ray_count:=0
var shape_count:=0
var sweep_count:=0
var blocked_interval:=-1
var blocked_part:=-1

func _init(body:CharacterBody3D) -> void:
    _body=body

func begin_tick() -> void:
    ray_count=0
    shape_count=0
    sweep_count=0

func ray(from:Vector3,to:Vector3,inside:=false) -> Dictionary:
    ray_count+=1
    var q:=PhysicsRayQueryParameters3D.create(from,to,_body.collision_mask,[_body.get_rid()])
    q.hit_from_inside=inside
    return _body.get_world_3d().direct_space_state.intersect_ray(q)

# A ray through a corner can hit two bodies at the very same point.
# Only look for peers when rechecking a known contact. Never use a gameplay
# margin to look behind the first hit. A third tie is ambiguous, so stop.
const COINCIDENT_M:=.00001

func coincident_hits(from:Vector3,to:Vector3,first:Dictionary) -> Array[Dictionary]:
    var hits:Array[Dictionary]=[first]
    var excluded:Array[RID]=[_body.get_rid(),first.rid]
    var space:=_body.get_world_3d().direct_space_state
    for i in 2:
        ray_count+=1
        var q:=PhysicsRayQueryParameters3D.create(from,to,_body.collision_mask,excluded)
        var next:=space.intersect_ray(q)
        if next.is_empty() or next.position.distance_to(first.position)>COINCIDENT_M:break
        hits.append(next)
        excluded.append(next.rid)
    return hits

func ground(at:Vector3,above:float,below:float,min_up:=.93) -> Dictionary:
    var hit:=ray(at+Vector3.UP*above,at-Vector3.UP*below)
    if hit.is_empty() or hit.normal.y<min_up:return {}
    return hit

# An exact lip can be rounded to opposite sides by two different physics
# rates. Share the collision skin with landing prediction and actual touch.
# Do not accept the far edge of the capsule as support for the feet.
func _landing(at:Vector3,above:float,below:float,min_up:float,near_depth:float) -> Dictionary:
    var hit:=ground(at,above,below,min_up)
    if not hit.is_empty() and at.y-hit.position.y<=near_depth:return hit
    for dir:Vector3 in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
        var near:=ground(at+dir*_body.safe_margin,above,near_depth,min_up)
        if not near.is_empty():return near
    return hit

func has_floor(at:Vector3) -> bool:
    return not _landing(at,.035,.065,cos(_body.floor_max_angle),.065).is_empty()

func test(from:Transform3D,travel:Vector3,hit:KinematicCollision3D=null,limit:=1) -> bool:
    sweep_count+=1
    return _body.test_move(from,travel,hit,_body.safe_margin,false,limit)

# A reversal may have a last braking step towards the wall. Measure
# solid side faces with the real capsule. Sweep up along the steepest
# walkable grade so the hillside itself cannot consume that step.
func brake_room(direction:Vector3,span:float) -> float:
    var from:=_body.global_transform
    from.origin.y+=.02
    var hit:=KinematicCollision3D.new()
    var sweep:=direction+Vector3.UP*tan(_body.floor_max_angle)
    if not test(from,sweep*span,hit):return span
    if absf(hit.get_normal().y)>.025 or not _body.GroundPatch.safe_surface(hit.get_collider()):return span
    return clampf(hit.get_travel().dot(direction)-.04*_body.fit.ratio,0.,span)

# With a long diagonal sweep a capsule can skip a flat contact by a tick.
# Confirm that the feet cross the same static plane under BOTH ends.
# Leave slopes, lips, moving platforms and open air to the regular sweep.
func level_crossing(at:Vector3,step:Vector3) -> float:
    if step.y>=0.:return -INF
    var end:=ground(at+step,-step.y,0.,.99999)
    if end.is_empty() or not _body.GroundPatch.safe_surface(end.collider):return -INF
    var start:=ground(at,0.,-step.y,.99999)
    if start.is_empty() or start.rid!=end.rid or start.shape!=end.shape:return -INF
    if absf(start.position.y-end.position.y)>.001:return -INF
    return end.position.y

# A box can end beside a hand, or turn a corner at the next step.
# Only keep real, upright, finite side faces of the nearby solids.
func upright_panels(base:Vector3,range_m:float) -> Array[Dictionary]:
    var faces:Array[Dictionary]=[]
    for panel in _body._panels:
        if not is_instance_valid(panel) or not _body.GroundPatch.safe_surface(panel):continue
        var box:AABB=_body._panels[panel]
        if box.end.y<base.y-.10 or not box.grow(range_m).has_point(base):continue
        for part in panel.get_children():
            if not part is CollisionShape3D or part.disabled or not part.shape is BoxShape3D:continue
            var axes:Basis=part.global_basis.orthonormalized()
            if axes.y.dot(Vector3.UP)<.99999:continue
            var half:Vector3=part.shape.size*part.global_basis.get_scale().abs()*.5
            var local:Vector3=axes.transposed()*(base-part.global_position)
            if local.y>half.y+.1 or local.y+_body.fit.height*1.3 < -half.y:continue
            var d:=local.abs()-half
            var i:=0 if d.x>d.z else 2
            if d[i]<.005 or d[i]>range_m:continue
            var n:Vector3=axes[i]*signf(local[i])
            var top:Vector3=part.global_position+n*half[i]+Vector3.UP*half.y
            faces.append({"collider":panel,"normal":n,"top":top,"span":half[2-i],"depth":half.y*2.})
    return faces

func headroom(height:float) -> bool:
    var hit:=KinematicCollision3D.new()
    if not test(_body.global_transform,Vector3.UP*height,hit,4):return true
    for i in hit.get_collision_count():
        if hit.get_normal(i).y<-.35:return false
    return true

# A tucked mesh can pass below a beam that stops the upright capsule.
# Check the crown over the whole arc, including roofs offset from launch.
# A clear broad box costs one query. Only refine close to geometry.
func crown_obstruction(facing:Basis,path:PackedVector3Array) -> int:
    var height:float=_body._capsule.height
    var r:float=_body._capsule.radius+.006
    var root:=Transform3D(facing,_body.global_position+Vector3.UP*(height-_body._capsule.radius))
    var bounds:=AABB()
    for p in path:bounds=bounds.expand(p)
    bounds=bounds.grow(r)
    if box_clear(root.translated_local(bounds.get_center()),bounds.size):return -1
    for i in path.size():
        if not capsule_clear(root*path[i],r,r*2.):return i
    return -1

func _query(shape:Shape3D,pose:Transform3D) -> PhysicsShapeQueryParameters3D:
    var q:=PhysicsShapeQueryParameters3D.new()
    q.shape=shape
    q.transform=pose
    q.collision_mask=_body.collision_mask
    q.exclude=[_body.get_rid()]
    return q

# Exceptions are measured (body RID, shape index) pairs. A wall and a
# ceiling can share a StaticBody3D without sharing the right to touch it.
func clear(q:PhysicsShapeQueryParameters3D,contacts:Dictionary={}) -> bool:
    shape_count+=1
    var limit:=1 if contacts.is_empty() else contacts.size()+1
    var hits:=_body.get_world_3d().direct_space_state.intersect_shape(q,limit)
    for hit in hits:
        if not contacts.has([hit.rid,hit.shape]):return false
    return hits.size()<limit

func box_clear(pose:Transform3D,dimensions:Vector3,contacts:Dictionary={}) -> bool:
    _box.size=dimensions
    return clear(_query(_box,pose),contacts)

# Enclose every forward ray, including the two offset lines and both
# endpoints. Only an empty volume can replace a set of exact ray tests.
func rays_clear(at:Vector3,travel:Vector3,side:Vector3,low:float,high:float) -> bool:
    var center:=at+travel*.5+Vector3.UP*((low+high)*.5)
    var size:=travel.abs()+side.abs()*2.+Vector3.UP*(high-low)
    return box_clear(Transform3D(Basis.IDENTITY,center),size+Vector3.ONE*.004)

func capsule_clear(centre:Vector3,radius:float,height:float,contacts:Dictionary={}) -> bool:
    _probe.radius=radius
    _probe.height=height
    return clear(_query(_probe,Transform3D(Basis.IDENTITY,centre)),contacts)

func standing_room(feet:Vector3,contacts:Dictionary={}) -> bool:
    var height:float=_body.fit.standing(_body.HEIGHT)
    return capsule_clear(feet+Vector3.UP*(height*.5+.012),.265*_body.fit.ratio,height-.05,contacts)

func drop_at(at:Vector3,depth:float,near_depth:float) -> float:
    var hit:=_landing(at,.075,depth+.1,.97,near_depth)
    return INF if hit.is_empty() else at.y-hit.position.y

func rim_distance(dir:Vector3,reach:float,step_down:float) -> float:
    var lo:=0.
    var hi:=reach
    for i in 11:
        var mid:=(lo+hi)*.5
        # A walkable ramp is part of the launch surface even when it
        # is too inclined for the flat landing of a particular take.
        if not ground(_body.global_position+dir*mid,.075,step_down,cos(_body.floor_max_angle)).is_empty():lo=mid
        else:hi=mid
    return lo

func open_lane(dir:Vector3,reach:float,half_width:float) -> bool:
    # Coarse test only. Exact motion and current collisions remain active.
    var at:=_body.global_position
    var first:=ground(at,.075,.09)
    if first.is_empty() or first.normal.y<.9999:return false
    var last:=ground(at+dir*reach,.075,.09)
    if last.is_empty() or last.normal.y<.9999 or absf(last.position.y-first.position.y)>.012:return false
    var back:float=.97*_body.fit.ratio
    var front:=reach+.55
    var dimensions:=Vector3(half_width*2.+.05,1.7*_body.fit.ratio,front+back)
    at+=dir*((front-back)*.5)+Vector3.UP*(dimensions.y*.5+.026)
    return box_clear(Transform3D(Basis.looking_at(dir),at),dimensions)

func clear_transfer(target:Vector3,contacts:Dictionary) -> bool:
    var delta:=target-_body.global_position
    var height:float=_body.fit.standing(_body.HEIGHT)
    var radius:float=.265*_body.fit.ratio
    var centre:=Vector3.UP*(height*.5+.012)
    var omit:Array[RID]=[_body.get_rid()]
    var compound:=false
    for key in contacts:
        var obj=contacts[key]
        if not is_instance_valid(obj) or not obj.is_inside_tree():return false
        if PhysicsServer3D.body_get_shape_count(key[0])>1:compound=true
        if key[0] not in omit:omit.append(key[0])
    # cast_motion can ignore an entire RID but not just one of its shapes.
    # Check a conservative swept volume against siblings before the cast.
    if compound:
        var middle:=(_body.global_position+target)*.5+centre
        var bounds:=Vector3(radius*2.,height-.05,radius*2.)+delta.abs()
        if not box_clear(Transform3D(Basis.IDENTITY,middle),bounds,contacts):return false
    if not standing_room(target,contacts):return false
    if delta.is_zero_approx():return true
    var q:=_query(_probe,Transform3D(Basis.IDENTITY,_body.global_position+centre))
    q.exclude=omit
    q.motion=delta
    sweep_count+=1
    return _body.get_world_3d().direct_space_state.cast_motion(q)[0]>=.9999

func _slices_clear(start:Transform3D,slices:Array[AABB],contacts:Dictionary) -> bool:
    # Only a complete set of time-local sweeps can disprove a broad hit.
    var tested:=false
    for box in slices:
        if not box.has_volume():continue
        tested=true
        if not box_clear(start.translated_local(box.get_center()),box.size,contacts):return false
    return tested

func path_clear(start:Transform3D,volumes:Array[AABB],contacts:Dictionary,
                refine:=Callable(),segments:=Callable()) -> bool:
    blocked_interval=-1
    blocked_part=-1
    # Empty space between a hand and a foot can enclose the corner of
    # another collider. Ask for parts only on the overlapping intervals.
    var extent:=AABB()
    for box in volumes:
        if box.has_volume():extent=extent.merge(box) if extent.has_volume() else box
    if not extent.has_volume():return false
    if box_clear(start.translated_local(extent.get_center()),extent.size,contacts):return true
    for i in volumes.size():
        var box:=volumes[i]
        if not box.has_volume() or box_clear(start.translated_local(box.get_center()),box.size,contacts):continue
        if not refine.is_valid():
            blocked_interval=i
            return false
        var parts:Array[AABB]=refine.call(i)
        if parts.is_empty():return false
        var tested:=false
        for j in parts.size():
            var part:=parts[j]
            if not part.has_volume():continue
            tested=true
            if not box_clear(start.translated_local(part.get_center()),part.size,contacts):
                if segments.is_valid() and _slices_clear(start,segments.call(i,j),contacts):continue
                blocked_interval=i
                blocked_part=j
                return false
        if not tested:return false
    return true
