extends RefCounted
# Probe the physics surface, not a list of permitted objects. A climbable
# material is only needed for sustained wall climbing. All distances in m.
var kind:StringName=&""
var top:=Vector3.ZERO
var top_up:=Vector3.UP
var edge:=Vector3.ZERO
var normal:=Vector3.ZERO
var side:=Vector3.ZERO
var finish:=Vector3.ZERO
var rise:=0.
var depth:=0.
var across:=false
var reason:=""
var surface:StaticBody3D
var contacts:Dictionary={}
var scale:=1.
var launch_speed:=0.
var entering_from_air:=false
var entry_phase:=0.
var base_y:=0.
var routes:Array[Dictionary]=[]
var origin:=Vector3.ZERO

func graded_mount() -> bool:
    return top_up!=Vector3.UP and not across

func clear():
    kind=&""
    top_up=Vector3.UP
    reason=""
    surface=null
    contacts.clear()
    entering_from_air=false
    entry_phase=0.
    across=false
    routes.clear()

# The face at ankle height may be the upright under a deck. Only lift
# the contact to the upper shape when they meet and share the outside face.
static func box_shape(hit:Dictionary) -> CollisionShape3D:
    var body:=hit.collider as StaticBody3D
    if not body:return null
    var owner:int=body.shape_find_owner(hit.shape)
    var node:=body.shape_owner_get_owner(owner) as CollisionShape3D
    if not node or not node.shape is BoxShape3D or absf(node.global_basis.y.normalized().y)<.999:return null
    return node

static func joined_face(a:CharacterBody3D,hit:Dictionary) -> Dictionary:
    if hit.is_empty() or absf(hit.normal.y)>.14 or hit.collider.is_in_group("no_traversal"):return hit
    var lower:=box_shape(hit)
    if not lower:return hit
    var seam:float=lower.global_position.y+.5*lower.shape.size.y*absf(lower.global_basis.y.y)
    var point:Vector3=hit.position
    point.y=seam+.015
    var face:Dictionary=a.perception.ray(point+hit.normal*.07,point-hit.normal*.07)
    if face.is_empty() or face.normal.dot(hit.normal)<.998:return hit
    if absf((face.position-hit.position).dot(hit.normal))>.008:return hit
    var upper:=box_shape(face)
    if not upper or upper==lower:return hit
    var bottom:float=upper.global_position.y-.5*upper.shape.size.y*absf(upper.global_basis.y.y)
    if absf(bottom-seam)>.006:return hit
    face.support={"rid":hit.rid,"shape":hit.shape,"collider":hit.collider}
    return face

# Look up inside the opening, then confirm the outside rim at the height
# of its underside. No wall tags, assumed thickness or test-lane positions.
static func open_rim(a:CharacterBody3D,from:Vector3,dir:Vector3,span:float,ground_y:float,air:=false) -> Dictionary:
    var reach:float=a.surfaces.get_value("ReachUp","max_wall")
    if air:reach=maxf(reach,a.position.y-ground_y+air_reach(a))
    var foot:Vector3=a._jump_origin if air else a.position
    var base:=from
    base.y=ground_y+.055
    for frac in [1.,.62,.30]:
        var sample:=base+dir*span*float(frac)
        var under:Dictionary=a.perception.ray(sample,sample+Vector3.UP*(reach+.30))
        if under.is_empty() or under.normal.y>-.93 or not under.collider is StaticBody3D:continue
        # Follow the measured underside. A level ray aimed downhill or
        # uphill can miss the thin vertical rim even with a valid top.
        var along:=dir-Vector3.UP*dir.dot(under.normal)/float(under.normal.y)
        var src:Vector3=under.position-along*span*float(frac)+Vector3.UP*.012
        var face:Dictionary=a.perception.ray(src,src+along*span)
        if face.is_empty() or face.rid!=under.rid or face.shape!=under.shape:continue
        if face.normal.dot(dir)>-.64 or absf(face.normal.y)>.14:continue
        if (foot-face.position).dot(face.normal)<-.01:continue
        face.open_rim=true
        return face
    return {}

static func same_shape(hit:Dictionary,target:Dictionary) -> bool:
    return not hit.is_empty() and hit.rid==target.get("rid") and hit.shape==target.get("shape")

