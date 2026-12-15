extends RefCounted
# A slope is a continuous support surface. Trace the capsule bottom during
# the push-off, then join the two support heights with a ballistic arc.
const MIN_UP:=.91
var active:=false
var heights:=PackedFloat32Array()
var span:=0.
var takeoff:=0.
var rise:=0.
var origin:=Vector3.ZERO
var ground:Dictionary={}

func clear():
    active=false
    rise=0.
    takeoff=0.
    ground={}

static func _level(a:CharacterBody3D,p:Vector3,range_y:float) -> Dictionary:
    var hit:Dictionary=a._ray(p+Vector3.UP*range_y,p-Vector3.UP*range_y)
    if hit.is_empty() or hit.normal.y<MIN_UP or not hit.collider is StaticBody3D:return {}
    if hit.collider.is_in_group("no_traversal"):return {}
    return hit

static func _seat(hit:Dictionary,radius:float) -> float:
    # On a grade a vertical capsule touches the plane uphill of its axis.
    return hit.position.y+radius*(1./hit.normal.y-1.)+.0006

func measure(a:CharacterBody3D,dir:Vector3,distance:float,push:float) -> bool:
    clear()
    origin=a.position
    span=distance
    var first:=_level(a,origin,.09)
    if first.is_empty():return false
    var radius:float=a.collider.shape.radius
    var steps:=maxi(4,ceili(span/.115))
    var dx:=span/steps
    var found:bool=first.normal.y<.9999
    var previous:Dictionary=first
    heights.resize(steps+1)
    heights[0]=0.
    for i in range(1,steps+1):
        var at:=origin+dir*(dx*i)
        at.y=previous.position.y
        var hit:=_level(a,at,.105)
        if hit.is_empty():return false
        var slope:float=maxf(absf(dir.dot(previous.normal))/previous.normal.y,absf(dir.dot(hit.normal))/hit.normal.y)
        if absf(hit.position.y-at.y)>slope*dx+.014:return false
        if hit.normal.y<.9999:found=true
        heights[i]=_seat(hit,radius)-origin.y
        previous=hit
    if not found:return false
    var side:=dir.cross(Vector3.UP)
    for offset in [dir*.22,-dir*.22,side*.19,-side*.19]:
        var foot:Vector3=previous.position+offset*a.fit.factor
        var support:=_level(a,foot,.16)
        if support.is_empty():return false
        var slope:float=maxf(absf(offset.dot(previous.normal))/previous.normal.y,absf(offset.dot(support.normal))/support.normal.y)
        if absf(foot.y-support.position.y)>slope*a.fit.factor+.026:return false
    ground=previous.duplicate()
    rise=heights[-1]
    ground.position.y=origin.y+rise
    takeoff=sample(push)
    active=true
    return true

func sample(walked:float) -> float:
    var pos:=clampf(walked/span,0.,1.)*float(heights.size()-1)
    var i:=mini(floori(pos),heights.size()-2)
    return lerpf(heights[i],heights[i+1],pos-float(i))
