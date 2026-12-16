extends RefCounted
## The donor's 41 fitted samples cover either a left-palm support (R063)
## or a right-foot step (R062). Use the actor's precomputed skin offsets
## and the measured edge. The court dimensions never enter this calculation.
# A zero-end-speed cubic peaks at 1.5 times its average speed.
const APPROACH_SPEED:=7.5
const LIFT_PER_KEY:=.066
var track:Array
var first:int
var last:int
var entry:int
var _scale:float
var _foot:bool
var _terrain
var _depth:float
var _lateral:int
var support_delta:=0.

func prepare(terrain,profile:Dictionary,scale:float,start:int,duration:float) -> bool:
    track=profile.get("support_mm",[])
    if track.size()!=41 or track.size()!=profile.frames.size() or terrain.across:return false
    if terrain.kind not in [&"StepUp",&"LedgeUp"]:return false
    _terrain=terrain
    _scale=scale
    _foot=terrain.kind==&"StepUp"
    # Preserve enough of the approach to blend the outgoing jump.
    entry=mini(10 if _foot else 3,start)
    if _foot:
        first=23 if terrain.entering_from_air else 16
        # A shallower step only supports the foot later in the swing.
        while first<23 and track[first][1]*.001*scale>terrain.rise-.025:first+=1
        last=27
        _depth=132.
        _lateral=track[20][0]
    else:
        first=11
        last=19
        _depth=76.
        _lateral=track[14][0]
    # The pressure point lies to one side of the actor. On a grade the
    # two hand positions can differ by more than ten centimetres.
    var support:Vector3=terrain.side*_lateral-terrain.normal*_depth
    support_delta=-support.dot(terrain.top_up)*.001*scale/terrain.top_up.y
    if terrain.entering_from_air:
        var chord:=_anchor(first).distance_to(terrain.origin)
        var step_time:=maxf(.1,duration)/float(track.size()-1)
        var minimum:=ceili(1.50*chord/(APPROACH_SPEED*step_time))
        if not _foot:
            # The approaching fingers must clear the lip before they
            # receive the body weight. The hand goes over at sample 7.
            var lift:float=terrain.top.y-terrain.origin.y-track[7][1]*.001*scale
            minimum=maxi(minimum,first-7+ceili(maxf(0.,lift)/LIFT_PER_KEY))
        entry=mini(entry,maxi(0,first-minimum))
    return true

func _anchor(frame:int) -> Vector3:
    var v:Array=track[frame]
    var delta:Vector3=_terrain.side*float(_lateral-v[0])+_terrain.normal*(float(v[2])-_depth)-Vector3.UP*float(v[1])
    return _terrain.top+delta*.001*_scale+Vector3.UP*(.003+support_delta)

func point(frame:int) -> Vector3:
    if frame>=first and frame<=last:return _anchor(frame)
    # Hermite interpolation preserves the incoming/outgoing velocity of
    # the supporting limb while the free pose blends into/out of contact.
    var begin:=frame<first
    var k:=first if begin else last
    var span:=k-entry if begin else track.size()-1-k
    var t:float=(k-frame if begin else frame-k)/float(span)
    var plant:=_anchor(k)
    var other:Vector3=_terrain.origin if begin else _terrain.finish
    var tangent:=plant-_anchor(k+(1 if begin else -1))
    var p:=plant.lerp(other,t*t*(3.-2.*t))+tangent*span*t*(1.-t)*(1.-t)
    if begin:
        if _foot:
            var clearance:=.095*_scale if _terrain.entering_from_air else .046*_scale
            p.y+=clearance*smoothstep(0.,.36,t)*(1.-smoothstep(.36,1.,t))
        elif _terrain.entering_from_air:
            # Clear the lip before lowering the fingers into support.
            var arc:=smoothstep(0.,.30,t)*(1.-smoothstep(.30,1.,t))
            p+=(_terrain.normal*(.035*_scale)+Vector3.UP*.060)*arc
    return p

func near_support(frame:int) -> bool:
    return frame>=first-1 and frame<=last+1

func support_travel(frame:int,other:int) -> float:
    return absf(track[other][1]-track[frame][1])*.001*_scale