# Remember identities, not colliders or stale positions. A stacked rim can
# have a different ankle-height support whose seam must still be rechecked.
static func face_id(hit:Dictionary) -> Dictionary:
    var target:={"rid":hit.rid,"shape":hit.shape}
    if hit.has("support"):target.support={"rid":hit.support.rid,"shape":hit.support.shape}
    return target

# Only the contacted shape can be selected at a shared edge. An actual
# nearer blocker, a moving wall, or a different shape on the same body
# cannot be excluded to manufacture a valid target.
static func _recheck_edge(a:CharacterBody3D,origin:Vector3,end:Vector3,first:Dictionary,target:Dictionary) -> Dictionary:
    var faces:Array[Dictionary]=a.perception.coincident_hits(origin,end,first)
    if faces.size()==1:return first
    if faces.size()!=2 or absf(faces[0].normal.dot(faces[1].normal))>.999:return {}
    var low:Dictionary=target.get("support",target)
    var chosen:Dictionary={}
    for face in faces:
        if absf(face.normal.y)>.14 or not a.GroundPatch.safe_surface(face.collider):return {}
        if same_shape(face,low):chosen=face
    if not chosen.is_empty():chosen.shared_edge=true
    return chosen

static func forward_hit(a:CharacterBody3D,front:Vector3,air:=false,target:Dictionary={}) -> Dictionary:
    var f:float=a.body_scale
    var span:=1.68
    var hip:=a.position+Vector3.UP*.11*f
    # Use the take-off level even when the feet have passed the lip.
    if air:
        hip.y=a._jump_floor+.11*f
        var crossed:=clampf((a.position-a._jump_origin).dot(front)+.025,.13*f,1.12*f)
        hip-=front*crossed
        span+=crossed
    var hit:Dictionary=a.perception.ray(hip,hip+front*span)
    if hit.is_empty() or hit.normal.y>=cos(a.floor_max_angle):
        # A low horizontal probe may meet uphill ground before the wall.
        # Keep that support if the higher probe finds no genuine face.
        hip.y=(a._jump_floor if air else a.position.y)+.57*f
        var above:Dictionary=a.perception.ray(hip,hip+front*span)
        if hit.is_empty() or (not above.is_empty() and absf(above.normal.y)<.14):hit=above
    if hit.is_empty():
        hit=open_rim(a,hip,front,span,a._jump_floor if air else a.position.y,air)
    elif absf(hit.normal.y)>.93 and absf(hit.normal.y)<.9999:
        # A horizontal ray may skim the top or underside before finding
        # a vertical face. Trace back to the rim of that exact shape.
        var rim:=open_rim(a,hip,front,span,a._jump_floor if air else a.position.y,air)
        if rim.is_empty() or rim.rid!=hit.rid or rim.shape!=hit.shape:return {}
        hit=rim
    else:
        if not target.is_empty() and absf(hit.normal.y)<=.14:
            hit=_recheck_edge(a,hip,hip+front*span,hit,target)
            if hit.is_empty():return {}
        var shared:bool=hit.get("shared_edge",false)
        hit=joined_face(a,hit)
        if shared:hit.shared_edge=true
    if hit.is_empty() or hit.normal.dot(front)>-.64 or absf(hit.normal.y)>.14:return {}
    var other:=hit.collider as StaticBody3D
    if not other or other.is_in_group("no_traversal"):return {}
    if not target.is_empty() and (not same_shape(hit,target) or not a.GroundPatch.safe_surface(other)):return {}
    return hit

# Only vertical faces with a measured rim. Solve one axis, or two
# perpendicular axes in an inside corner. Gates and other faces stay
# in the collision world and are checked on the complete adjusted path.
static func near_faces(a:CharacterBody3D,axis:Vector3,air:=false) -> Array[Dictionary]:
    var faces:Array[Dictionary]=[]
    var cross:=axis.cross(Vector3.UP)
    var y:float=a._jump_floor if air else a.position.y
    for dir:Vector3 in [axis,cross,-cross,-axis]:
        var hit:=forward_hit(a,dir,air)
        if hit.is_empty() or absf(hit.normal.y)>.025:continue
        var n:Vector3=hit.normal.slide(Vector3.UP).normalized()
        if not faces.is_empty() and absf(n.dot(faces[0].normal))>.001:continue
        # Do not treat a suspended obstacle as a floor-to-ceiling wall.
        # A chest-height probe may find a beam above a clear lower ray.
        # A snap-on wall cap inherits the bottom of the box whose seam
        # and normal were verified by joined_face.
        var box:=box_shape(hit.get("support",hit))
        if box:
            var bottom:float=box.global_position.y-.5*box.shape.size.y*absf(box.global_basis.y.y)
            if bottom>y+.07*a.body_scale:
                var foot:Vector3=hit.position+n*.02
                foot.y=bottom
                var support:=ground(a,foot,.05,.07)
                # A verified overhead lip in front of a jump permits a
                # tuck away from it. Never borrow this allowance sideways
                # from a beam that has no continuous face to the ground.
                var lip:bool=air and hit.get("open_rim",false) and absf(n.dot(axis))>.90
                if not lip and (support.is_empty() or not a.GroundPatch.safe_surface(support.collider)):continue
        var rim:Vector3=hit.position
        rim.y=face_top(a,hit,y)
        if not is_finite(rim.y):continue
        hit.normal=n
        hit.rim=rim
        faces.append(hit)
        if faces.size()==2:break
    return faces

