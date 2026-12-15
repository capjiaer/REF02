extends RefCounted
## A box is traversable only when it exposes the dimensions of a baked action.
## The shape, not the lane number, defines the approach plane and the safe edge.
static var course: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://library/traversal.json"))
const REACH := 1.72
const EDGE_REACH := 0.82
const FOOT_ROOM := 0.20
const FACING_DOT := 0.71
const CORNER := 0.38
# Between 60 Hz poses the pivoting toe arcs past the sampled foot plane.
# Keep this extra 2 mm for the interpolated pose, including at 120 Hz.
const REBOUND_PAD := .002
# Time to settle from the 4.9 m/s sprint is close to the captured stop.
const BRAKE_ACCEL := 16.0
const PROBE_OFFSET := .23
const FlipFlight = preload("res://library/flip_flight.gd")

var hint := ""
var clip := &""
var leap := &""
var axis := Vector3.ZERO
var start := Vector3.ZERO
var platform: CollisionShape3D
var braking := false
var _actor: CharacterBody3D
var _probe := BoxShape3D.new()
var _box: CollisionShape3D
var _size := Vector3.ZERO

func _init(actor: CharacterBody3D) -> void:
    _actor = actor

func clear() -> void:
    hint = ""
    clip = &""
    leap = &""
    platform = null
    braking = false

func _cast(origin: Vector3, motion: Vector3) -> Dictionary:
    var ray := PhysicsRayQueryParameters3D.create(origin, origin + motion, _actor.collision_mask)
    return _actor.get_world_3d().direct_space_state.intersect_ray(ray)

func _profile(hit: Dictionary) -> Dictionary:
    if hit.is_empty() or not hit.collider is StaticBody3D:
        return {}
    var body: StaticBody3D = hit.collider
    var spec: Dictionary
    if body.is_in_group(&"wall"):
        spec = course.high
    elif body.is_in_group(&"vault"):
        spec = course.bar
    elif body.is_in_group(&"tunnel"):
        spec = course.roof
    else:
        return {}
    _box = body.shape_owner_get_owner(body.shape_find_owner(hit.shape)) as CollisionShape3D
    if not _box or not _box.shape is BoxShape3D:
        return {}
    _size = _box.shape.size
    if absf(_size.z - spec.depth) > 0.001 or _box.global_basis.y.dot(Vector3.UP) < 0.999:
        return {}
    # The narrow side walls of the tunnel are not stand-alone platforms.
    if spec == course.roof and absf(_size.y - spec.slab) > 0.001:
        return {}
    return spec

func sample(facing: Vector3, running: bool) -> void:
    clear()
    var feet := _actor.global_position
    if feet.y > 0.30:
        var support := _cast(feet + Vector3.UP * 0.12, Vector3.DOWN * 0.23)
        var spec := _profile(support)
        if not spec.is_empty() and spec.has("lower"):
            platform = _box
            _exit(spec, facing)
            return
    var hit := _cast(feet + Vector3.UP * 1.05, facing * REACH)
    if hit.is_empty():
        hit = _cast(feet + Vector3.UP * 0.48, facing * REACH)
    var spec := _profile(hit)
    if spec.is_empty():
        return
    var height := _box.global_position.y + _size.y * 0.5 - feet.y
    if absf(height - spec.height) > 0.025:
        return
    var normal: Vector3 = hit.normal
    var along_x := absf(_box.global_basis.x.dot(normal)) > 0.98
    var lateral := _box.global_basis.z if along_x else _box.global_basis.x
    var width := _size.z if along_x else _size.x
    if (along_x and spec != course.roof) or -facing.dot(normal) < FACING_DOT or absf((_box.global_position - feet).dot(lateral)) > width * 0.5 - CORNER:
        hint = "朝障碍中间靠一点"
        return
    axis = -normal
    var distance := (Vector3(hit.position) - feet).dot(axis)
    var fast: bool = running and spec.has("run_clip") and distance >= spec.entry + 0.02
    clip = StringName(spec.run_clip if fast else spec.clip)
    start = feet + axis * (distance - float(spec.run_entry if fast else spec.entry))
    match clip:
        &"mantle":
            hint = "F  攀上绿台" + ("     Z / Ctrl  从下方匍匐" if not along_x else "")
        &"wall": hint = "F  攀上高墙     I  蹬墙后翻"
        &"run_vault": hint = "F  单手飞越"
        &"vault": hint = "F  双手翻越"

func select_rebound() -> void:
    var high: Dictionary=course.high
    start+=axis*(float(high.entry)-float(high.rebound_entry)-REBOUND_PAD)
    clip=StringName(high.rebound)

