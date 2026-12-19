extends RefCounted
## Retarget an existing take to the measured surface, independent of arena tags.
## The normal flat and high-to-low trajectories stay in FlipFlight.
const SideTerrain=preload("res://library/links/side_terrain.gd")
const Grade=preload("res://library/links/grade.gd")
const Clearance=preload("res://library/links/flip_clearance.gd")
const Terrain=preload("res://library/links/terrain.gd")
const HZ:=60.
const PASS:=0
const SOLVED:=1
const NO_ROUTE:=-1
var sides:=preload("res://library/links/side_contact.gd").new()
var grade:=Grade.new()
var hurdle:=Clearance.new()
var contacts:Dictionary={}
var cause:=""
var title:=""
var landing_speed:=0.
var glance_heading:=Vector3.ZERO
var wall_offset:=0.
var rise:=0.
var retreat:=0.
var step_up:=false
var active:=false
var uncertain_landing:=false
var _axis:=Vector3.ZERO
var _along:=Vector3.ZERO
var _scale:=1.
var _sign:=1.
var _back:=INF
var _behind_top:=-INF
var rear_hit:Dictionary={}
var _entry:=0
var _push:=0
var _touch:=0
const Envelope=preload("res://library/movement/motion_envelope.gd")
var pose:Envelope
var _plane:=PackedFloat32Array()

func _remember(hit:Dictionary) -> void:
    contacts[[hit.rid,hit.shape]]=true

func plane(at:float) -> float:
    var pick:=clampf(at*HZ,0.,float(_plane.size()-1))
    var i:=mini(floori(pick),_plane.size()-2)
    return lerpf(_plane[i],_plane[i+1],pick-i)

func _joins(a:CharacterBody3D,at:Vector3) -> void:
    for hit in Grade.joins(a,at,_axis,pose.half_span):_remember(hit)

func _behind(a:CharacterBody3D) -> void:
    # The actor facing a wall may still evade away from it. A full-body
    # box includes empty space between the arm and the trailing shoe.
    var src:=a.position+Vector3.UP*.065*_scale
    var reach:=.97*_scale
    if hurdle.active:reach=maxf(reach,pose.half_span+.025)+maxf(0.,-hurdle.launch)
    var hit:=Terrain.joined_face(a,a.perception.ray(src,src-_axis*reach))
    if hit.is_empty() or hit.normal.dot(_axis)<.78:return
    if not a.GroundPatch.safe_surface(hit.collider):return
    var high:=Terrain.face_top(a,hit,a.position.y)
    if not is_finite(high):return
    rear_hit=hit
    _back=(src-hit.position).dot(_axis)
    _behind_top=high-a.position.y
    _remember(hit)

func _landing(a:CharacterBody3D,distance:float) -> bool:
    var at:=a.position+_axis*distance
    var floor_y:float=Terrain.floor_level(a)
    var top:=floor_y+(hurdle.rise if hurdle.raised else 0.)
    at.y=top
    var hit:=Terrain.ground(a,at,.085,.09)
    if hit.is_empty() or absf(hit.position.y-top)>.032:return false
    if hurdle.raised and hit.rid!=hurdle.contact.rid:return false
    if not a.GroundPatch.safe_surface(hit.collider) or not a.GroundPatch.stance(a,hit,_axis,a.body_scale):return false
    if not a.perception.standing_room(hit.position):return false
    _remember(hit)
    rise=hit.position.y-a.position.y+.001
    return true

func _fit_arc(f,travel:float,original:PackedVector3Array) -> void:
    # Reserve the launch only once. A correction added after fitting
    # the arc would push the capsule back into the obstacle it must clear.
    if is_finite(_back):
        var required:=hurdle.launch
        for i in range(_push,_push+ceili((_touch-_push)*Clearance.EDGE)):
            var u:=(i-_push)/float(_touch-_push)
            var y:=4.*hurdle.peak*u*(1.-u)+rise*smoothstep(0.,.88,u)
            var trailing:=pose.below(i,_behind_top+.025-y).x
            required=maxf(required,.021-_back-trailing)
        hurdle.launch=maxf(hurdle.launch,minf(required,hurdle.front-hurdle.gap))
    hurdle.fit_distance(travel)
    var launch:=hurdle.launch
    var peak:=hurdle.peak
    var last:float=original[_touch].dot(_along)
    var exit:=maxf(0.,hurdle.back-travel-.69*_scale) if hurdle.raised else INF
    var start:=original[_entry].dot(_along)
    var original_push:=original[_push].dot(_along)-start
    # Height is relative to the current foot plane, never the map origin.
    var delta:=PackedFloat32Array()
    delta.resize(original.size())
    for i in range(_entry,original.size()):
        var u:=clampf((i-_push)/float(_touch-_push),0.,1.)
        var d:=hurdle.travel(u)
        var y:=4.*peak*u*(1.-u)+rise*smoothstep(0.,.88,u)
        if i<_push:
            var t:=smoothstep(_entry,_push,i)
            if original_push>.08 and launch>0.:t=clampf((original[i].dot(_along)-start)/original_push,0.,1.)
            d=launch*t
        if i>=_touch:
            d+=clampf(original[i].dot(_along)-last,0.,exit)
        var bound:=pose.below(i,hurdle.rise+.025-y)
        var clearance:=.026*_scale
        if u<.50:
            delta[i]=minf(0.,hurdle.front-d-bound.y-clearance)
        elif not hurdle.raised:
            delta[i]=maxf(0.,hurdle.back-d-bound.x+clearance)
        _plane[i]=rise if u>.5 else 0.
        f._track[i]=_along*d+Vector3.UP*y
    # Spread the correction over neighbouring frames so the recorded
    # pose does not acquire a one-frame jolt. Keep contact extrema.
    for loop in 2:
        var copy:=delta.duplicate()
        for i in range(_entry+1,delta.size()-1):
            var soft:float=(copy[i-1]+2.*copy[i]+copy[i+1])*.25
            delta[i]=minf(delta[i],soft) if i<(_push+_touch)*.5 else maxf(delta[i],soft)
    for i in range(_entry+1,delta.size()):
        var mix:=smoothstep(_entry,_entry+5,i)
        f._track[i]+=_along*(delta[i]*mix)
    landing_speed=hurdle.last_slope*HZ/(_touch-_push)

