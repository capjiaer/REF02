extends RefCounted
## Fit the two recorded lateral takes without changing the chosen side.
const Terrain=preload("res://library/links/terrain.gd")
const Grade=preload("res://library/links/grade.gd")
const Envelope=preload("res://library/movement/motion_envelope.gd")
const HZ:=60.

# A trailing heel may sweep into the wall we are leaving. Use a small
# part of the planned stride earlier, paying it back before touchdown.
# Every adjusted sample still goes through the normal roof and body tests.
static func leave_wall(a:CharacterBody3D,f,take:Animation,basis:Basis) -> bool:
    if absf(f._along.x)<.999 or f.stationary:return false
    if not take.has_meta("clearance_frames"):return false
    var axis:Vector3=basis*f._along
    var rear:=Terrain.forward_hit(a,-axis)
    if rear.is_empty() or rear.normal.dot(axis)<.66:return false
    var n:Vector3=basis.transposed()*rear.normal
    var gap:float=(a.position-rear.position).dot(rear.normal)
    var height:=Terrain.face_top(a,rear,a.position.y)-a.position.y
    var start:=roundi(f.entry*HZ)
    var path:PackedVector3Array=f._track
    var shift:=Envelope.centered_inset(take,path,start,a.fit.ratio,n,gap,height)
    if shift<=0.:return false
    shift=minf((.21 if f.grounded else .12)*a.fit.ratio,(shift+.012)/n.dot(f._along))
    var adjusted:=path.duplicate()
    for i in range(start,f._last):
        var release:int=8 if f.grounded else f._first
        var w:=smoothstep(start,start+5,i)*(1.-smoothstep(release,f._last,i))
        adjusted[i]+=f._along*(w*shift)
    f._track=adjusted
    f.wall_lead=shift
    return true

