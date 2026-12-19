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
const Terrain=preload("res://library/links/terrain.gd")
const Envelope=preload("res://library/movement/motion_envelope.gd")
const FlipFlight = preload("res://library/flip_flight.gd")

var hint := ""
var clip := &""
var leap := &""
var axis := Vector3.ZERO
var start := Vector3.ZERO
var platform: CollisionShape3D
var braking := false
var _actor: CharacterBody3D
var _shape_index:=-1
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
    return _actor.perception.ray(origin,origin+motion)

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
    _shape_index=hit.shape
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

# Automatic steps use the walking limit. Once airborne it is the
# actual exposed height that decides if the jump can clear a face.
func _step_margin(panel:Node3D,reach:float,dt:float,feet:float,vertical:float,hit:Dictionary={}) -> float:
    if not _actor.office or _actor._pose!=_actor.HEIGHT:return reach
    var airborne:bool=(_actor.air_link.armed or _actor.air_link.active) and _actor._takeoff<=0.
    var tread:=panel.is_in_group(&"office_tread")
    if not tread and not airborne:return reach
    if not _actor.GroundPatch.safe_surface(panel):return reach
    var top:float
    if _actor._panels.has(panel):
        top=_actor._panels[panel].end.y
    elif airborne and not hit.is_empty():
        top=Terrain.face_top(_actor,hit,_actor._jump_floor)
        if not is_finite(top):return reach
    else:return reach
    var support:=minf(feet,_actor._jump_floor) if (_actor.air_link.armed or _actor.air_link.active) else feet
    if tread and top-support<=_actor.surfaces.stairs.walk_limit(_actor)+.005:return 0.
    if not airborne:return reach
    if feet>=top+.004:return 0.
    # Accelerate towards the lip while rising only if the current arc
    # actually clears it. The capsule still collides with the riser.
    var gravity:float=_actor.jump_gravity()
    var up:=vertical-gravity*dt*.5
    if up>0. and feet+up*up/(2.*gravity)>=top+.004:
        # The bottom cap is round. Its width at the lip tends to zero
        # as the feet clear the obstacle, before the full radius passes.
        var radius:float=_actor._capsule.radius
        var h:=clampf(top-feet,0.,radius)
        return minf(reach,sqrt(h*(2.*radius-h))+.012)
    return reach

func _overlaps_side(box:AABB,p:Vector3) -> bool:
    var foot:=p.y
    if _actor.air_link.armed or _actor.air_link.active:foot=minf(foot,_actor._jump_floor)
    return box.end.y>=foot+.24 and box.position.y<p.y+_actor.fit.standing(_actor.HEIGHT)

# A probe can hit either face beyond the end of a finite panel. If the
# centre projects past both faces, _slide already resolves the real corner
# with its radial normal. Do not also project onto those infinite planes.
func _outside_corner(hit:Dictionary,p:Vector3) -> bool:
    if _actor._pose!=_actor.HEIGHT or not _actor._panels.has(hit.collider):return false
    var box:AABB=_actor._panels[hit.collider]
    if (p.x>=box.position.x and p.x<=box.end.x) or (p.z>=box.position.z and p.z<=box.end.z):return false
    if not box.grow(.001).has_point(hit.position):return false
    var n:Vector3=hit.normal
    return maxf(absf(n.x),absf(n.z))>.9999 and _overlaps_side(box,p)

func _approach(velocity: Vector3,dt: float,reach: float,crawling: bool,at:Vector3,vertical:float,preview:=false) -> Vector3:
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
    if preview and _actor.perception.rays_clear(at,travel,lateral,samples[0],samples[-1]):
        return _slide(velocity,dt,reach,at,vertical,preview)
    for lift in samples:
        var middle:=at+Vector3.UP*float(lift)
        for start: Vector3 in [middle,middle+lateral,middle-lateral]:
            var hit:=_cast(start,travel)
            if hit.is_empty():
                continue
            if _outside_corner(hit,at):continue
            var margin:=_step_margin(hit.collider,reach,dt,at.y,vertical,hit)
            if margin==0.:continue
            var normal: Vector3=hit.normal
            var closing: float=-normal.dot(result)
            if closing<=.00001 or absf(normal.y)>.01:
                continue
            var gap: float=(at-Vector3(hit.position)).dot(normal)
            var room:=maxf(0.,gap-margin)
            var allowed:=minf(sqrt(2.*BRAKE_ACCEL*room),room/dt)
            if allowed<closing:
                if not preview and -normal.dot(direction)>.90:
                    braking=true
                result+=normal*(closing-allowed)
    return _slide(result,dt,reach,at,vertical,preview)

