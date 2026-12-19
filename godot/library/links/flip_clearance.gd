extends RefCounted
## Adapted from REF02 0809743, library/links/clearance.gd.
# A short obstacle changes the launch point, apex and landing zone of the
# current front flip. Never exempt a body from either sweep or live collision.
const TERRAIN=preload("res://library/links/terrain.gd")
var raised:=false
var limit:=0.
var too_high:=false
var active:=false
var attempted:=false
var front:=INF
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
var backward:=false
var reason:=""
var scale:=1.
var peak:=0.
const EDGE:=.28

var contact:Dictionary={}
var near_face:=INF

func inspect(a:CharacterBody3D,dir:Vector3,backward_flip:bool,ceiling:float,planned:float,approach:float,running:bool) -> bool:
    scale=a.fit.ratio
    backward=backward_flip
    limit=ceiling+.00001
    var radius:float=a._capsule.radius
    var search:float=planned+minf(.55,planned*.27)
    if planned>=1.7:search=maxf(search,2.46)
    elif backward and planned>=1.32:search=maxf(search,1.84)
    var side:=dir.cross(Vector3.UP)
    var floor_y:=TERRAIN.floor_level(a)
    var found:StaticBody3D
    for offset in [0.,-.86,.86]:
        var src:Vector3=a.position+Vector3.UP*.085*scale+side*radius*float(offset)
        var hit:Dictionary=TERRAIN.joined_face(a,a.perception.ray(src,src+dir*search))
        if not hit.is_empty() and hit.normal.y>=cos(a.floor_max_angle):
            # A rising slope can hide the lower part of a tall wall.
            var upper:=src+Vector3.UP*.65*scale
            hit=TERRAIN.joined_face(a,a.perception.ray(upper,upper+dir*search))
        if hit.is_empty():hit=TERRAIN.open_rim(a,src,dir,search,floor_y)
        if hit.is_empty() or absf(hit.normal.y)>.14:continue
        if found and hit.collider!=found:continue
        if not hit.collider is StaticBody3D:continue
        var at:float=(hit.position-src).dot(dir)
        var top:=TERRAIN.face_top(a,hit,floor_y)
        if not is_finite(top):continue
        var h:=top-floor_y
        if at<near_face:
            near_face=at
            contact=hit
            too_high=h>limit
        if h>limit or not a.GroundPatch.safe_surface(hit.collider):continue
        if h<.08*scale:continue
        var finish:=at+TERRAIN.face_depth(a,hit,dir,top,planned+1.05*scale)
        if finish<=at:continue
        found=hit.collider
        front=minf(front,at)
        back=maxf(back,finish)
        rise=maxf(rise,h)
    if not found or back<=front:return false
    # On stairs and broad platforms the goal may be an elevated tread.
    # Keep the far-side requirement for narrow barriers.
    raised=back-front>1.50*scale
    if not raised and back-front>=.85*scale:
        var behind:=a.position+dir*(back+.06*scale)
        var floor_beyond:=TERRAIN.ground(a,behind,2.*limit+.08,.11)
        raised=not floor_beyond.is_empty() and floor_beyond.position.y>floor_y+.07
    if raised and back-front<.70*scale:return false
    # Keep short user presets short. A normal flip may extend just far
    # enough to put both feet onto the clear floor behind a narrow fence.
    gap=radius+.060*scale
    var recovery:=1.02 if backward else .68
    minimum=front+(.62 if backward else .43)*scale if raised else back+recovery*scale
    var reach:float=planned+minf(2.40,planned*(1.76 if backward else 1.38))
    if minimum>reach:return false
    attempted=true
    var takeoff_room:float=1.02*scale
    var stride_length:=minf(approach,planned*.45)
    var room:=takeoff_room
    if running:
        var shortening:=1.-smoothstep(.55,1.02,(front-stride_length)/scale)
        room-=.35*scale*shortening
    launch=clampf(front-room,0.,stride_length)
    compact=front-launch<takeoff_room-.001
    # Lean away from a flush contact before going up. The displacement
    # is swept too, and is smaller than half the radius at a touching wall.
    launch=minf(launch,front-radius-.10*scale)
    preferred=maxf(minimum,launch+planned-minf(approach,planned*.45))
    if not running:preferred=maxf(preferred,planned)
    if raised:
        # Land on the first tread. Do not aim through the following riser.
        preferred=clampf(preferred,minimum,maxf(minimum,back-.98*scale))
    peak=maxf(peak,rise+(.28 if backward else .19)*scale)
    active=true
    return true

# A wide arm swing can reach a high side face beyond the capsule rays.
# Return a candidate only. Never exempt it from the full-body sweep.
func side_wall(a:CharacterBody3D,dir:Vector3,distance:float,width:float) -> Dictionary:
    if too_high:return contact
    var src:=a.global_position+dir*distance+Vector3.UP*.085*scale
    var side:=dir.cross(Vector3.UP)*width
    for offset:Vector3 in [side,-side]:
        var hit:Dictionary=a.perception.ray(src,src+offset)
        if hit.is_empty() or hit.normal.dot(dir)>=0. or absf(hit.normal.y)>.025:continue
        # A lower rim beside a clear lane already has hand / knee fitting.
        # Only a full-height side wall requires turning the entire body.
        if TERRAIN.face_top(a,hit,a.global_position.y)-a.global_position.y>=a.fit.height:return hit
    return {}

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
