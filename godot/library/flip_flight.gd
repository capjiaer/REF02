extends RefCounted
## Retarget a recorded flip to the measured takeoff and landing surfaces.
## Times in public methods are always the original animation clock in seconds.
## The controller, support, buffered roll and replay all address the same pose.
const MotionPath=preload("res://library/motion_path.gd")
const TerrainFlip=preload("res://library/links/flip_terrain.gd")
var terrain:=TerrainFlip.new()
const HZ:=60.
const GRAVITY:=16.8
const MIN_DROP:=.10
const MAX_DROP:=6.
const FOOT_INSET:=.13
const MAX_EXTENSION:=1.45

var drop:=0.
var open_end:=false
var entry:=0.
var push:=0.
var touch:=0.
var seconds:=0.
var _speed:=0.
var _track:=PackedVector3Array()
var _baked:=PackedVector3Array()
var stride:RefCounted
var _reference:=PackedVector3Array()
var _turn_time:=0.
var side_lead:=0
var wall_lead:=0.
var stationary:=false
# A wall met after touchdown can take away the last recovery steps.
# Keep playing the compression while support exists.
var braked:=false
var brake_trim:=0.
var grounded:=false
var _lip_allowance:=0.
var lip_extra:=0.

# Borrow only the distance, rise and clock between two contact frames.
# Aerial poses, both plants and the clearance envelopes belong to the
# played clip. Never mutate a shared Animation or its recorded root.
func match_turn(source:Animation,span:Dictionary) -> void:
    if span.is_empty():return
    var path:PackedVector3Array=source.get_meta("trajectory")
    _reference=path.slice(span.first,span.limit+1)
    _turn_time=(_reference.size()-1)/HZ/float(source.get_meta("play_rate",1.))

func matched() -> bool:
    return _turn_time>0.

func _match_air() -> void:
    _track=_baked.duplicate()
    var offset:=_reference[0]
    for i in range(_first+1,_last+1):
        var phase:=(i-_first)/float(_last-_first)
        var p:=MotionPath.sample(_reference,phase)-offset
        _track[i]=_baked[_first]+_along*p.slide(Vector3.UP).length()+Vector3.UP*p.y
    var shift:=_track[_last]-_baked[_last]
    for i in range(_last+1,_track.size()):_track[i]=_baked[i]+shift

# Preserve the reference root used by the skin envelopes. The alternate
# path is only a change of displacement, never a change of bone poses.
func _shape_run() -> void:
    _baked=_track
    if not stride and entry<=0.:return
    _track=_track.duplicate()
    var begin:=roundi(entry*HZ)
    var origin:=_baked[begin]*Vector3(1.,0.,1.)
    var stop:=0.
    for i in _track.size():
        if not stride:
            _track[i]=_baked[i]-origin
            continue
        var at:=maxf(0.,i/HZ-entry)
        var forward:float=stride.approach_length*stride.push_fraction(at/stride.approach_time)
        if i>_first:
            forward=stride.approach_length+stride.air_speed*minf(i/HZ-push,touch-push)
        if i>_last:
            var u:=(i-_last-.5)/float(_track.size()-1-_last)
            stop+=stride.air_speed*stride.brake_factor(u)/HZ
        _track[i]=_along*(forward+stop)+Vector3.UP*_baked[i].y

# Skip the pause in R058/R059. Pay back the skipped horizontal step
# over the remaining plant with zero correction speed at liftoff.
func _trim_side_approach() -> void:
    if side_lead<=0 or _first<=side_lead:return
    var first:=_first-side_lead
    entry=first/HZ
    if not matched():_track=_track.duplicate()
    var offset:=_track[first].slide(Vector3.UP)
    for i in range(first,_first):
        var remaining:=(_first-i)/float(side_lead)
        _track[i]-=offset*remaining*remaining

func landing_speed() -> float:
    if terrain.active:return terrain.landing_speed
    return ((_land-_launch)*Vector3(1.,0.,1.)).length()/seconds if drop>0. or open_end else stride.air_speed
var _along:=Vector3.ZERO
var _origin:=Vector3.ZERO
var _launch:=Vector3.ZERO
var _land:=Vector3.ZERO
var _scale:=1.
var _first:=0
var _last:=0

func _floor(actor: CharacterBody3D,point: Vector3) -> float:
    return actor.perception.drop_at(point,MAX_DROP,MIN_DROP)