func follow_grade(f,raw:PackedVector3Array,first:int) -> void:
    contacts.merge(grade.contacts,true)
    rise=grade.rise
    _plane.resize(raw.size())
    f._track=raw.duplicate()
    # Lateral recovery travels past the first footfall. Use its own
    # ground height at each end of the flight, then follow the ground.
    var at_touch:=grade.sample(raw[f._last].dot(f._along))
    for i in range(first,raw.size()):
        var ground_y:=grade.sample(raw[i].dot(f._along))
        _plane[i]=ground_y
        if not f.grounded and i>f._first and i<f._last:
            var u:float=(i-f._first)/float(f._last-f._first)
            ground_y=lerpf(grade.takeoff,at_touch,u)
        f._track[i].y+=ground_y
    title="沿坡"

func _clear_rear(f) -> void:
    if hurdle.active or not is_finite(_back):return
    var offset:=0.
    for i in range(_entry+1,_touch):
        var p:Vector3=f._track[i]
        var bounds:=pose.below(i,_behind_top+.025-p.y)
        offset=maxf(offset,maxf(0.,.021-_back-p.dot(_along)-bounds.x))
    offset=minf(offset,.60*_scale)
    for i in range(_entry+1,_touch):
        var weight:=smoothstep(_entry,_entry+8,i)*(1.-smoothstep(_push+4,_touch,i))
        f._track[i]+=_along*(weight*offset)

var _tuck:=Vector2.ZERO

# With the torso between two faces the trailing leg can no longer clear
# the rear lip by moving the body. Keep the original ankle angle and
# close only the affected knee until the shoe clears the top.
func clear_trailing_foot(a:CharacterBody3D,dt:float) -> void:
    if rear_hit.is_empty() or not hurdle.active:return
    if a._flight.phase(a._elapsed)>.40 and _tuck.is_zero_approx():return
    var normal:Vector3=rear_hit.normal
    var sk:=a._anim.get_parent() as Skeleton3D
    var origin:=sk.global_position
    a._sole.lowest(false,sk.global_basis.transposed()*normal,true)
    var space:float=(origin-rear_hit.position).dot(normal)
    var needed:Vector2=Vector2.ONE*(.027*_scale-space)-a._sole.per_foot
    a._sole.lowest(false,sk.global_basis.transposed()*Vector3.UP,true)
    var edge:float=a._start.y+_behind_top+.013*_scale-origin.y
    for leg in 2:
        var push:=needed[leg] if a._sole.per_foot[leg]<edge else 0.
        _tuck[leg]=clampf(maxf(push,_tuck[leg]-dt*3.2*_scale),0.,.39*_scale)
    a.ref_links.plant.offset_feet(a,_tuck,normal,dt)

# For a downhill departure, a heel or palm in the broad pose envelope
# may be over the support we just left. Never pick another landing point.
func departure(a:CharacterBody3D) -> void:
    _joins(a,a.global_position)