static func ground(a:CharacterBody3D,at:Vector3,above:float,below:float) -> Dictionary:
    return a.perception.ground(at,above,below)

# A height difference across two palms may be the grade of the same
# walkable face. Compare every support probe with that plane, not a level sill.
static func on_plane(p:Vector3,at:Vector3,up:Vector3) -> Vector3:
    if up==Vector3.UP:return p
    p.y=at.y-(p-at).slide(Vector3.UP).dot(up)/up.y
    return p

static func supported(a:CharacterBody3D,at:Vector3,forward:Vector3,clearance:=.03,up:=Vector3.UP) -> bool:
    var side_dir:=forward.cross(Vector3.UP)
    var f:float=a.body_scale
    for offset in [Vector3.ZERO,side_dir*.19,-side_dir*.19,forward*.215,-forward*.215]:
        var foot:=on_plane(at+offset*f,at,up)
        var h:=ground(a,foot,.098,.10)
        if h.is_empty() or absf(foot.y-h.position.y)>clearance:return false
    return a.perception.standing_room(at)

# Measure from the supporting surface, independent of the solver's
# sub-millimetre contact margin. Airborne checks still use current feet.
static func floor_level(a:CharacterBody3D) -> float:
    if a.is_on_floor():
        var foot:=ground(a,a.position,.034,.058)
        if not foot.is_empty():return foot.position.y
    return a.position.y

static func flat_at(a:CharacterBody3D,p:Vector3) -> bool:
    var h:=ground(a,p,.069,.070)
    return not h.is_empty() and absf(h.position.y-p.y)<.038

# A box exposes its exact rim directly. Imported hulls and triangle
# meshes use the same measured walkable surface as a manual climb.
static func face_top(a:CharacterBody3D,hit:Dictionary,floor_y:float) -> float:
    var box:=box_shape(hit)
    if box:return box.global_position.y+.5*box.shape.size.y*absf(box.global_basis.y.y)
    var inside:Vector3=hit.position-hit.normal*.026
    inside.y=floor_y
    var high:=ground(a,inside,3.95,.01)
    if high.is_empty() or high.rid!=hit.rid or high.shape!=hit.shape:return -INF
    return high.position.y

static func face_depth(a:CharacterBody3D,hit:Dictionary,dir:Vector3,top:float,limit:float) -> float:
    var box:=box_shape(hit)
    var edge:Vector3=hit.position
    edge.y=top
    if not box:return top_depth(a,edge,dir,limit)
    # Compute the back edge directly in local space, including rotated fences.
    var extent:Vector3=box.shape.size*.5
    var inverse:=box.global_transform.affine_inverse()
    var o:=inverse*edge
    var d:=inverse.basis*dir
    var distance:=INF
    for axis in [0,2]:
        if absf(d[axis])<.00001:continue
        distance=minf(distance,(signf(d[axis])*extent[axis]-o[axis])/d[axis])
    return distance

static func top_depth(a:CharacterBody3D,edge:Vector3,direction:Vector3,limit:float,up:=Vector3.UP) -> float:
    # Follow the walkable top even when a single mesh holds multiple steps.
    # Search only as far as the longest relevant landing zone.
    var step:=.07
    var span:=step
    while span<limit:
        if not flat_at(a,on_plane(edge+direction*span,edge,up)):break
        span+=step
    var low:=span-step
    var high:=span
    for i in 5:
        var middle:=(low+high)*.5
        if flat_at(a,on_plane(edge+direction*middle,edge,up)):low=middle
        else:high=middle
    return low