static func plan(a:CharacterBody3D,f,take:Animation,basis:Basis,limit:float) -> int:
    var terrain=f.terrain
    if not take.has_meta("clearance_frames") or absf(f._along.x)<.999:return terrain.PASS
    var path:PackedVector3Array=f._track
    var origin:=a.global_position
    var axis:Vector3=basis*f._along
    var travel:float=path[-1].dot(f._along)
    var pre:float=path[f._first].dot(f._along)
    var grade:Grade=terrain.grade
    if grade.measure(a,axis,travel,pre,f.brake_span(path)):
        terrain.follow_grade(f,path,0)
        terrain.title="沿坡侧翻"
        terrain.active=true
        return terrain.SOLVED if f._crown_clear(a,basis) else terrain.NO_ROUTE
    var start:=Terrain.ground(a,origin,.074,.089)
    if not start.is_empty() and start.normal.y<.9999 and a.GroundPatch.safe_surface(start.collider):
        # The departing foot is supported even when landing on a lower floor.
        grade.active=true
        terrain._remember(start)
    if not f.matched():return terrain.PASS

    # Both the first footfall and recovery must fit the same landing plane.
    var land:=origin+basis*path[f._last]
    var top:=Terrain.ground(a,land,limit+.02,.02)
    if top.is_empty() or not a.GroundPatch.safe_surface(top.collider):return terrain.PASS
    var scale:float=a.fit.ratio
    var step:float=top.position.y-Terrain.floor_level(a)
    if step<.08*scale or step>limit+.00001:return terrain.PASS
    var rim:=Terrain.forward_hit(a,axis)
    if rim.is_empty() or rim.rid!=top.rid or rim.shape!=top.shape:return terrain.PASS
    var finish:=origin+basis*path[-1]
    for at:Vector3 in [land,land.lerp(finish,.5),finish]:
        at.y=top.position.y
        if top.normal.y<.9999:
            at=Terrain.on_plane(at,top.position,top.normal)
            if not Terrain.supported(a,at,axis,.03,top.normal):return terrain.PASS
        elif not a.GroundPatch.supported(a,at,axis,scale,true) or not a.perception.standing_room(at):return terrain.PASS
    terrain.rise=Grade._seat(top,a._capsule.radius)-origin.y+.0004
    var tilted:bool=top.normal.y<.9999
    if tilted:
        terrain._remember(top)
        grade.active=true
    var n:Vector3=basis.transposed()*rim.normal
    var gap:float=(origin-rim.position).dot(rim.normal)
    var old_push:int=f._first
    var entry:=roundi(f.entry*HZ)
    var rim_y:float=Terrain.on_plane(rim.position,top.position,top.normal).y-origin.y
    var threshold:=maxf(terrain.rise,rim_y)
    var early:=Envelope.lift_before(take,f,scale,n,gap,threshold)
    if early<old_push:
        f._first=early
        f.push=early/HZ
        entry=maxi(0,early-(old_push-entry))
        f.entry=entry/HZ
    var adjusted:=path.duplicate()
    terrain._plane.resize(path.size())
    for i in range(f._first,path.size()):
        var u:=smoothstep(f._first,f._last,i)
        adjusted[i].y+=terrain.rise*u
        if u>.5:terrain._plane[i]=terrain.rise
    var reserve:=Envelope.takeoff_inset(take,adjusted,f,scale,n,gap,terrain.rise) if early==old_push else 0.
    if tilted or early<old_push or reserve>=path[old_push].dot(f._along)-.0001:
        f.vertical_start(adjusted,terrain.rise)
    else:
        for i in range(entry,f._last):
            var weight:=Envelope.side_weight(f,i)
            adjusted[i]-=f._along*reserve*weight
    if tilted:
        for i in range(f._last,path.size()):
            var height:=Terrain.on_plane(origin+basis*path[i],top.position,top.normal).y
            adjusted[i].y+=height-top.position.y
            terrain._plane[i]=adjusted[i].y
    var launch:=origin+basis*adjusted[f._first]
    if not a.GroundPatch.supported(a,launch,axis,scale,true):
        terrain.cause="侧翻起跳处支撑不足"
        return terrain.NO_ROUTE
    f._track=adjusted
    terrain.step_up=true
    terrain.title="侧翻上台"
    terrain.active=true
    return terrain.SOLVED if f._crown_clear(a,basis) else terrain.NO_ROUTE

# Retry a close sweep only when the visible pose is also being fitted
# against finite wall panels. A diagonal foot can need a few centimetres
# more room than the capsule at the beginning or end of the weight shift.
# Project all five parts together and query the complete collision world
# again, including the opposite wall and any overhang.
static func fits_panels(a:CharacterBody3D,f,take:Animation,basis:Basis) -> bool:
    var precise:=take.has_meta("clearance_frames")
    if f.grounded:
        if not take.has_meta("clearance_detail"):return false
    elif not precise or not f.adapted_side():return false
    var origin:=a.global_position
    var ground:=Grade._level(a,origin,.10)
    if not a.GroundPatch.continuous_grid(ground):return false
    var scale:float=a.fit.ratio
    var planes:Array[Plane]=[]
    for face in a.perception.upright_panels(origin,1.16*scale):
        if face.top.y-face.depth>origin.y+.07*scale or face.top.y<origin.y+a.fit.height:continue
        var n:Vector3=face.normal
        planes.append(Plane(basis.transposed()*n,n.dot(face.top-origin)))
    if planes.is_empty():return false
    var root:=Transform3D(basis,origin)
    # A flat section may have bypassed the grade planner. Admit only
    # the measured height field as support, never a second shape.
    var supports:Dictionary=f.terrain.contacts.duplicate()
    supports[[ground.rid,ground.shape]]=true
    var frames:Array=take.get_meta("clearance_frames",[])
    var parts:Array[AABB]=[]
    var first:=roundi(f.entry*f.HZ)
    var previous:Vector3=f.sample(first/f.HZ)
    var inset:=false
    for k in range(first+1,int(take.get_meta("frames"))):
        var now:Vector3=f.sample(k/f.HZ)
        # A small pose adjustment may clear a trailing arm, never the
        # root of a roll that travels into the wall. Check the whole
        # capsule route even for packs with three-frame measurements.
        if f.grounded:
            for plane in planes:
                if plane.distance_to(now)<a._capsule.radius-.002:return false
        if precise:
            parts.clear()
            for region in Envelope.REGIONS.size():
                var pose:=Envelope._at(frames,now,k,region,scale)
                parts.append(pose.merge(Envelope._at(frames,previous,k-1,region,scale)))
            previous=now
        else:
            if (k-1)%3!=0:continue
            parts=Envelope.parts(floori((k-1)/3.),take,scale,f)
        var lean:=_fit_pose(planes,parts,scale)
        # The projected torso must still overlap the moving capsule.
        if lean.length()>a._capsule.radius:
            if k!=1 or precise or not f.grounded or not _leaving_blend(a,f,take,basis,planes,lean):
                return false
        inset=inset or not lean.is_zero_approx()
        for b in parts:
            if not a.perception.box_clear(root.translated_local(b.get_center()+lean),b.size,supports):
                return false
    return inset

