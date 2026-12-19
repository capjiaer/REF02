extends RefCounted
## Read-only measurements in the take's own frame of reference. The source
## contains the primary skinned mesh, in mm. Public distances are metres.
# Order matches Surface.regions. Keep indexes even for fully trimmed boxes.
const REGIONS:=["躯干或头部","左臂","右臂","左腿","右腿"]
var _rows:Array
var _cell:float
var _scale:float
var _sign:float
var half_span:=0.

func _init(source:Dictionary,ratio:float,forward:float):
    _rows=source.frames
    _scale=ratio*.001
    _cell=source.step_mm*_scale
    _sign=signf(forward)
    for row:Array in _rows:
        var back:float=row[0]*_scale
        half_span=maxf(half_span,maxf(-back,back+(row.size()-1)*_cell))

# Extent of body parts below a given horizontal plane, in travel order.
func below(frame:int,height:float) -> Vector2:
    var row:Array=_rows[frame]
    var offset:float=row[0]*_scale
    var near:=INF
    var far:=-INF
    for j in range(1,row.size()):
        if row[j]*_scale<height:
            var d:=offset+_cell*(j-1)
            near=minf(near,d)
            far=maxf(far,d+_cell)
    return Vector2(near,far) if _sign>0. else Vector2(-far,-near)

# Minimum apex of a parabola whose middle portion must clear a surface.
# A split-leg take may drop its head far below the root during inversion.
func required_peak(push:int,touch:int,height:float,edge:float) -> float:
    var peak:=0.
    for i in range(push+1,touch):
        var u:=(i-push)/float(touch-push)
        if u<edge or u>1.-edge:continue
        var row:Array=_rows[i]
        var low:float=row.slice(1).min()*_scale
        peak=maxf(peak,(height-minf(0.,low))/(4.*u*(1.-u)))
    return peak

# The broad interval and each optional body part share the same local
# frame, scaling and trajectory adjustment.
static func _map(box:AABB,interval:int,path:PackedVector3Array,ratio:float,flight) -> AABB:
    if not is_equal_approx(ratio,1.):
        var expanded:=AABB()
        for k in range(interval*3,interval*3+4):
            var at:Vector3=path[mini(k,path.size()-1)] if not path.is_empty() else Vector3.ZERO
            var scaled:=AABB(at+(box.position-at)*ratio,box.size*ratio)
            expanded=scaled if not expanded.has_volume() else scaled.merge(expanded)
        var base:=maxf(.024,expanded.position.y)
        box=AABB(Vector3(expanded.position.x,base,expanded.position.z),
                 Vector3(expanded.size.x,maxf(.001,expanded.end.y-base),expanded.size.z))
    return flight.sweep(box,interval) if flight else box

# Legacy packs store an additional tail box in each interval.
static func _body_stride(animation:Animation,boxes:Array) -> int:
    var count:=ceili((int(animation.get_meta("frames"))-1)/3.)
    if count<=0 or boxes.is_empty() or boxes.size()%count!=0:return 0
    return roundi(float(boxes.size())/count)

static func lateral_extents(animation:Animation) -> Vector2:
    var boxes:Array=animation.get_meta("clearance",[])
    var stride:=_body_stride(animation,boxes)
    if not stride:return Vector2.ZERO
    var span:=Vector2.ZERO
    for i in range(0,boxes.size(),stride):
        var box:AABB=boxes[i]
        span=span.max(Vector2(-box.position.x,box.end.x))
    return span

static func volumes(animation:Animation,ratio:float,flight) -> Array[AABB]:
    var result:Array[AABB]=[]
    var boxes:Array=animation.get_meta("clearance")
    var stride:=_body_stride(animation,boxes)
    if not stride:return result
    var count:=roundi(float(boxes.size())/stride)
    var path:PackedVector3Array=animation.get_meta("trajectory",PackedVector3Array())
    for i in count:
        # Preserve indices even when an entry or exit trims an interval.
        result.append(_map(boxes[i*stride],i,path,ratio,flight))
    return result