static func jump_hint(a:CharacterBody3D,hit:Dictionary) -> String:
    var court:bool=a.choices.chained and a.choices.selected.jump=="company"
    var ceiling:float=air_reach(a)+a.jump_apex(a.JUMP,court)
    var p:Vector3=hit.position-hit.normal*.055
    p.y=a.position.y
    var high:=ground(a,p,maxf(ceiling+.06,3.95),.01)
    if high.is_empty() or high.rid!=hit.rid or high.shape!=hit.shape:return ""
    var edge:Vector3=a.position-hit.normal*(a.position-hit.position).dot(hit.normal)
    edge.y=high.position.y
    var rise_m:float=on_plane(edge,high.position,high.normal).y-floor_level(a)
    if rise_m<=a.surfaces.get_value("ReachUp","max_wall")+.00001:return ""
    if rise_m>ceiling+.001:return "台沿高 %.0f 厘米   当前体型跳抓约 %.0f 厘米" % [rise_m*100.,ceiling*100.]
    return "台沿高 %.0f 厘米   先按空格跳起，再按 F 抓沿" % (rise_m*100.)

static func above_hand(a:CharacterBody3D,hit:Dictionary) -> float:
    var p:Vector3=hit.position-hit.normal*.055
    p.y=a._jump_floor
    var high:=ground(a,p,3.95,.01)
    if high.is_empty():return 0.
    return maxf(0.,high.position.y-a.position.y-air_reach(a))

static func air_reach(a:CharacterBody3D) -> float:
    # span includes 15 cm of reserve for hanging. Recover it for a catch
    # and include the reach of the hand beyond the wrist.
    return minf(a.surfaces.get_value("ReachUp","max_wall"),(1.56*a.body_scale)+.27*a.body_scale)

func _measure(a:CharacterBody3D,hit:Dictionary) -> bool:
    surface=hit.collider as StaticBody3D
    if not surface or surface.is_in_group("no_traversal"):return false
    contacts[[hit.rid,hit.shape]]=hit.collider
    if hit.has("support"):
        contacts[[hit.support.rid,hit.support.shape]]=hit.support.collider
    scale=a.body_scale
    normal=hit.normal.slide(Vector3.UP).normalized()
    side=normal.cross(Vector3.UP)
    edge=hit.position
    # Use the nearest point in front of the body, so looking diagonally
    # along a fence does not slide the player sideways to the ray endpoint.
    edge+=side*(a.position-edge).dot(side)
    edge.y=base_y
    var limit:float=a.surfaces.get_value("ReachUp","max_wall")
    var max_y:float=maxf(limit,a.surfaces.get_value("LedgeUp","max_wall"))
    if entering_from_air:max_y=maxf(max_y,origin.y-base_y+air_reach(a))
    var head:=ground(a,edge-normal*.045,max_y+.08,.01)
    if head.is_empty() or head.collider.is_in_group("no_traversal"):return false
    if hit.has("support") or hit.has("open_rim"):
        if head.rid!=hit.rid or head.shape!=hit.shape:return false
    top=edge
    top.y=head.position.y
    if head.normal.y<.9999:
        top_up=head.normal
        top=on_plane(top,head.position,top_up)
    rise=top.y-base_y
    if rise<.06 or rise>max_y+.00001:return false
    var side_guard:=.265*scale
    # Near the seam of two stair blocks, move the grip a little along
    # this same edge until both hands and the landing fit on one tread.
    var fits:=false
    for offset in [0.,.12,-.12,.24,-.24,.36,-.36]:
        var candidate:=on_plane(top+side*float(offset)*scale,top,top_up)
        var anchor:=on_plane(candidate-normal*.052,top,top_up)
        if not flat_at(a,on_plane(anchor+side*side_guard,top,top_up)):continue
        if not flat_at(a,on_plane(anchor-side*side_guard,top,top_up)):continue
        if offset!=0. and not flat_at(a,anchor):continue
        if candidate.y-base_y<.06 or candidate.y-base_y>max_y+.00001:continue
        edge+=(candidate-top).slide(Vector3.UP)
        top=candidate
        rise=top.y-base_y
        fits=true
        break
    if not fits:return false
    depth=top_depth(a,top,-normal,2.22,top_up)
    return depth>.07