func _slide(velocity:Vector3,dt:float,reach:float,p:Vector3,vertical:float,preview:bool) -> Vector3:
    # The next input can turn parallel to a wall after the launch. A ray
    # along velocity then misses the face and the controller creeps into it.
    # Check the nearest point of each *actual* panel, retaining tangential
    # velocity. A raised foot still needs space above the launch support.
    if _actor._pose!=_actor.HEIGHT:return velocity
    var span:=reach+velocity.length()*dt+velocity.length_squared()/(2.*BRAKE_ACCEL)
    var result:=velocity
    for panel in _actor._panels:
        var box:AABB=_actor._panels[panel]
        if p.x<box.position.x-span or p.x>box.end.x+span or p.z<box.position.z-span or p.z>box.end.z+span:continue
        if not _overlaps_side(box,p):continue
        var margin:=_step_margin(panel,reach,dt,p.y,vertical)
        if margin==0.:continue
        var nearest:=Vector3(clampf(p.x,box.position.x,box.end.x),p.y,clampf(p.z,box.position.z,box.end.z))
        var gap:=p.distance_to(nearest)
        if gap<=.0001 or gap>span:continue
        var normal:=(p-nearest)/gap
        var closing:=-normal.dot(result)
        if closing<=.00001:continue
        var room:=maxf(0.,gap-margin)
        var allowed:=minf(sqrt(2.*BRAKE_ACCEL*room),room/dt)
        if allowed<closing:
            result+=normal*(closing-allowed)
    if not preview and result.length()<velocity.length()*.25:braking=true
    return result

# Predict from a future pose without moving the real body or setting
# its braking flag. Reuse the exact same guard when executing the arc.
func air_velocity(at:Vector3,previous:Vector3,requested:Vector3,accel:float,dt:float,reach:float,extra:=Vector3.ZERO) -> Vector3:
    var horizontal:=previous.slide(Vector3.UP).move_toward(requested,accel*dt)
    return _approach(horizontal+extra,dt,reach,false,at,previous.y,true)

func guard(velocity: Vector3, dt: float, reach: float, crawling:=false) -> Vector3:
    braking=false
    # Walking along the ledge stays possible while holding W after climbing.
    if not is_instance_valid(platform):
        return _approach(velocity,dt,reach,crawling,_actor.global_position,_actor.velocity.y)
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
    # A conservative primary-body envelope, sampled once per request.
    if not animation.has_meta("clearance"):return true
    if flight and not flight.terrain.glance_heading.is_zero_approx():
        direction=flight.terrain.glance_heading
    elif flight and animation.has_meta("obstacle_profile") and not flight.terrain.hurdle.too_high:
        var peak:=0.
        for p:Vector3 in flight._track:peak=maxf(peak,p.y)
        if _actor.perception.headroom(peak+.014):return true
        flight.terrain.cause="起跳上方净空不足"
        return false
    var contacts:Dictionary=flight.terrain.contacts if flight else {}
    var facing := Basis(Vector3.UP, atan2(direction.x,direction.z))
    var origin:=_actor.global_position
    if rebound:
        # The shoe intentionally touches this face. Ignore its padding
        # in preflight only. The live physics body still collides with it.
        if not is_instance_valid(_box) or not _box.get_parent().is_in_group(&"wall"):
            return false
        contacts[[_box.get_parent().get_rid(),_shape_index]]=true
        origin=start
    var volumes:=Envelope.volumes(animation,_actor.fit.ratio,flight)
    var parts:=Envelope.parts.bind(animation,_actor.fit.ratio,flight)
    var split:=Callable()
    if flight and (flight.adapted_side() or flight.wall_lead>0.) and animation.has_meta("clearance_frames"):
        split=Envelope.timed_parts.bind(animation,_actor.fit.ratio,flight)
    var ok:bool=_actor.perception.path_clear(Transform3D(facing,origin),volumes,contacts,parts,split)
    if not ok and flight and flight.grounded:
        ok=flight.terrain.SideTerrain.fits_panels(_actor,flight,animation,facing)
    if not ok and flight:flight.terrain.cause=obstruction(animation)
    return ok

# A level side flip can use the original take with no adapted flight.
# The same failed envelope still identifies the part and source frames.
func obstruction(animation:Animation) -> String:
    var part:int=_actor.perception.blocked_part
    var frame:int=_actor.perception.blocked_interval*3
    if part in range(Envelope.REGIONS.size()):
        var last:=mini(frame+3,int(animation.get_meta("frames"))-1)
        return "预计%s受阻 · 第 %d–%d 帧" % [Envelope.REGIONS[part],frame,last]
    return "翻转时头顶或身侧有遮挡"