func _prepare_step(room: float,behind: float) -> void:
    # Cut at the last plant if a full approach would run past the lip.
    # Only shorten the lead-in. Do not skip the launch or play it backwards.
    var start:=roundi(entry*HZ)
    while start<_first-11 and (_track[_first]-_track[start]).dot(_along)>room:
        start+=1
    entry=start/HZ
    _origin=_track[start]*Vector3(1,0,1)
    for i in range(start,_first+1):
        var d:=(_track[i]-_origin).dot(_along)
        if d>room:
            _scale=minf(_scale,room/d)
        if -d>behind:
            _scale=minf(_scale,behind/-d)
    _launch=_step(_track[_first])

func _step(raw: Vector3) -> Vector3:
    return (raw-_origin)*Vector3(_scale,1.,_scale)

# Ground-based rolls, steps, slides and cartwheels retain their
# captured support sequence. Only the reference plane moves underneath.
func ground_track(actor:CharacterBody3D,take:Animation,facing:Basis,dodge:=false) -> bool:
    _baked=take.get_meta("trajectory",PackedVector3Array())
    if _baked.size()<2:return false
    _along=_baked[-1].slide(Vector3.UP).normalized()
    _last=_baked.size()-1
    touch=_last/HZ
    grounded=true
    _track=_baked
    var shifted:=dodge and terrain.SideTerrain.leave_wall(actor,self,take,facing)
    if follow_surface(actor,facing,_track):return true
    return shifted and actor.GroundPatch.grounded_path(actor,take,facing.z,actor.body_scale)

func backwards() -> bool:
    return not grounded and _along.z<-.999

func brake_span(path:PackedVector3Array) -> float:
    var span:=0.
    for i in range(roundi(entry*HZ),mini(path.size(),_first+1)):
        span=maxf(span,-path[i].dot(_along))
    return span

# A recorded stop before a reversal can travel opposite to the leap.
# Scale only that approach and release the offset by touchdown. Keep
# the source pose, vertical arc, contact times and landing position.
func _fit_brake(actor:CharacterBody3D,facing:Basis) -> void:
    var span:=brake_span(_track)
    if span<.03:return
    var room:float=actor.perception.brake_room(-(facing*_along),span)
    if room>=span-.0001:return
    brake_trim=span-room
    var peak:=roundi(entry*HZ)
    for i in range(peak,_first+1):
        if -_track[i].dot(_along)>=span-.0001:peak=i
    _track=_track.duplicate()
    for i in range(roundi(entry*HZ),_last):
        var w:=maxf(0.,-_track[i].dot(_along)/span) if i<=peak else 1.-smoothstep(peak,_last,i)
        _track[i]+=_along*(brake_trim*w)

func follow_surface(actor:CharacterBody3D,facing:Basis,path:PackedVector3Array) -> bool:
    var span:=0.
    for point in path:span=maxf(span,point.dot(_along))
    if not terrain.grade.measure(actor,facing*_along,span,path[_first].dot(_along),brake_span(path)):return false
    terrain.follow_grade(self,path,0)
    terrain.active=true
    return true