# At a grazing angle a high face limits motion into it. Retain all travel
# along the wall and leave the recorded vertical clock alone.
func _glance(a:CharacterBody3D,f,width:float,span:Vector2) -> bool:
    if absf(_along.z)<.999:return false
    if hurdle.attempted or hurdle.active:return false
    var path:PackedVector3Array=f._track
    var extent:=maxf(path[_touch].dot(_along),path[-1].dot(_along))
    var wall:=hurdle.side_wall(a,_axis,extent,width)
    if wall.is_empty() or not a.GroundPatch.safe_surface(wall.collider) or absf(wall.normal.y)>.025:return false
    var normal:Vector3=wall.normal.slide(Vector3.UP).normalized()
    var into:float=-normal.dot(_axis)
    # At most 30 degrees into the wall. Direct approaches retain the grab.
    # Rotated collision normals can round the exact 30° dot product up.
    if into<=.0001 or (into>.50 and not is_equal_approx(into,.50)):return false
    var gap:float=(a.global_position-wall.position).dot(normal)
    if gap<a._capsule.radius-.003:return false
    var tangent:=_axis.slide(normal)
    var retained:=tangent.length()
    var forward:=tangent.normalized()
    # The arms need different room. Shift away only within the original
    # 20 mm skin padding, without enlarging the clearance we accept.
    var lateral:=Vector3.UP.cross(forward*_sign)
    var away:=signf(lateral.dot(normal))
    var side:=span.x if away>0. else span.y
    if gap-extent*into>maxf(side,a._capsule.radius):return false
    var offset:=clampf(side+a.safe_margin-gap,0.,.020*_scale)
    var adjusted:=path.duplicate()
    for i in range(_entry,path.size()):
        adjusted[i].z*=retained
        adjusted[i].x+=away*offset*smoothstep(_entry,_entry+6,i)
    for i in [_push,_touch,path.size()-1]:
        var at:=a.global_position+forward*(_sign*adjusted[i].z)+lateral*adjusted[i].x
        if not a.GroundPatch.supported(a,at,forward,_scale,true):return false
    f._track=adjusted
    wall_offset=offset
    if f.stride:landing_speed=f.stride.air_speed*retained
    _axis=forward
    glance_heading=forward*_sign
    title="沿墙"
    active=true
    return true

func plan(a:CharacterBody3D,f,take:Animation,basis:Basis) -> int:
    var bank:Dictionary=take.get_meta("ref_settings",{})
    var limit:=minf(bank.get("max_wall",1.16),a.fit.height*float(bank.get("body_ratio",.78)))
    if not take.has_meta("obstacle_profile"):return SideTerrain.plan(a,f,take,basis,limit)
    _along=f._along
    _sign=signf(_along.z)
    _axis=basis*_along
    _scale=a.fit.ratio
    _entry=roundi(f.entry*HZ)
    _push=f._first
    _touch=f._last
    var raw:PackedVector3Array=f._track
    _plane.resize(raw.size())
    var reach:=raw[_touch].dot(_along)
    pose=Envelope.new(take.get_meta("obstacle_profile"),_scale,_sign)
    var span:=Envelope.lateral_extents(take)*_scale
    var width:=maxf(a._capsule.radius,maxf(span.x,span.y))
    if a.perception.open_lane(_axis,reach,width):return PASS
    var pre:=maxf(0.,raw[_push].dot(_along))
    var peak:=0.
    for i in range(_push,_touch+1):peak=maxf(peak,raw[i].y)
    hurdle.peak=peak
    # A running recovery may continue well past the first footfall.
    # Measure the remaining stride too, otherwise on a descent the
    # second foot is scheduled on a fictitious horizontal shelf.
    var extent:=reach
    for i in range(_touch+1,raw.size()):extent=maxf(extent,raw[i].dot(_along))
    var push:=raw[_push].dot(_along)
    var brake:float=f.brake_span(raw)
    var graded:=grade.measure(a,_axis,extent,push,brake)
    if not graded and extent>reach+.001:graded=grade.measure(a,_axis,reach,push,brake)
    if not graded:hurdle.inspect(a,_axis,_sign<0.,limit,reach,pre,f.stride!=null)
    if not graded and _glance(a,f,width,span):return SOLVED
    _behind(a)
    if not graded:
        if hurdle.active:
            var clearance:=hurdle.rise+.085*_scale
            hurdle.peak=maxf(hurdle.peak,pose.required_peak(_push,_touch,clearance,Clearance.EDGE))
            if hurdle.peak>1.30*a.fit.height:
                cause="超出当前体型的翻转高度"
                return NO_ROUTE
        if hurdle.attempted and not hurdle.active:
            cause=hurdle.reason
            return NO_ROUTE
        if not hurdle.active and not is_finite(_back):return PASS
        if not hurdle.active and f._floor(a,a.position+_axis*reach)>=f.MIN_DROP:return PASS
    if f.stride:landing_speed=f.stride.air_speed
    if not graded:f._track=raw.duplicate()
    if graded:
        follow_grade(f,raw,_entry)
        _joins(a,a.position)
        _joins(a,grade.ground.position)
    elif hurdle.active:
        title="翻上台面" if hurdle.raised else "越过矮障"
        _remember(hurdle.contact)
        if hurdle.contact.has("support"):_remember(hurdle.contact.support)
        if hurdle.compact:
            _entry=maxi(_entry,_push-6)
            f.entry=_entry/HZ
        # Prefer a measured plant along the input axis. When the centre
        # misses the lip, clear the rise and let the motor judge contact.
        # The candidate height is never used to snap or steer the body.
        var distance:=hurdle.preferred
        uncertain_landing=true
        for n in 4:
            var along:=lerpf(hurdle.preferred,hurdle.minimum,n/3.)
            if _landing(a,along):
                uncertain_landing=false
                distance=along
                break
        if uncertain_landing:rise=hurdle.rise if hurdle.raised else 0.
        _fit_arc(f,distance,raw)
    var support:=Terrain.ground(a,a.position,.079,.10)
    if not support.is_empty():_remember(support)
    _clear_rear(f)
    active=true
    cause=""
    return SOLVED