# The first three-frame sweep includes the unblended start pose, even
# though the pose bridge is still carrying the previous stance. Only
# grant the overlap when the capsule is leaving every panel. Recheck
# the complete incoming sweep above, including any other obstacles.
static func _leaving_blend(a:CharacterBody3D,f,take:Animation,basis:Basis,planes:Array[Plane],lean:Vector3) -> bool:
    if not take.resource_name.begins_with("ref_") or f.entry>0.:return false
    var end:=minf(3./HZ,take.length)
    var seconds:=end/float(take.get_meta("play_rate",1.))
    var blend:float=a.ref_links.entry_blend(a)
    if blend<=seconds:return false
    var current:Vector3=basis.transposed()*a.practice._retreat
    var radius:float=a._capsule.radius
    if current.length()>radius or current.lerp(lean,smoothstep(0.,blend,seconds)).length()>radius:return false
    # By the end of the interval even the full envelope must fit over
    # the moving capsule. A motion into either wall gets no allowance.
    var travel:Vector3=f.sample(end).slide(Vector3.UP)
    for plane in planes:
        if plane.normal.dot(travel)<=0.:return false
    return lean.distance_to(travel)<=radius

static func _fit_pose(planes:Array[Plane],parts:Array[AABB],scale:float) -> Vector3:
    var lean:=Vector3.ZERO
    for plane in planes:
        var n:=plane.normal
        var room:=INF
        for b in parts:
            room=minf(room,plane.distance_to(b.get_center()+lean)-.5*n.abs().dot(b.size))
        lean+=n*maxf(.016*scale-room,0.)
    return lean

# The cut can coincide with the widest arm swing of the running take.
# Test the first swept pair just like fits_panels. The first pose can fit
# alone yet fail when the next frame is included. The retreat starts on
# the second frame, so using zero travel here is conservative.
static func _fit_entry(take:Animation,planes:Array[Plane],first:int,scale:float,radius:float) -> int:
    if not first or planes.is_empty():return first
    var frames:Array=take.get_meta("clearance_frames")
    var parts:Array[AABB]=[]
    while first>0:
        parts.clear()
        for region in Envelope.REGIONS.size():
            var pose:=Envelope._at(frames,Vector3.ZERO,first,region,scale)
            parts.append(pose.merge(Envelope._at(frames,Vector3.ZERO,first+1,region,scale)))
        if _fit_pose(planes,parts,scale).length()<=radius:break
        first-=1
    return first