func plan(actor: CharacterBody3D,anim: Animation,facing: Basis,radius: float,cell:Dictionary={}) -> bool:
    _track=anim.get_meta("trajectory")
    var marks: Array=anim.get_meta("markers")
    if not cell.is_empty():
        _first=cell.first
        _last=cell.limit
    else:
        # Multi-stage stunts still use their own last pair of contacts.
        _first=int(marks[-2][1])
        _last=int(marks[-1][1])
    push=_first/HZ
    touch=_last/HZ
    _along=(_track[_last]*Vector3(1,0,1)).normalized()
    _shape_run()
    if matched():
        _match_air()
        # advance() is driven in source clip seconds, including play_rate.
        _turn_time*=float(anim.get_meta("play_rate",1.))
    _trim_side_approach()
    if stationary:return terrain.SideTerrain.centered(actor,self,anim,facing)
    terrain.SideTerrain.leave_wall(actor,self,anim,facing)
    if anim.has_meta("obstacle_profile") and backwards():
        _fit_brake(actor,facing)
    if not anim.has_meta("obstacle_profile") and not anim.has_meta("clearance_frames"):
        if follow_surface(actor,facing,_track):return true
    var measured:=terrain.plan(actor,self,anim,facing)
    if measured!=TerrainFlip.PASS:return measured==TerrainFlip.SOLVED
    var axis:=facing*_along
    var home:=actor.global_position
    var reach:=_track[_last].dot(_along)
    # A lead foot can land on top while the recovery would step off.
    # Shorten just the recovery; never drop the flight to a different floor.
    if stride and _floor(actor,home+axis*reach)<MIN_DROP:
        for i in range(_last+1,_track.size()):
            var dist:=_track[i].dot(_along)
            if _floor(actor,home+axis*(dist+FOOT_INSET))>=MIN_DROP:
                for j in range(i,_track.size()):_track[j]=_track[i-1]
                break
    reach=maxf(reach,_track[-1].dot(_along)) if not stride else reach
    var lower:=_floor(actor,home+axis*reach)
    if lower<MIN_DROP:
        return absf(_along.x)<=.999 or _crown_clear(actor,facing)
    var free_exit:=anim.has_meta("obstacle_profile")
    open_end=lower>MAX_DROP
    if open_end and not free_exit:return false
    var lip:float=actor.perception.rim_distance(axis,reach,MIN_DROP)
    # The round-off needs space for two real hand plants and a rebound.
    # Do not remove the support portion of a multi-contact skill.
    if marks.size()>2 and lip<_track[_first].dot(_along)+FOOT_INSET:
        return false
    var rear:=1.
    if _floor(actor,home-axis*rear)>=MIN_DROP:
        rear=actor.perception.rim_distance(-axis,rear,MIN_DROP)
    _prepare_step(maxf(0.,lip-FOOT_INSET),maxf(0.,rear-FOOT_INSET))
    drop=0. if open_end else lower
    var crest:=.0
    for i in range(_first,_last+1):
        crest=maxf(crest,_track[i].y)
    _speed=sqrt(2.*GRAVITY*maxf(.48,crest-_launch.y))
    _land=_track[_last]-_track[_first]+_launch
    # Keep the horizontal velocity from the recorded flight. There is
    # no sideways target search. A missing landing simply ends the turn
    # at takeoff height and passes the current velocity to locomotion.
    var level_time:=(_speed+sqrt(_speed*_speed+2.*GRAVITY*_launch.y))/GRAVITY
    var span:=(_land-_launch).dot(_along)
    seconds=(_speed+sqrt(_speed*_speed+2.*GRAVITY*(_launch.y+drop)))/GRAVITY
    var extra:=span*(seconds/level_time-1.)
    var required:=(lip+radius+.08-_launch.dot(_along))*seconds/level_time-span
    if free_exit:terrain.departure(actor)
    if not open_end and required<=MAX_EXTENSION:
        _land.y+=.001-drop
        var extension:=clampf(maxf(extra,required),0.,MAX_EXTENSION)
        _land+=_along*extension
        if matched():_lip_allowance=minf(FOOT_INSET*seconds/level_time,MAX_EXTENSION-extension)
        if _supported(actor,home,axis):return not side_drop() or _crown_clear(actor,facing)
    if not free_exit:return false
    open_end=true
    drop=0.
    seconds=level_time
    _land=_track[_last]-_track[_first]+_launch
    # Clear the lip by our own radius while turning. Never project
    # sideways or steer towards any destination beyond the ledge.
    _land+=_along*maxf(0.,lip+radius+.08-_land.dot(_along))
    return true

# A neighbouring rim may extend past the measured launch edge. Give
# the athlete up to one extra foot inset as they cross takeoff height.
# Do not change heading, gravity, contact time or the chosen floor.
func reserve_lip(actor:CharacterBody3D,facing:Basis,interval:int) -> bool:
    if _lip_allowance<=0. or lip_extra>0.:return false
    if interval*3<(_first+_last)*.5 or interval*3>=_last:return false
    var original:=_land
    _land+=_along*_lip_allowance
    if _supported(actor,actor.global_position,facing*_along) and _crown_clear(actor,facing):
        terrain.cause=""
        lip_extra=_lip_allowance
        return true
    _land=original
    return false

func _supported(actor:CharacterBody3D,home:Vector3,axis:Vector3) -> bool:
    var side:=Vector3.UP.cross(axis)*.20
    for point in [_land,sample((_track.size()-1)/HZ)]:
        var centre:=home+axis*_along.dot(point)
        for offset: Vector3 in [Vector3.ZERO,side,-side,axis*.18,-axis*.18]:
            if absf(_floor(actor,centre+offset)-drop)>.035:return false
    return true