func inspect(a:CharacterBody3D,hit:Dictionary,air:=false) -> bool:
    clear()
    origin=a.position
    entering_from_air=air
    base_y=a._jump_floor if air else floor_level(a)
    if not _measure(a,hit):
        if not air:reason=jump_hint(a,hit)
        if reason=="":reason="前方没有可落脚的边沿"
        return false
    var progressed:float=(origin-top).dot(-normal) if air else 0.
    if air and (origin.y<base_y+.025 or progressed>depth+.08*scale):
        reason="已经越过这个台沿"
        return false
    var tune=a.surfaces
    launch_speed=maxf(0.,a.get_real_velocity().dot(-normal))
    var step:float=tune.get_value(&"StepUp","max_wall")
    var vault:float=tune.get_value(&"Vault","max_wall")
    var mid:float=tune.get_value(&"LedgeUp","max_wall")
    var high:float=tune.get_value(&"ReachUp","max_wall")
    if air:high=origin.y-base_y+air_reach(a)
    var wants_ahead:bool=air or a._held.dot(-normal)>.25 or launch_speed>.95
    var crossing:Dictionary={}
    var mounting:Dictionary={}
    var pass_limit:=vault if air else maxf(step,vault)
    if depth<=1.12*scale+.09 and rise<=pass_limit+.00001:
        var behind:=ground(a,edge-normal*(depth+.12*scale),.095,.14)
        if not behind.is_empty() and absf(behind.position.y-base_y)<.081:
            var low:=not air and rise<=step+.00001
            var target:=edge-normal*(depth+(.81 if low else 1.11)*scale)
            var exit_floor:=ground(a,target,.12,.15)
            if not exit_floor.is_empty() and absf(exit_floor.position.y-base_y)<=.081 and supported(a,exit_floor.position,-normal):
                crossing={"kind":&"StepUp" if low else &"Vault","end":exit_floor.position+Vector3.UP*.005,"across":true,"name":"跨过低栏" if low else ("空中撑越" if air else "单手撑越"),"where":"落在另一侧"}
            else:reason="墙后没有安全落点"
    if depth>=.55*scale+.012:
        var mount:=&""
        var remaining:float=top.y-origin.y if air else rise
        if remaining<=step+.00001:mount=&"StepUp"
        elif remaining<=mid+.00001:mount=&"LedgeUp"
        elif rise<=high+.00001:mount=&"ReachUp"
        if mount!=&"":
            var aim:=minf(.78*scale,.5*depth)
            if air:aim=clampf(maxf(aim,progressed+.24*scale),.26*scale,depth-.28*scale)
            var candidate:=on_plane(top-normal*aim,top,top_up)
            if progressed<=aim+.045 and supported(a,candidate,-normal,.03,top_up):
                var title:String={&"StepUp":"迈上台阶",&"LedgeUp":"扶沿登台",&"ReachUp":"跃起攀上高台"}[mount]
                if air:title={&"StepUp":"借势翻上台面",&"LedgeUp":"空中扶沿登台",&"ReachUp":"跳起抓沿登顶"}[mount]
                mounting={"kind":mount,"end":candidate+Vector3.UP*.005,"across":false,"name":title,"where":"落在顶面"}
            elif reason=="":reason="台面或上方空间不足"
    for route in ([crossing,mounting] if wants_ahead else [mounting,crossing]):
        if not route.is_empty():routes.append(route)
    if routes.is_empty():
        if reason=="":reason="顶面太窄或超过当前动作的高度上限"
        return false
    choose(routes[0])
    return true

func choose(route:Dictionary):
    kind=route.kind
    across=route.across
    finish=route.end
    entry_phase=0.
    if entering_from_air:
        # Match the current jump height to a frame before hand contact.
        # The path below is re-based at the current feet, with no second jump.
        var lift:=clampf((origin.y-base_y)/maxf(rise,.08),0.,1.)
        lift*=1.-.42*smoothstep(.64,1.66,(origin-edge).dot(normal)/scale)
        if kind==&"StepUp":entry_phase=lerpf(.14,.36,lift)
        elif kind==&"Vault":entry_phase=roundf(lerpf(3.,8.,lift))/22.
        elif kind==&"LedgeUp":
            # Keep the approach keys on a long catch. Skipping them leaves
            # the supporting wrist in the air when the grip should lock.
            var gap:float=(origin-edge).dot(normal)/scale
            entry_phase=lerpf(.06,.225,lift)*(1.-smoothstep(1.12,1.84,gap))
        elif kind==&"ReachUp":entry_phase=lerpf(.11,.257,lift)

