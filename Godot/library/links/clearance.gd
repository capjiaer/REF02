extends RefCounted
# A short obstacle changes the launch point, apex and landing zone of the
# current front flip. Never exempt a body from either sweep or live collision.
const TERRAIN=preload("res://library/links/terrain.gd")
var raised:=false
var lift:=0.
var limit:=0.
var stop_at:=INF
var too_high:=false
var active:=false
var attempted:=false
var front:=0.
var back:=0.
var rise:=0.
var compact:=false
var minimum:=0.
var preferred:=0.
var launch:=0.
var inside:=0.
var outside:=0.
var landing:=0.
var first_slope:=0.
var last_slope:=0.
var in_slope:=0.
var out_slope:=0.
var gap:=0.
var split:=false
var backward:=false
var reason:=""
var scale:=1.
const EDGE:=.28

func clear() -> void:
    raised=false
    stop_at=INF
    too_high=false
    lift=0.
    active=false
    attempted=false
    compact=false
    front=INF
    back=0.
    rise=0.
    reason=""

# Calculate the exit distance in shape space, including rotated fences.
# The physics ray already supplied the entry face and the exact shape index.
func _box_span(hit:Dictionary,origin:Vector3,dir:Vector3) -> Vector2:
    var node:=TERRAIN.box_shape(hit)
    if not node:return Vector2.ZERO
    var basis:=node.global_basis
    var extent:Vector3=node.shape.size*.5
    var inverse:=node.global_transform.affine_inverse()
    var o:=inverse*origin
    var d:=inverse.basis*dir
    var exit:=INF
    for axis in [0,2]:
        if absf(d[axis])<.00001:continue
        exit=minf(exit,(signf(d[axis])*extent[axis]-o[axis])/d[axis])
    return Vector2(exit,node.global_position.y+extent.y*absf(basis.y.y))

# Waiting for the next running footfall can consume the last step. In
# this range the two-foot push has its own contact pose and can start now.
func needs_short_step(a:CharacterBody3D,dir:Vector3,key:StringName) -> bool:
    var f:float=a.fit.factor
    var src:=a.position+Vector3.UP*.085*f
    var hit:Dictionary=TERRAIN.joined_face(a,a._ray(src,src+dir*.99*f))
    if hit.is_empty():hit=TERRAIN.open_rim(a,src,dir,.99*f,TERRAIN.floor_level(a))
    if hit.is_empty():return false
    var span:=_box_span(hit,src,dir)
    var h:=span.y-TERRAIN.floor_level(a)
    return span.x>0. and h>=.08*f and h<=a.tuning.get_value(key,"max_wall")+.00001

