extends RefCounted
## Measure the ground crossed by the actual jump. Only verified top faces
## get a support allowance. A second shape on the same body still blocks.
const Terrain=preload("res://library/links/terrain.gd")
var wall:Dictionary={}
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
    wall={}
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
    if not a.perception.path_clear(root,path,_top) and not _wall_room(a,arc,root,path,bands):return false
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

# Only the actor can shorten a free-air pose. A solid in front may be
# approached tangentially or head on. Prove there is room behind it, without
# excluding the wall itself, its parent, or other shapes on the same body.
func _wall_room(a:CharacterBody3D,arc:PackedVector3Array,root:Transform3D,path:Array[AABB],bands:Array) -> bool:
    var hit:=Terrain.forward_hit(a,root.basis.z,true)
    if hit.is_empty() or absf(hit.normal.y)>.025 or hit.normal.dot(root.basis.z)>-.90:return false
    var n:Vector3=hit.normal.slide(Vector3.UP).normalized()
    for p in arc:
        if (p-hit.position).dot(n)<a._capsule.radius+.036*a.body_scale:return false
    var axis:=root.basis.inverse()*n
    var shell:float=(root.origin-hit.position).dot(n)
    var shifted:Array[AABB]=[]
    var peak:=0.
    for b in path:
        var gap:=shell+axis.dot(b.get_center())-.5*axis.abs().dot(b.size)
        peak=maxf(peak,.024-gap)
        b.position+=axis*maxf(0.,.024-gap)
        shifted.append(b)
    if peak<=0.:return false
    # Reserve the entire range of the correction, including its easing
    # tails. The original wall and everything behind us still participate.
    for i in path.size():
        var furthest:=path[i]
        furthest.position+=axis*peak
        shifted[i]=shifted[i].merge(furthest)
    if not a.perception.path_clear(root,shifted,_top):return false
    path.assign(shifted)
    var depth:=0.
    for band:Array in bands:depth=maxf(depth,band[1])
    var rim:Vector3=hit.position
    rim.y=Terrain.face_top(a,hit,a._jump_floor)
    if not is_finite(rim.y):return false
    wall=hit
    wall.rim=rim
    wall.span=depth*a.body_scale
    wall.high=smoothstep(.32,.80,(rim.y-root.origin.y)/a.body_scale)
    wall.limit=peak
    return true

# Ask the blended skin how much to withdraw. Keep the jump's physics
# trajectory and the direction along the wall, including on a retreating E.
func withdrawal(a:CharacterBody3D,previous:Vector3,phase:float) -> Vector3:
    if wall.is_empty() or not is_instance_valid(wall.collider) or not wall.collider.is_inside_tree():return Vector3.ZERO
    var n:Vector3=wall.normal.slide(Vector3.UP).normalized()
    var sk:=a._anim.get_parent() as Skeleton3D
    var scale:float=a.body_scale
    var rim:Vector3=wall.rim
    var need:float=a._sole.clear_edge(n,rim+previous,.017*scale)
    var head:=sk.to_global(sk.get_bone_global_pose(sk.find_bone(&"head")).origin)-previous
    if head.y<rim.y+.18*scale:
        need=maxf(need,.18*scale-(head-rim).dot(n))
    # Begin making room during the entry blend, before the first hand/foot
    # reaches full extension. Keep it for the return past the rim too.
    # Sample the height once at the link, so passing the top of the wall
    # does not instantly turn off the ease while the feet are still rising.
    var distance:float=(a.global_position-rim).dot(n)
    var reserve:=maxf(0.,wall.span-.03*scale-distance)*lerpf(.8,1.,wall.high)
    var t:=clampf(phase/lerpf(.325,.185,wall.high),0.,1.)
    var ease:=t*(1.+t*(1.-t))*(1.-smoothstep(.74,1.02,phase))
    return n*minf(wall.limit,maxf(need,reserve*ease))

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