# Work backwards from the first low pose that would hit the rim even
# with zero approach. At the preceding sample the borrowed ascent must
# already have cleared it. The original poses and landing clock survive.
static func lift_before(take:Animation,f,ratio:float,n:Vector3,gap:float,rise:float) -> int:
    var boxes:Array=take.get_meta("clearance_frames")
    var first:int=f._first
    for i in range(f._last-1,0,-1):
        var low:=INF
        for j in REGIONS.size():
            var box:AABB=boxes[i*REGIONS.size()+j]
            box=box.merge(boxes[(i-1)*REGIONS.size()+j])
            var near:float=box.get_center().dot(n)-box.size.dot(n.abs())*.5
            if gap+near*ratio<.012:low=minf(low,box.position.y*ratio)
        if low>=rise+.012:continue
        while first>4 and f.side_height((i-1-first)/float(f._last-first),rise)+low<rise+.012:
            first-=1
    return first

static func centered_inset(take:Animation,path:PackedVector3Array,start:int,ratio:float,n:Vector3,gap:float,height:float) -> float:
    var boxes:Array=take.get_meta("clearance_frames")
    var need:=0.
    for i in range(start+1,path.size()):
        for part in REGIONS.size():
            var b:=_at(boxes,path[i-1],i-1,part,ratio).merge(_at(boxes,path[i],i,part,ratio))
            if b.position.y>height+.012:continue
            need=maxf(need,.012-gap-b.get_center().dot(n)+b.size.dot(n.abs())*.5)
    return need

# Only shorten the approach enough to keep low limbs in front of the rim.
# This is a support distance, measured along the face normal in rig space.
static func takeoff_inset(take:Animation,path:PackedVector3Array,f,ratio:float,n:Vector3,gap:float,rise:float) -> float:
    var boxes:Array=take.get_meta("clearance_frames")
    var needed:=0.
    var entry:=roundi(f.entry*f.HZ)
    for i in range(entry+1,f._last):
        if path[i-1].y>rise+.08:break
        var weight:=minf(side_weight(f,i-1),side_weight(f,i))
        if weight<=0.:continue
        for part in REGIONS.size():
            var a:=_at(boxes,path[i-1],i-1,part,ratio)
            var b:=a.merge(_at(boxes,path[i],i,part,ratio))
            if b.position.y>rise+.012:continue
            var near:float=b.get_center().dot(n)-b.size.dot(n.abs())*.5
            needed=maxf(needed,(.012-gap-near)/weight)
    return minf(needed/-n.dot(f._along),path[f._first].dot(f._along))

static func side_weight(f,frame:int) -> float:
    return smoothstep(roundi(f.entry*f.HZ),f._first,frame)*(1.-smoothstep(f._first,f._last,frame))

static func _at(boxes:Array,point:Vector3,frame:int,region:int,ratio:float) -> AABB:
    var body:AABB=boxes[frame*REGIONS.size()+region]
    return AABB(point+body.position*ratio,body.size*ratio)

# Translate each body part at the instant when it actually occupies
# this volume. Keep the 20 mm padding and cover the whole in-between.
static func timed_parts(interval:int,region:int,animation:Animation,ratio:float,flight) -> Array[AABB]:
    var result:Array[AABB]=[]
    var boxes:Array=animation.get_meta("clearance_frames")
    var first:=interval*3
    var last:=mini(first+3,int(animation.get_meta("frames"))-1)
    if flight.adapted_side():first=maxi(first,roundi(flight.entry*flight.HZ))
    elif first<roundi(flight.entry*flight.HZ):return result
    var previous:=AABB()
    for frame in range(first,last+1):
        var current:=_at(boxes,flight.sample(frame/flight.HZ),frame,region,ratio)
        if frame>first:
            var bounds:=previous.merge(current)
            var floor_y:float=-flight.drop
            if flight.side_rise() and frame>=flight._last and region>=3 and bounds.position.y>=flight.terrain.rise-.024*ratio:
                floor_y=flight.terrain.rise
            # On a continuous slope the support is a verified contact.
            # Clipping at the launch height would hide a descending heel.
            var graded:bool=flight.terrain.grade.active and not flight.side_rise() and flight.drop==0.
            result.append(bounds if graded else flight.above_floor(bounds,floor_y))
        previous=current
    return result

static func parts(interval:int,animation:Animation,ratio:float,flight) -> Array[AABB]:
    var result:Array[AABB]=[]
    if not animation.has_meta("clearance_detail"):return result
    var boxes:Array=animation.get_meta("clearance_detail")
    var path:PackedVector3Array=animation.get_meta("trajectory",PackedVector3Array())
    var first:=interval*REGIONS.size()
    for i in range(first,first+REGIONS.size()):
        result.append(_map(boxes[i],interval,path,ratio,flight))
    return result