func inspect(a:CharacterBody3D,dir:Vector3,key:StringName,path) -> bool:
    scale=a.fit.factor
    split=key==&"FrontFlipB"
    backward=key==&"BackFlip"
    limit=a.tuning.get_value(key,"max_wall")+.00001
    var radius:float=a.collider.shape.radius
    var search:float=path.planned+minf(.55,path.planned*.27)
    if path.planned>=1.7:search=maxf(search,2.46)
    elif backward and path.planned>=1.32:search=maxf(search,1.84)
    var side:=dir.cross(Vector3.UP)
    var floor_y:=TERRAIN.floor_level(a)
    var found:StaticBody3D
    for offset in [0.,-.86,.86]:
        var src:Vector3=a.position+Vector3.UP*.085*scale+side*radius*float(offset)
        var hit:Dictionary=TERRAIN.joined_face(a,a._ray(src,src+dir*search))
        if hit.is_empty():hit=TERRAIN.open_rim(a,src,dir,search,floor_y)
        if hit.is_empty():continue
        if found and hit.collider!=found:continue
        var span:=_box_span(hit,src,dir)
        var at:float=(hit.position-src).dot(dir)
        if not hit.collider is StaticBody3D:continue
        if span.x<=0. and absf(hit.normal.y)<.14:
            # On a mesh, measure the top and back edge with downward probes.
            var p:Vector3=src+dir*(at+.043)
            p.y=floor_y
            var surface:=TERRAIN.ground(a,p,limit+.07,.01)
            if not surface.is_empty():
                var depth:=.05
                while depth<1.75 and TERRAIN.flat_at(a,surface.position+dir*depth):depth+=.05
                span=Vector2(at+depth+.045,surface.position.y)
        var h:=span.y-floor_y
        if h>limit or hit.collider.is_in_group("no_traversal"):
            stop_at=minf(stop_at,at-radius-.015)
            too_high=h>limit
            continue
        if span.x<=0. or h<.08*scale:continue
        found=hit.collider
        front=minf(front,(hit.position-src).dot(dir))
        back=maxf(back,span.x)
        rise=maxf(rise,h)
    if not found or back<=front:return false
    # On stairs and broad platforms the goal may be an elevated tread.
    # Keep the far-side requirement for narrow barriers.
    raised=back-front>1.50*scale
    if not raised and back-front>=.85*scale:
        var behind:=a.position+dir*(back+.06*scale)
        var floor_beyond:=TERRAIN.ground(a,behind,limit+.08,.11)
        raised=not floor_beyond.is_empty() and floor_beyond.position.y>floor_y+.07
    if raised and back-front<.70*scale:return false
    # Keep short user presets short. A normal flip may extend just far
    # enough to put both feet onto the clear floor behind a narrow fence.
    gap=radius+.060*scale
    var recovery:=1.02 if backward else (.74 if split else .64)
    minimum=front+(.62 if backward else .43)*scale if raised else back+recovery*scale
    var reach:float=path.planned+minf(2.40,path.planned*(1.76 if backward else 1.38))
    if minimum>reach:
        # A shortened landing still needs room for the extended feet.
        if backward:stop_at=minf(stop_at,front-.84*scale)
        return false
    attempted=true
    var takeoff_room:float=(1.02+.65*maxf(0.,a.fit.reach_ratio-1.))*scale
    var stride_length:=minf(path.extra,path.planned*.45)
    var room:=takeoff_room
    if path.stride.active:
        var shortening:=1.-smoothstep(.55,1.02,(front-stride_length)/scale)
        room-=.35*scale*shortening
    launch=clampf(front-room,0.,stride_length)
    compact=front-launch<takeoff_room-.001
    # Lean away from a flush contact before going up. The displacement
    # is swept too, and is smaller than half the radius at a touching wall.
    if front<.37*scale:launch=front-.37*scale
    preferred=maxf(minimum,launch+path.planned-minf(path.extra,path.planned*.45))
    if not path.stride.active:preferred=maxf(preferred,path.planned)
    if raised:
        # Land on the first tread. Do not aim through the following riser.
        preferred=clampf(preferred,minimum,maxf(minimum,back-.68*scale))
    # ScissorFlip lowers the head below the animation origin before
    # inversion. Give it clearance at 11/36 too, not only at the apex.
    var safe_peak:=maxf((rise+.085*scale)/(4.*EDGE*(1.-EDGE)),rise+.19*scale)
    if backward:safe_peak=maxf(safe_peak,rise+.28*scale)
    if split:safe_peak=maxf(rise+.515*scale,(rise+.155*scale)/.715)
    path.height=maxf(path.height,safe_peak)
    if path.height>1.30*a.fit.height:
        reason="超出当前体型的翻转高度"
        return false
    active=true
    return true

# Monotone cubic segments keep velocity continuous at the two edges.
# With adequate runway all three segments reduce to constant air speed.
func fit_distance(d:float) -> void:
    landing=d
    inside=maxf(launch,minf(lerpf(launch,d,EDGE),front-gap))
    var exit_room:=.62*scale if backward else gap
    outside=lerpf(launch,d,1.-EDGE) if raised else minf(d,maxf(lerpf(launch,d,1.-EDGE),back+exit_room))
    first_slope=(inside-launch)/EDGE
    var mid:=(outside-inside)/(1.-2.*EDGE)
    last_slope=(landing-outside)/EDGE
    in_slope=2.*first_slope*mid/maxf(.00001,first_slope+mid)
    out_slope=2.*last_slope*mid/maxf(.00001,last_slope+mid)

static func _arc(a:float,b:float,v:float,w:float,t:float,span:float) -> float:
    var u:=t/span
    return lerpf(a,b,u*u*(3.-2.*u))+u*(1.-u)*span*((1.-u)*v-u*w)

func travel(u:float) -> float:
    if u<=0.:return launch
    if u>=1.:return landing
    if u<EDGE:return _arc(launch,inside,first_slope,in_slope,u,EDGE)
    if u<1.-EDGE:return _arc(inside,outside,in_slope,out_slope,u-EDGE,1.-2.*EDGE)
    return _arc(outside,landing,out_slope,last_slope,u-1.+EDGE,EDGE)
