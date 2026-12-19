extends RefCounted
## Adapted from REF02 0809743, library/links/grade.gd.
# A slope is a continuous support surface. Trace the capsule bottom during
# the push-off, then join the two support heights with a ballistic arc.
# A single small triangle on rough, otherwise continuous ground can
# be steeper than the average path. Still reject gaps, unsafe bodies,
# unwalkable slopes and abrupt changes between consecutive probes.
const MIN_UP:=.8660254 # cos(30 degrees)
var active:=false
var heights:=PackedFloat32Array()
var span:=0.
var _brake:=0.
var _rear:=0
var takeoff:=0.
var rise:=0.
var origin:=Vector3.ZERO
var ground:Dictionary={}
var contacts:Dictionary={}

# A landing may straddle a ramp and its flat continuation. Share this
# seam test with both ground-initiated and jump-linked turns.
static func joins(a:CharacterBody3D,at:Vector3,axis:Vector3,span:float) -> Array[Dictionary]:
    var result:Array[Dictionary]=[]
    var base:Dictionary=a.perception.ground(at,.10,.115)
    if base.is_empty():return result
    result.append(base)
    var side:=axis.cross(Vector3.UP)
    # Only check the four extremities. Require the neighbouring face
    # to continue the same ground plane or its grade at the seam.
    var depth:=span*tan(acos(MIN_UP))+.006
    for dir:Vector3 in [axis,-axis,side,-side]:
        var hit:Dictionary=a.perception.ground(base.position+dir*span,depth,depth,MIN_UP)
        if hit.is_empty() or hit.collider.is_in_group(&"no_traversal"):continue
        var slope:=maxf(absf(dir.dot(base.normal))/base.normal.y,absf(dir.dot(hit.normal))/hit.normal.y)
        if absf(hit.position.y-base.position.y)<=.006+slope*span:result.append(hit)
    return result

func _remember(hit:Dictionary) -> void:
    contacts[[hit.rid,hit.shape]]=true

func clear():
    active=false
    rise=0.
    takeoff=0.
    ground={}
    contacts.clear()

static func _level(a:CharacterBody3D,p:Vector3,range_y:float) -> Dictionary:
    # If the probe starts inside a wall, the hillside behind the solid
    # is not a support. An inside hit has no upward-facing normal.
    var hit:Dictionary=a.perception.ray(p+Vector3.UP*range_y,p-Vector3.UP*range_y,true)
    if hit.is_empty() or hit.normal.y<maxf(MIN_UP,cos(a.floor_max_angle)) or not a.GroundPatch.safe_surface(hit.collider):return {}
    return hit

static func _seat(hit:Dictionary,radius:float) -> float:
    # On a grade a vertical capsule touches the plane uphill of its axis.
    return hit.position.y+radius*(1./hit.normal.y-1.)+.0006

func measure(a:CharacterBody3D,dir:Vector3,distance:float,push:float,brake:=0.) -> bool:
    clear()
    if distance<=.01:return false
    origin=a.position
    span=distance
    var first:=_level(a,origin,.09)
    if first.is_empty():return false
    _remember(first)
    var radius:float=a._capsule.radius
    # A moving actor can brake in the direction opposite to a backflip.
    # Sample both legs of that path. Clamping signed travel to zero lets
    # the capsule climb the slope twice, causing a false fall at touchdown.
    _brake=maxf(brake,0.)
    _rear=ceili(_brake/.115) if _brake>.002 else 0
    var steps:=maxi(4,ceili(span/.115))
    var found:bool=first.normal.y<.9999
    var previous:Dictionary=first
    heights.resize(_rear+steps+1)
    heights[_rear]=0.
    for sign_dir:int in [-1,1]:
        var count:=steps if sign_dir>0 else _rear
        if not count:continue
        previous=first
        var dx:float=(span if sign_dir>0 else _brake)/count
        for i in range(1,count+1):
            var at:=origin+dir*(dx*i*sign_dir)
            at.y=previous.position.y
            var hit:=_level(a,at,.105)
            if hit.is_empty():return false
            var slope:float=maxf(absf(dir.dot(previous.normal))/previous.normal.y,absf(dir.dot(hit.normal))/hit.normal.y)
            if absf(hit.position.y-at.y)>slope*dx+.014:return false
            if hit.normal.y<.9999:found=true
            heights[_rear+sign_dir*i]=_seat(hit,radius)-origin.y
            _remember(hit)
            previous=hit
    var side:=dir.cross(Vector3.UP)
    if not found:
        # The heel can remain on a ramp when the capsule has just stepped
        # onto its flat continuation (including motion away from the foot).
        for d:Vector3 in [-dir,side,-side]:
            var foot:=_level(a,origin+d*.56*a.fit.ratio,.25*a.fit.ratio)
            if foot.is_empty() or foot.normal.y>=.9999:continue
            var incline:float=absf(d.dot(foot.normal))/foot.normal.y
            if absf(foot.position.y-first.position.y)>.56*incline*a.fit.ratio+.014:continue
            found=true
            break
    if not found:return false
    for offset in [dir*.22,-dir*.22,side*.19,-side*.19]:
        var foot:Vector3=previous.position+offset*a.fit.ratio
        var support:=_level(a,foot,.16)
        if support.is_empty():return false
        _remember(support)
        var slope:float=maxf(absf(offset.dot(previous.normal))/previous.normal.y,absf(offset.dot(support.normal))/support.normal.y)
        if absf(foot.y-support.position.y)>slope*a.fit.ratio+.026:return false
    ground=previous.duplicate()
    rise=heights[-1]
    ground.position.y=origin.y+rise
    takeoff=sample(push)
    active=true
    return true

func sample(walked:float) -> float:
    var pos:=_rear+clampf(walked/span,0.,1.)*float(heights.size()-1-_rear)
    if _rear and walked<0.:pos=_rear*clampf(1.+walked/_brake,0.,1.)
    var i:=mini(floori(pos),heights.size()-2)
    return lerpf(heights[i],heights[i+1],pos-float(i))