func exit_velocity() -> Vector3:
    if seconds<=.0:
        # A moving landing vanished after planning. Sample the last
        # airborne frames, before the recorded standing recovery.
        var v:=(_track[_last]-_track[_last-3])*(HZ/3.)
        var span:=touch-push
        if matched():
            v*=span/_turn_time
            span=_turn_time
        v.y=minf(v.y,-GRAVITY*span*.5)
        return v
    var v:=(_land-_launch)/seconds
    v.y=_speed-GRAVITY*seconds
    return v

func plant_duration() -> float:
    if stationary and side_lead>0 and entry==0.:return maxi(12,side_lead+1)/HZ
    return push-entry

func advance(at: float,dt: float) -> float:
    # Consume fractional ticks at both boundaries, including at 30 Hz.
    var duration:=seconds if drop>0. or open_end else _turn_time
    if duration<=0.:return at+dt
    if at<push:
        var speed:=(push-entry)/plant_duration()
        var step:=minf((push-at)/speed,dt)
        at=minf(push,at+step*speed)
        dt-=step
    if dt>0. and at<touch:
        var rate:=(touch-push)/duration
        var step:=minf((touch-at)/rate,dt)
        at=minf(touch,at+step*rate)
        dt-=step
    return at+dt

func phase(at: float) -> float:
    return clampf((at-push)/(touch-push),0.,1.)

func sample(at: float) -> Vector3:
    var raw:=MotionPath.sample(_track,at*HZ/(_track.size()-1))
    if (drop==0. and not open_end) or terrain.active:return raw
    if at<=push:
        return _step(raw)
    if at>=touch:
        return _land+(raw-_track[_last])
    var u:=phase(at)
    var t:=u*seconds
    var point:=_launch.lerp(_land,u)
    point.y=_launch.y+_speed*t-.5*GRAVITY*t*t
    return point

func side_height(u:float,rise:float) -> float:
    return MotionPath.sample(_reference,u).y-_reference[0].y+rise*smoothstep(0.,1.,u)

# Close to a ledge, lift from the current support before leaning across
# the edge. No shove backwards. Ease into lateral travel after the rise.
func vertical_start(path:PackedVector3Array,rise:float) -> void:
    var length:=_last-_first
    var wait:=0.
    while wait<.31 and side_height(wait,rise)<rise+.035:wait+=1./length
    for i in _last:
        var u:=maxf(0.,(i-_first)/float(length))
        var t:=maxf(0.,(u-wait)/(1.-wait))
        path[i]=_along*path[_last].dot(_along)*t*t*(2.-t)+Vector3.UP*side_height(u,rise)

func adapted_side() -> bool:
    return not grounded and absf(_along.x)>.999 and (terrain.active or side_drop() or wall_lead>0.)

func side_rise() -> bool:
    return matched() and terrain.step_up

func side_drop() -> bool:
    return matched() and drop>=MIN_DROP

func _crown_clear(actor:CharacterBody3D,facing:Basis) -> bool:
    var path:=_track
    if side_drop() or (absf(_along.x)>.999 and entry>0.):
        path=PackedVector3Array()
        for i in _track.size():path.append(sample(maxf(entry,i/HZ)))
    var frame:int=actor.perception.crown_obstruction(facing,path)
    if frame<0:return true
    terrain.cause="预计头顶净空受阻 · 第 %d 帧"%frame
    return false

func sweep(box: AABB,interval: int) -> AABB:
    # surface.py exports an envelope per three donor samples, per body part.
    # Translate both ends and their midpoint. The lower floor is valid support.
    var first:=interval*3
    var last:=mini(first+3,_track.size()-1)
    if (open_end and first>=_last) or last<=roundi(entry*HZ):
        return AABB()
    var bounds:=AABB()
    for i in range(maxi(first,roundi(entry*HZ)),last+1):
        var delta:=sample(i/HZ)-_baked[i]
        var moved:=AABB(box.position+delta,box.size)
        bounds=bounds.merge(moved) if bounds.has_volume() else moved
    return bounds if terrain.active else above_floor(bounds,-drop)

func above_floor(bounds:AABB,base:float) -> AABB:
    var floor_y:=base+.028
    if bounds.position.y<floor_y:
        bounds.size.y-=floor_y-bounds.position.y
        bounds.position.y=floor_y
    return bounds
