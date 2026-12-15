extends RefCounted
## Retarget a recorded, level-ground flip onto a lower landing.
## Times in public methods are always the original animation clock in seconds.
## The controller, support, buffered roll and replay all address the same pose.
const MotionPath=preload("res://library/motion_path.gd")
const HZ:=60.
const GRAVITY:=16.8
const MIN_DROP:=.10
const MAX_DROP:=6.
const FOOT_INSET:=.13
const MAX_EXTENSION:=1.45

var drop:=0.
var entry:=0.
var push:=0.
var touch:=0.
var seconds:=0.
var _speed:=0.
var _track:=PackedVector3Array()
var _baked:=PackedVector3Array()
var stride:RefCounted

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

func landing_speed() -> float:
    return ((_land-_launch)*Vector3(1.,0.,1.)).length()/seconds if drop>0. else stride.air_speed
var _along:=Vector3.ZERO
var _origin:=Vector3.ZERO
var _launch:=Vector3.ZERO
var _land:=Vector3.ZERO
var _scale:=1.
var _first:=0
var _last:=0

func _floor(actor: CharacterBody3D,point: Vector3) -> float:
    var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.075,point-Vector3.UP*(MAX_DROP+.1),actor.collision_mask)
    var hit:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
    if hit.is_empty() or hit.normal.y<.97:
        return INF
    return point.y-hit.position.y

func _edge(actor: CharacterBody3D,axis: Vector3,distance: float) -> float:
    var lo:=0.
    var hi:=distance
    for i in 11:
        var mid:=(lo+hi)*.5
        if _floor(actor,actor.global_position+axis*mid)<MIN_DROP:
            lo=mid
        else:
            hi=mid
    return lo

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

func plan(actor: CharacterBody3D,anim: Animation,facing: Basis,radius: float) -> bool:
    _track=anim.get_meta("trajectory")
    var marks: Array=anim.get_meta("markers")
    _first=int(marks[-2][1])
    _last=int(marks[-1][1])
    push=_first/HZ
    touch=_last/HZ
    _along=(_track[_last]*Vector3(1,0,1)).normalized()
    _shape_run()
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
        return true
    if lower>MAX_DROP:
        return false
    var lip:=_edge(actor,axis,reach)
    # The round-off needs space for two real hand plants and a rebound.
    # Do not remove the support portion of a multi-contact skill.
    if marks.size()>2 and lip<_track[_first].dot(_along)+FOOT_INSET:
        return false
    var rear:=1.
    if _floor(actor,home-axis*rear)>=MIN_DROP:
        rear=_edge(actor,-axis,rear)
    _prepare_step(maxf(0.,lip-FOOT_INSET),maxf(0.,rear-FOOT_INSET))
    drop=lower
    var crest:=.0
    for i in range(_first,_last+1):
        crest=maxf(crest,_track[i].y)
    _speed=sqrt(2.*GRAVITY*maxf(.48,crest-_launch.y))
    _land=_track[_last]-_track[_first]+_launch
    # Stop just above the measured plane. A sub-millimetre overlap would
    # make the final floor probe start inside the ground on some ticks.
    _land.y+=.001-drop
    seconds=(_speed+sqrt(_speed*_speed+2.*GRAVITY*(_launch.y-_land.y)))/GRAVITY
    # Keep moving away from the ledge throughout the extra descent. Clear
    # the near rim with the whole capsule before going below launch level.
    var level_time:=(_speed+sqrt(_speed*_speed+2.*GRAVITY*_launch.y))/GRAVITY
    var span:=(_land-_launch).dot(_along)
    var extra:=span*(seconds/level_time-1.)
    var required:=(lip+radius+.08-_launch.dot(_along))*seconds/level_time-span
    if required>MAX_EXTENSION:
        return false
    _land+=_along*clampf(maxf(extra,required),0.,MAX_EXTENSION)
    # A valid touchdown also needs room under both feet and the recovery step.
    var side:=Vector3.UP.cross(axis)*.20
    for point in [_land,sample((_track.size()-1)/HZ)]:
        var centre:=home+axis*_along.dot(point)
        for offset: Vector3 in [Vector3.ZERO,side,-side,axis*.18,-axis*.18]:
            if absf(_floor(actor,centre+offset)-drop)>.035:
                return false
    return true

func advance(at: float,dt: float) -> float:
    # Consume fractional ticks at both boundaries, including at 30 Hz.
    if drop==0.:return at+dt
    if at<push:
        var step:=minf(push-at,dt)
        at+=step
        dt-=step
    if dt>0. and at<touch:
        var rate:=(touch-push)/seconds
        var step:=minf((touch-at)/rate,dt)
        at=minf(touch,at+step*rate)
        dt-=step
    return at+dt

func phase(at: float) -> float:
    return clampf((at-push)/(touch-push),0.,1.)

func sample(at: float) -> Vector3:
    var raw:=MotionPath.sample(_track,at*HZ/(_track.size()-1))
    if drop==0.:return raw
    if at<=push:
        return _step(raw)
    if at>=touch:
        return _land+(raw-_track[_last])
    var u:=phase(at)
    var t:=u*seconds
    var point:=_launch.lerp(_land,u)
    point.y=_launch.y+_speed*t-.5*GRAVITY*t*t
    return point

func sweep(box: AABB,interval: int) -> AABB:
    # surface.py exports an envelope per three donor samples, per body part.
    # Translate both ends and their midpoint. The lower floor is valid support.
    var first:=interval*3
    var last:=mini(first+3,_track.size()-1)
    if last<=roundi(entry*HZ):
        return AABB()
    var bounds:=AABB()
    for i in range(maxi(first,roundi(entry*HZ)),last+1):
        var delta:=sample(i/HZ)-_baked[i]
        var moved:=AABB(box.position+delta,box.size)
        bounds=bounds.merge(moved) if bounds.has_volume() else moved
    var floor_y:=-drop+.028
    if bounds.position.y<floor_y:
        bounds.size.y-=floor_y-bounds.position.y
        bounds.position.y=floor_y
    return bounds