# Keep the take and its vertical motion. Centre the launch and the
# recovery over the same support, allowing a small lean away from a face.
static func centered(a:CharacterBody3D,f,take:Animation,basis:Basis) -> bool:
    var terrain=f.terrain
    terrain.cause="原地侧翻支撑不足"
    var axis:Vector3=basis*f._along
    var origin:=a.global_position
    var floor_hit:=Grade._level(a,origin,.10)
    if floor_hit.is_empty():return false
    var field:bool=a.GroundPatch.continuous_grid(floor_hit)
    if field:
        if not a.GroundPatch.stance(a,floor_hit,axis,a.body_scale,maxf(Grade.MIN_UP,cos(a.floor_max_angle))):return false
        terrain._remember(floor_hit)
    elif not Terrain.supported(a,floor_hit.position,axis,.03,floor_hit.normal):return false
    var path:PackedVector3Array=f._track.duplicate()
    for i in path.size():path[i]=Vector3.UP*path[i].y
    # Accumulate the minimum inset on each perpendicular face. A diagonal
    # sidestep away from one wall alone can push the heel through the other.
    var shift:=Vector3.ZERO
    var planes:Array[Plane]=[]
    for face in Terrain.near_faces(a,axis):
        var n:Vector3=basis.transposed()*face.normal
        var gap:float=(origin-face.position).dot(face.normal)
        var height:float=face.rim.y-origin.y
        if height>=a.fit.height:planes.append(Plane(n,-gap))
        # Reinstating the neutral frames also reinstates the sweep of
        # the leading arm. Measure that whole entry before the blend.
        var inset:=Envelope.centered_inset(take,path,0,a.fit.ratio,n,gap,height)
        shift+=n*inset
    shift=shift.limit_length(1.7*a._capsule.radius)
    const LOAD_FRACTION:=.40
    const SPEED_LIMIT:=6.4
    var first:=0
    if f.side_lead==0 and f.entry>0.:
        # Extend a late entry just enough to make room at the speed cap.
        var load_ticks:=ceili(2.*shift.length()*HZ/(SPEED_LIMIT*LOAD_FRACTION))
        first=clampi(roundi(f.entry*HZ),0,maxi(0,f._first-load_ticks))
        first=_fit_entry(take,planes,first,a.fit.ratio,a._capsule.radius)
        f.entry=first/HZ
    if shift.length_squared()>.000001:
        terrain.retreat=shift.length()
        # The shortened CMU entry can rewind to neutral for the clearance step.
        if f.side_lead>0:f.entry=0.
        var measured:bool=field and terrain.grade.measure(a,(basis*shift).normalized(),shift.length(),shift.length())
        if not measured:
            var at:=Terrain.on_plane(floor_hit.position+basis*shift,floor_hit.position,floor_hit.normal)
            if not Terrain.supported(a,at,axis,.03,floor_hit.normal):return false
        # Limit the speed of the temporary retreat. The rear heel and
        # elbow are still out in the early recovery; use its entire tail.
        if f.side_lead>0:
            f.side_lead=maxi(f.side_lead,ceili(2.*terrain.retreat*HZ/(SPEED_LIMIT*LOAD_FRACTION))-1)
        for i in range(first,path.size()):
            var u:=minf(1.,(i-first)/(LOAD_FRACTION*(f._first-first)))
            var release:=smoothstep(lerpf(f._last,path.size()-1,.4),path.size()-1,i)
            path[i]+=shift*(u*(2.-u)*(1.-release))
    terrain._plane.resize(path.size())
    if terrain.grade.active:
        for i in path.size():
            terrain._plane[i]=terrain.grade.sample(path[i].slide(Vector3.UP).length())
            path[i].y+=terrain._plane[i]
        terrain.grade.rise=0.
    elif floor_hit.normal.y<.9999:
        terrain._remember(floor_hit)
        terrain.grade.active=true
        for i in path.size():
            terrain._plane[i]=-(basis*path[i].slide(Vector3.UP)).dot(floor_hit.normal)/floor_hit.normal.y
            path[i].y+=terrain._plane[i]
    f._track=path
    terrain.title="原地侧翻"
    terrain.active=true
    terrain.cause=""
    return f._crown_clear(a,basis)
