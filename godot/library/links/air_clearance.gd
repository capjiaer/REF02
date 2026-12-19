extends RefCounted
## Measure the ground crossed by the actual jump. Only verified top faces
## get a support allowance. A second shape on the same body still blocks.
const Terrain=preload("res://library/links/terrain.gd")
var walls:Array[Dictionary]=[]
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
    walls.clear()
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
    if not a.perception.path_clear(root,path,_top):
        if not _wall_room(a,arc,root,path,bands):return false
        root.basis=_wall_basis(walls[0].normal)
        inv=root.basis.inverse()
    # A single imported mesh can contain both the tread and an overhang.
    # Recheck the part above its measured plane without exempting that mesh.
    for key in _top:
        var hit:Dictionary=_top[key]
        # A height field has one surface per x,z. A single tangent
        # plane can cut into its next hill, but cannot reveal a roof.
        if hit.has("half") or Ground.continuous_grid(hit):continue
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

# Keep the clearance boxes aligned with the walls while checking a lean.
# Merging translated boxes in actor space overestimates a diagonal sweep.
static func _wall_basis(n:Vector3) -> Basis:
    return Basis(Vector3.UP,atan2(n.x,n.z))

# A forward probe gives a point on a face, not the span of the wall.
# A landing beyond a single upright box need not clear its infinite plane.
# Keep the conservative rule for seams, overhangs and unverified shapes.
static func _finite_face(hit:Dictionary) -> void:
    if hit.has("half_span") or hit.has("support") or hit.get("open_rim",false):return
    var part:=Terrain.box_shape(hit)
    if not part:return
    var axes:=part.global_basis.orthonormalized()
    if axes.y.dot(Vector3.UP)<.99999:return
    var n:Vector3=hit.normal
    var index:=0 if absf(n.dot(axes.x))>.99999 else 2
    if absf(n.dot(axes[index]))<.99999:return
    var half:Vector3=part.shape.size*part.global_basis.get_scale().abs()*.5
    var top:=part.global_position+n*half[index]+Vector3.UP*half.y
    if absf((top-hit.position).dot(n))>.008 or absf(top.y-hit.rim.y)>.012:return
    hit.position=top
    hit.rim=top
    hit.half_span=half[2-index]
    hit.depth=half.y*2.

# Test the original corridor first. A small, bounded lateral allowance
# can coexist with the existing forward tuck in an inside corner. Never
# remove the wall or skip a ceiling, a second shape or a narrow slot.
func _wall_room(a:CharacterBody3D,arc:PackedVector3Array,root:Transform3D,path:Array[AABB],bands:Array) -> bool:
    var faces:=Terrain.near_faces(a,root.basis.z,true)
    if faces.size()<2:
        # A ray can miss an entire panel at its end or meet the same
        # wall twice at a diagonal corner. Only supplement a perpendicular
        # face. A parallel wall must still constrain the withdrawal.
        var feet:=Vector3(root.origin.x,a._jump_floor,root.origin.z)
        for panel in a.perception.upright_panels(feet,1.16*a.fit.ratio):
            if panel.top.y-panel.depth>feet.y+.07*a.body_scale or panel.top.y<feet.y+a.fit.height:continue
            if not faces.is_empty() and absf(panel.normal.dot(faces[0].normal))>.001:continue
            panel.position=panel.top
            panel.rim=panel.top
            panel.half_span=panel.span
            faces.append(panel)
            if faces.size()==2:break
    if faces.is_empty():return false
    var frame:=Transform3D(_wall_basis(faces[0].normal),root.origin)
    var relative:=frame.affine_inverse()*root
    var shifted:Array[AABB]=[]
    for b in path:shifted.append(relative*b)
    var candidates:Array[Dictionary]=[]
    for hit in faces:
        _finite_face(hit)
        var n:Vector3=hit.normal
        var local:=root.basis.transposed()*n
        var side:=absf(local.x)>.90
        var axis:=frame.basis.transposed()*n
        var shell:float=(root.origin-hit.position).dot(n)
        var tangent:=Vector3.UP.cross(n)
        var end:float=hit.get("half_span",INF)
        var trial:Array[AABB]=[]
        var peak:=0.
        for b in shifted:
            if is_finite(end):
                var along:Vector3=frame.basis.transposed()*tangent
                var at:float=(frame*b.get_center()-hit.position).dot(tangent)
                if absf(at)>end+.5*along.abs().dot(b.size)+.024:
                    trial.append(b)
                    continue
            var gap:=shell+axis.dot(b.get_center())-.5*axis.abs().dot(b.size)
            peak=maxf(peak,.024-gap)
            b.position+=axis*maxf(0.,.024-gap)
            trial.append(b)
        if peak<=0.:continue
        var depth:=0.
        for band:Array in bands:
            var length:float=band[1] if local.z<0. else band[0]
            depth=maxf(depth,Vector2(length*local.z,band[4]*local.x).length())
        hit.span=depth*a.body_scale
        hit.high=smoothstep(.32,.80,(hit.rim.y-root.origin.y)/a.body_scale)
        # The corner of a swept box includes forward motion when the
        # approach is oblique. Check the pose's actual planned lateral
        # allowance here, keeping the whole box for obstacle checks.
        var free:=true
        var radius:float=a._capsule.radius+.036*a.body_scale
        for p in arc:
            if side and _reserve(hit,p,a.body_scale)>.46*a.body_scale:
                free=false
                break
            if is_finite(end) and absf((p-hit.position).dot(tangent))>end+radius:continue
            if (p-hit.position).dot(n)<radius:
                free=false
                break
        if not free:continue
        hit.limit=peak
        candidates.append(hit)
        # Include the easing range in each band, not just its peak shift.
        for i in trial.size():
            var furthest:=shifted[i]
            furthest.position+=axis*peak
            shifted[i]=trial[i].merge(furthest)
        if a.perception.path_clear(frame,shifted,_top):
            path.assign(shifted)
            walls.assign(candidates)
            return true
    return false

