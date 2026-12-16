extends RefCounted
## Measure the ground crossed by the actual jump. Only verified top faces
## get a support allowance. A second shape on the same body still blocks.
const Ground=preload("res://library/ground_patch.gd")
const Grade=preload("res://library/links/grade.gd")
var _top:Dictionary={}
var _base:=0.

func _support(a:CharacterBody3D,point:Vector3) -> void:
    var hit:Dictionary=a.perception.ground(point,.033,maxf(.09,point.y-_base+.10),Grade.MIN_UP)
    _remember(hit)

func _remember(hit:Dictionary) -> void:
    if hit.is_empty() or not Ground.safe_surface(hit.collider):return
    var key:=[hit.rid,hit.shape]
    if _top.has(key):return
    var body:StaticBody3D=hit.collider
    var owner:=body.shape_find_owner(hit.shape)
    var item:=body.shape_owner_get_owner(owner) as CollisionShape3D
    if item and item.shape is BoxShape3D and item.global_basis.y.normalized().dot(hit.normal)>.999:
        hit.inverse=item.global_transform.affine_inverse()
        hit.half=item.shape.size*.5
    _top[key]=hit

func clear(a:CharacterBody3D,arc:PackedVector3Array,heading:Vector3,bands:Array,landing:Dictionary) -> bool:
    _top.clear()
    _base=minf(a._jump_floor,arc[-1].y)
    _support(a,a._jump_origin)
    var last:=Vector3.INF
    for point in arc:
        if point.distance_squared_to(last)<.01:continue
        _support(a,point)
        last=point
    var span:=0.
    for b:Array in bands:span=maxf(span,maxf(b[0],b[1]))
    for hit in Grade.joins(a,landing.position,heading,span*a.body_scale):_remember(hit)
    # REF02 measurements per part of the turn, in the character frame.
    # Each row is back, forward, bottom, top and half width at 1.68 m.
    var root:=Transform3D(Basis(Vector3.UP,atan2(heading.x,heading.z)),arc[0])
    var inv:=root.basis.inverse()
    var path:Array[AABB]=[]
    var scale:float=a.body_scale
    var count:=arc.size()-1
    for i in bands.size():
        var begin:=floori(i*count/float(bands.size()))
        var end:=ceili((i+1)*count/float(bands.size()))
        var box:=AABB(inv*(arc[begin]-root.origin),Vector3.ZERO)
        for k in range(begin+1,end+1):box=box.expand(inv*(arc[k]-root.origin))
        var b:Array=bands[i]
        var lo:=box.position+Vector3(-b[4],b[2],-b[0])*scale
        var hi:=box.end+Vector3(b[4],b[3],b[1])*scale
        lo.y=maxf(lo.y,_base+.018-root.origin.y)
        path.append(AABB(lo,hi-lo))
    if not a.perception.path_clear(root,path,_top):return false
    # A single imported mesh can contain both the tread and an overhang.
    # Recheck the part above its measured plane without exempting that mesh.
    for key in _top:
        var hit:Dictionary=_top[key]
        if hit.has("half"):continue
        var other:=_top.duplicate()
        other.erase(key)
        var n:Vector3=inv*hit.normal
        var anchor:Vector3=inv*(hit.position-root.origin)
        for box in path:
            var local:=box.get_center()-anchor
            var slope:=.5*(absf(n.x)*box.size.x+absf(n.z)*box.size.z)
            var cut:=anchor.y+(.012+slope-n.x*local.x-n.z*local.z)/n.y
            if cut>=box.end.y:continue
            var lower:=maxf(cut,box.position.y)
            var upper:=box
            upper.size.y=box.end.y-lower
            upper.position.y=lower
            if not a.perception.box_clear(root.translated_local(upper.get_center()),upper.size,other):return false
    return true

# Only the part of a bent limb crossing a raised edge needs lifting.
# Never raise the whole mesh to the destination at the start of a jump.
func lift(a:CharacterBody3D,sk:Skeleton3D,head:Vector3,lowest:float) -> float:
    var ratio:float=a.fit.ratio
    var lift:=maxf(0.,_base-a.position.y+.007-lowest*ratio)
    for hit:Dictionary in _top.values():
        var n:Vector3=hit.normal
        if n.y<.9999:
            var axis:=sk.global_basis.transposed()*n
            var low:=minf(a._sole.lowest(true,axis),head.dot(axis)-.17*a.body_scale)
            var distance:float=(sk.global_position-hit.position).dot(n)
            lift=maxf(lift,(.007-distance-low)/n.y)
        elif hit.position.y>_base+.01 and hit.position.y+.01>a.position.y+lowest*ratio:
            if hit.has("half"):
                lift=maxf(lift,a._sole.top_lift(hit.inverse,hit.half,head,.17*a.body_scale))
            else:
                var at:=a.position
                at.y=hit.position.y
                var under:Dictionary=a.perception.ground(at,.03,.03)
                if not under.is_empty() and under.rid==hit.rid and under.shape==hit.shape:
                    lift=maxf(lift,hit.position.y-a.position.y+.007-lowest*ratio)
    return lift/ratio
