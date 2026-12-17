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

static func volumes(animation:Animation,ratio:float,flight) -> Array[AABB]:
    var result:Array[AABB]=[]
    var boxes:Array=animation.get_meta("clearance")
    var count:=ceili((int(animation.get_meta("frames"))-1)/3.)
    if count<=0 or boxes.is_empty() or boxes.size()%count!=0:return result
    # Legacy packs stored a tail beside the main body in each interval.
    var stride:=roundi(float(boxes.size())/count)
    var path:PackedVector3Array=animation.get_meta("trajectory",PackedVector3Array())
    for i in count:
        # Preserve indices even when an entry or exit trims an interval.
        result.append(_map(boxes[i*stride],i,path,ratio,flight))
    return result

# Translate each body part at the instant when it actually occupies
# this volume. Keep the 20 mm padding and cover the whole in-between.
static func timed_parts(interval:int,region:int,animation:Animation,ratio:float,flight) -> Array[AABB]:
    var result:Array[AABB]=[]
    var boxes:Array=animation.get_meta("clearance_frames")
    var first:=interval*3
    var last:=mini(first+3,int(animation.get_meta("frames"))-1)
    if first<roundi(flight.entry*flight.HZ):return result
    var previous:=AABB()
    for frame in range(first,last+1):
        var body:AABB=boxes[frame*REGIONS.size()+region]
        var current:=AABB(flight.sample(frame/flight.HZ)+body.position*ratio,body.size*ratio)
        if frame>first:result.append(flight.above_floor(previous.merge(current)))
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