func _exit(spec: Dictionary, facing: Vector3) -> void:
    var local_dir := _box.global_basis.inverse() * facing
    var face := 0 if absf(local_dir.x) > absf(local_dir.z) else 2
    var local := _box.to_local(_actor.global_position)
    var sign_out := signf(local_dir[face])
    var gap := _size[face] * 0.5 - local[face] * sign_out
    if (face == 0 and spec == course.high) or gap > EDGE_REACH:
        hint = "沿墙移动，面向前后边缘下墙" if spec == course.high else "在台面移动，朝向边缘可缓降或跃下"
        return
    axis = _box.global_basis[face] * sign_out
    # Keep the palms on a continuous top face, including at corners.
    local[face] = (_size[face] * 0.5 - float(course.edge.entry)) * sign_out
    var tangent := 2 - face
    var inset := _size[tangent] * 0.5 - CORNER
    local[tangent] = clampf(local[tangent], -inset, inset)
    start = _box.to_global(local)
    clip = StringName(spec.lower)
    leap = StringName(spec.jump)
    hint = "F  转身缓降     长按 F  扶边停留     空格  跃下"
    hint+="     Q  前翻     E  后翻" if spec==course.high else "     Q  前翻"

func jump_space(direction:Vector3,distance:float) -> float:
    # Only the available run-up is horizontal. A vertical wall does not
    # remove the takeoff impulse. Check the leading side of the body too.
    var lateral:=Vector3.UP.cross(direction)*PROBE_OFFSET
    var travel:=direction*distance
    var room:=INF
    for height in [.20,.75,1.05,1.32]:
        var middle:=_actor.global_position+Vector3.UP*float(height)
        for start:Vector3 in [middle,middle+lateral,middle-lateral]:
            var hit:=_cast(start,travel)
            if hit.is_empty() or absf(hit.normal.y)>.1:continue
            var closing:float=-hit.normal.dot(direction)
            if closing<=.0001:continue
            room=minf(room,(_actor.global_position-Vector3(hit.position)).dot(hit.normal)/closing)
    return room

func headroom(height:float) -> bool:
    var contact:=KinematicCollision3D.new()
    if not _actor.test_move(_actor.global_transform,Vector3.UP*height,contact,_actor.safe_margin,false,4):return true
    for i in contact.get_collision_count():
        if contact.get_normal(i).y<-.35:return false
    return true

func _approach(velocity: Vector3,dt: float,reach: float,crawling: bool) -> Vector3:
    if reach<=0. or velocity.is_zero_approx():
        return velocity
    var direction:=velocity.normalized()
    var lateral:=Vector3.UP.cross(direction)*PROBE_OFFSET
    var speed:=velocity.length()
    var look:=reach+speed*dt+speed*speed/(2.*BRAKE_ACCEL)
    var travel:=direction*look
    var result:=velocity
    # Under the green roof, ignore its lintel but respect the two side
    # walls. Preserve the tangential component for sliding along a wall.
    # A lintel can lie entirely between the old shin and chest rays.
    var samples:=[.20] if crawling else ([.20,.75,1.05,1.32] if _actor._pose==_actor.HEIGHT else [.20,.75,1.05])
    for lift in samples:
        var middle:=_actor.global_position+Vector3.UP*float(lift)
        for start: Vector3 in [middle,middle+lateral,middle-lateral]:
            var hit:=_cast(start,travel)
            if hit.is_empty():
                continue
            if _actor.office and _actor._pose==_actor.HEIGHT and hit.collider.get_meta("station","")=="Step":
                var shape:=hit.collider.get_child(0) as CollisionShape3D
                if shape and shape.global_position.y+shape.shape.size.y*.5-_actor.position.y<=.445:continue
            var normal: Vector3=hit.normal
            var closing: float=-normal.dot(result)
            if closing<=.00001 or absf(normal.y)>.01:
                continue
            var gap: float=(_actor.global_position-Vector3(hit.position)).dot(normal)
            var room:=maxf(0.,gap-reach)
            var allowed:=minf(sqrt(2.*BRAKE_ACCEL*room),room/dt)
            if allowed<closing:
                if -normal.dot(direction)>.90:
                    braking=true
                result+=normal*(closing-allowed)
    return _slide(result,dt,reach)