func air_vault(t:float) -> Vector3:
    var p:=origin.lerp(finish,t)
    var phase:=lerpf(entry_phase,1.,t)
    var up:=smoothstep(entry_phase,.445,phase)
    if origin.y>top.y:up=smoothstep(entry_phase,.54,phase)
    p.y=lerpf(lerpf(origin.y,top.y+.022*scale,up),finish.y,smoothstep(.58,1.,phase))
    return p

func position_at(t:float) -> Vector3:
    # Follow the source contact phases, scaling the lift to the measured top.
    # The low step can continue over a fence and back down to the far floor.
    var u:=clampf(t,0.,1.)
    var p:=origin.lerp(finish,u)
    if kind==&"StepUp":
        if entering_from_air:
            var arch:=clampf(.12*scale+.33*maxf(0.,top.y-origin.y),.07,.29)
            p.y=lerpf(origin.y,finish.y,u)+4.*u*(1.-u)*arch
            return p
        var up:=smoothstep(.07,.58,u)
        var down:=smoothstep(.67,1.,u) if across else 0.
        p.y=lerpf(lerpf(origin.y,top.y,up),finish.y,down)
        if not across:p.y-=.13*scale*smoothstep(.23,.60,u)*(1.-smoothstep(.60,.86,u))
        if not across:p.y=lerpf(p.y,finish.y,smoothstep(.92,1.,u))
        return p
    if kind==&"LedgeUp":
        var contact:=top+normal*.345*scale
        var timing:=lerpf(entry_phase,1.,u)
        p=origin.lerp(contact,smoothstep(entry_phase,.337 if entering_from_air else .40,timing)).lerp(finish,smoothstep(.32,1.,timing))
        p.y=lerpf(origin.y,finish.y,.43*smoothstep(entry_phase,.36,timing)+.57*smoothstep(.28,.905,timing))
        # A jump near the top leaves little rise to climb. Stay low during
        # single-hand support so even shorter arms can reach down to the rim.
        var shallow:=maxf(0.,.93*scale-(finish.y-origin.y))
        p.y-=.28*shallow*smoothstep(entry_phase,.285,timing)*(1.-smoothstep(.52,.77,timing))
        return p
    var phase:=lerpf(entry_phase,1.,u)
    var weight:=smoothstep(maxf(.02,entry_phase),maxf(.31,entry_phase+.12),phase)
    var pull:=smoothstep(.51,.98,phase)
    var grip:=top+normal*.371*scale
    p=origin.lerp(grip,weight).lerp(finish,pull)
    # Keep the moving fingertips just outside the vertical face while
    # the initial airborne pose blends into the two-handed reach.
    if entering_from_air:
        p+=normal*.022*smoothstep(0.,.049,u)*(1.-smoothstep(.049,.16,u))
    var gain:=clampf(1.-1.52*scale/maxf(.1,finish.y-origin.y),.07,.41)
    p.y=lerpf(origin.y,finish.y,gain*smoothstep(maxf(.12,entry_phase),.36,phase)+(1.-gain)*(.30*smoothstep(.34,.66,phase)+.70*smoothstep(.535,.93,phase)))
    # The leading leg extends during recovery. Get the feet up to the
    # support plane before committing the pelvis over the rim.
    var clearance:=finish.y-scale*lerpf(.82,0.,smoothstep(.59,.894,phase))
    p.y=lerpf(p.y,maxf(p.y,clearance),smoothstep(.46,.64,phase))
    return p

func has_headroom(a:CharacterBody3D,p:Vector3) -> bool:
    # A mesh may contain both the supporting face and an overhang. Check
    # head space even if they are part of the same physics body.
    var base:=maxf(p.y+.025,top.y+.02)
    var y:float=p.y+a.fit.standing(a.HEIGHT)+.045
    if base>=y:return true
    for sign_x in [-1.,0.,1.]:
        var probe:=p+side*float(sign_x)*.19*scale
        probe.y=base if top_up==Vector3.UP else maxf(p.y+.025,on_plane(probe,top,top_up).y+.02)
        if not a.perception.ray(probe,probe+Vector3.UP*(y-base)).is_empty():return false
    return true