# Use one allowance for the predicted and actual position. Ease out
# around the end of a finite face without changing the physical path.
static func _reserve(wall:Dictionary,at:Vector3,scale:float) -> float:
    var relative:Vector3=at-wall.rim
    var amount:=maxf(0.,wall.span-.03*scale-relative.dot(wall.normal))*lerpf(.8,1.,wall.high)
    if wall.has("half_span"):
        var beyond:float=absf(relative.dot(Vector3.UP.cross(wall.normal)))-wall.half_span
        amount*=1.-smoothstep(0.,wall.span,beyond)
    return amount

# Ask the blended skin how much to withdraw. Keep the jump's physics
# trajectory and the direction along the wall, including on a retreating E.
func withdrawal(a:CharacterBody3D,previous:Vector3,phase:float) -> Vector3:
    var offset:=Vector3.ZERO
    for face in walls:
        offset+=_component(a,face,previous,phase)
    return offset

func _component(a:CharacterBody3D,wall:Dictionary,previous:Vector3,phase:float) -> Vector3:
    if wall.is_empty() or not is_instance_valid(wall.collider) or not wall.collider.is_inside_tree():return Vector3.ZERO
    var n:Vector3=wall.normal.slide(Vector3.UP).normalized()
    var sk:=a._anim.get_parent() as Skeleton3D
    var scale:float=a.body_scale
    var rim:Vector3=wall.rim
    var finite:=wall.has("half_span")
    var need:float=a._sole.clear_panel(n,rim+previous,wall.half_span,wall.depth) if finite else a._sole.clear_edge(n,rim+previous,.017*scale)
    var head:=sk.to_global(sk.get_bone_global_pose(sk.find_bone(&"head")).origin)-previous
    var tangent:=Vector3.UP.cross(n)
    if head.y<rim.y+.18*scale and (not finite or absf((head-rim).dot(tangent))<wall.half_span+.18*scale):
        need=maxf(need,.18*scale-(head-rim).dot(n))
    # Begin making room during the entry blend, before the first hand/foot
    # reaches full extension. Keep it for the return past the rim too.
    # Sample the height once at the link, so passing the top of the wall
    # does not instantly turn off the ease while the feet are still rising.
    var reserve:=_reserve(wall,a.global_position,scale)
    var t:=clampf(phase/lerpf(.325,.185,wall.high),0.,1.)
    var ease:=t*(1.+t*(1.-t))*(1.-smoothstep(.74,1.02,phase))
    return n*minf(wall.limit,maxf(need,reserve*ease))

# Only the part of a bent limb crossing a raised edge needs lifting.
# Never raise the whole mesh to the destination at the start of a jump.
func lift(a:CharacterBody3D,sk:Skeleton3D,head:Vector3,lowest:float) -> float:
    var ratio:float=a.fit.ratio
    var lift:=maxf(0.,_base-a.position.y+.007-lowest*ratio)
    for hit:Dictionary in _top.values():
        # Footing measures the actual triangles under the blended pose.
        if Ground.continuous_grid(hit):continue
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