func _slide(velocity:Vector3,dt:float,reach:float) -> Vector3:
    # The next input can turn parallel to a wall after the launch. A ray
    # along velocity then misses the face and the controller creeps into it.
    # Check the nearest point of each *actual* panel, retaining tangential
    # velocity. A raised foot still needs space above the launch support.
    if _actor._pose!=_actor.HEIGHT:return velocity
    var p:=_actor.global_position
    var floor_y:=p.y
    if _actor.air_link.armed:floor_y=minf(p.y,_actor._jump_floor)
    var span:=reach+velocity.length()*dt+velocity.length_squared()/(2.*BRAKE_ACCEL)
    var result:=velocity
    for panel in _actor._panels:
        var box:AABB=_actor._panels[panel]
        if box.end.y<floor_y+.24 or box.position.y>=p.y+_actor.fit.standing(_actor.HEIGHT):continue
        if p.x<box.position.x-span or p.x>box.end.x+span or p.z<box.position.z-span or p.z>box.end.z+span:continue
        if _actor.office and panel.get_meta("station","")=="Step" and box.end.y-floor_y<=.445:continue
        var nearest:=Vector3(clampf(p.x,box.position.x,box.end.x),p.y,clampf(p.z,box.position.z,box.end.z))
        var gap:=p.distance_to(nearest)
        if gap<=.0001 or gap>span:continue
        var normal:=(p-nearest)/gap
        var closing:=-normal.dot(result)
        if closing<=.00001:continue
        var room:=maxf(0.,gap-reach)
        var allowed:=minf(sqrt(2.*BRAKE_ACCEL*room),room/dt)
        if allowed<closing:
            result+=normal*(closing-allowed)
    if result.length()<velocity.length()*.25:braking=true
    return result

func guard(velocity: Vector3, dt: float, reach: float, crawling:=false) -> Vector3:
    braking=false
    # Walking along the ledge stays possible while holding W after climbing.
    if not is_instance_valid(platform):
        return _approach(velocity,dt,reach,crawling)
    var local := platform.to_local(_actor.global_position)
    var speed := platform.global_basis.inverse() * velocity
    for i in [0,2]:
        var room := _size[i] * 0.5 - FOOT_ROOM
        var end: float = local[i] + speed[i] * dt
        if absf(end) > room and end * speed[i] > 0.0:
            speed[i] = signf(end) * maxf(0.0, room - absf(local[i])) / dt
    var clipped:=platform.global_basis * speed
    braking=clipped.length()<velocity.length()*.25
    return clipped


func can_play(animation: Animation, direction: Vector3,flight: FlipFlight=null,rebound:=false) -> bool:
    # Swept bounds come from the skinned donor poses, including tucked
    # knees and the distal tail. Several dozen queries only on a key press.
    if not animation.has_meta("clearance"):
        return true
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = _probe
    query.collision_mask = _actor.collision_mask
    var state := _actor.get_world_3d().direct_space_state
    var facing := Basis(Vector3.UP, atan2(direction.x,direction.z))
    var origin:=_actor.global_position
    if rebound:
        # The shoe intentionally touches this face. Ignore its padding
        # in preflight only. The live physics body still collides with it.
        if not is_instance_valid(_box) or not _box.get_parent().is_in_group(&"wall"):
            return false
        query.exclude=[_box.get_parent().get_rid()]
        origin=start
    var boxes: Array=animation.get_meta("clearance")
    var count:=ceili((int(animation.get_meta("frames"))-1)/3.)
    if count<=0 or boxes.size()%count!=0:return false
    var groups:=roundi(float(boxes.size())/count)
    var path:PackedVector3Array=animation.get_meta("trajectory",PackedVector3Array())
    var ratio:float=_actor.fit.ratio
    for i in boxes.size():
        # The authoring envelope has a separate group for the tail. It
        # must not veto a transfer on the no-tail practice mannequin.
        if groups==2 and i%2==1 and not _actor.Avatar.with_tail:continue
        var box: AABB=boxes[i]
        if not is_equal_approx(ratio,1.):
            var index:=floori(float(i)/groups)*3
            var expanded:=AABB()
            for k in range(index,index+4):
                var at:Vector3=path[mini(k,path.size()-1)] if not path.is_empty() else Vector3.ZERO
                var scaled:=AABB(at+(box.position-at)*ratio,box.size*ratio)
                expanded=scaled if not expanded.has_volume() else scaled.merge(expanded)
            var base:=maxf(.024,expanded.position.y)
            box=AABB(Vector3(expanded.position.x,base,expanded.position.z),Vector3(expanded.size.x,maxf(.001,expanded.end.y-base),expanded.size.z))
        if flight:
            box=flight.sweep(box,floori(float(i)/groups))
            if not box.has_volume():
                continue
        _probe.size = box.size
        query.transform = Transform3D(facing, origin + facing * box.get_center())
        if not state.intersect_shape(query, 1).is_empty():
            return false
    return true
