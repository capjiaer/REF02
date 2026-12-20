extends RefCounted
## Resolve the visible foot surface on continuous uneven ground. The body
## remains controlled by the motor. Swing, takeoff and flight retain the
## original vertical separation from the floor.
const FootSupport=preload("res://library/foot_support.gd")
const Field=preload("res://library/movement/height_field.gd")
const RigPose=preload("res://library/links/rig_pose.gd")
const SOLE:=.004
var rim:=preload("res://library/links/ledge_stance.gd").new()
var gap:=Vector2(INF,INF)
# Floor under the closest skinned point of each foot, in world space.
var supports:=[Vector3.ZERO,Vector3.ZERO]
var slope_deg:=0.
var contact:=Vector2.ZERO
var body_gap:=INF
var _field:Field
var _grade_at:=Vector3.ZERO
var _grade_up:=Vector3.UP
var _to_local:=Transform3D.IDENTITY
var _world_grid:=true
var _pose:Array[Projection]=[]
var _raw:=Vector2.ZERO
var _tilted:=false
var _yaw:=.0
var _palms:=PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var _arm_gap:=Vector2(INF,INF)
var _knee_gap:=INF
var _pelvis:=.0
var _poles:=[Vector3.ZERO,Vector3.ZERO]
var faces:Array[Dictionary]=[]
var _take_gap:=SOLE
var _tilt_ground:=false
var _folded:=false
var _bend:Array[Quaternion]=[]
var _arms:=PackedInt32Array()

func reset(model:Node3D) -> void:
    untilt(model)
    rim.clear()
    _bend.clear()
    _arms.clear()
    _poles.fill(Vector3.ZERO)
    gap=Vector2(INF,INF)
    contact=Vector2.ZERO
    _pelvis=0.

func untilt(model:Node3D) -> void:
    rim.undo(model)
    if _tilted:
        model.rotation=Vector3(0.,_yaw,0.)
        _tilted=false

func _level(x:float,z:float) -> float:
    if not _field:
        var rise:=(_grade_at.x-x)*_grade_up.x+(_grade_at.z-z)*_grade_up.z
        return _grade_at.y+rise/_grade_up.y
    if _world_grid:return _field.level(x,z)
    var p:=_to_local*Vector3(x,0.,z)
    return (_field.level(p.x,p.z)-_to_local.origin.y)/_to_local.basis.y.y

func _normal(x:float,z:float,w:float) -> Vector3:
    if not _field:return _grade_up
    var dx:=_level(x-w,z)-_level(x+w,z)
    var dz:=_level(x,z-w)-_level(x,z+w)
    return Vector3(dx,2.*w,dz).normalized()

func _measure(b:FootSupport,origin:float,full:bool) -> void:
    var sk:Skeleton3D=b._sk
    var pose:=sk.global_transform
    var count:int=b._joints.size() if full else b._leg_bones
    _pose.resize(count)
    for i in count:
        _pose[i]=Projection(pose*sk.get_bone_global_pose(b._joints[i]))
    gap=Vector2(INF,INF)
    _raw=gap
    body_gap=INF
    _arm_gap=gap
    _knee_gap=INF
    var cursor:=0
    for sample in (b._ends.size() if full else b._feet):
        var v:=Vector4.ZERO
        while cursor<b._ends[sample]:
            v+=_pose[b._indices[cursor]]*b._points[cursor]
            cursor+=1
        # The grid is the actual triangulated collision surface.
        var d:=v.y-_level(v.x,v.z)
        if sample<b._feet:
            var leg:int=b._side[sample]
            if d<gap[leg]:
                gap[leg]=d
                supports[leg]=Vector3(v.x,v.y-d,v.z)
            _raw[leg]=minf(_raw[leg],v.y-origin)
        elif b.regions[sample]==b.Zone.ARM:
            var side:int=b._side[sample]
            if d<_arm_gap[side]:
                _arm_gap[side]=d
                _palms[side]=Vector3(v.x,v.y,v.z)
        # Bent hips expose vertices between the sparse bind-pose samples.
        var margin:float=.024*b.ratio if b.regions[sample]==b.Zone.HIP else 0.
        if b.regions[sample]==b.Zone.HEAD:margin=.016*b.ratio
        if b.regions[sample]==b.Zone.HIP:_knee_gap=minf(_knee_gap,d-margin)
        body_gap=minf(body_gap,d-margin)

func _tilt(a,n:Vector3,weight:float) -> void:
    _yaw=a._model.rotation.y
    var rotation:=Quaternion.IDENTITY.slerp(Quaternion(Vector3.UP,n),weight)
    a._model.basis=Basis(rotation)*a._model.basis
    _tilted=true

func _elbows(sk:Skeleton3D,dt:float) -> void:
    _folded=true
    var local:=sk.global_basis.orthonormalized().transposed()
    for side in 2:
        if _arm_gap[side]>=.008:continue
        var suffix:="_l" if side==0 else "_r"
        var tip:=_palms[side]
        var n:=_normal(tip.x,tip.z,.10)
        var up:=local*n
        var lift:float=(.009-_arm_gap[side])*n.y/sk.global_basis.x.length()
        tip=sk.to_local(tip)
        # Bend the forearm first. If the fingertips point straight into
        # the slope, flex toward the front instead of flipping the axis.
        for part:String in ["lowerarm","upperarm"]:
            var joint:=sk.find_bone(part+suffix)
            var arm:=sk.get_bone_global_pose(joint)
            var v:=tip-arm.origin
            var radial:=v.slide(up)
            var forward:=Vector3(.44 if side==0 else -.44,0.,1.).slide(up).normalized()
            var t:=radial.normalized() if radial.length()>.04 else forward
            if part=="lowerarm":
                # At the pole there is no preferred axis. Carry the last
                # bend direction through the singularity instead of
                # snapping the elbow to the opposite side of the wrist.
                var last:Vector3=_poles[side].slide(up).normalized()
                if not last.is_zero_approx():
                    t=last.rotated(up,clampf(last.signed_angle_to(t,up),-dt*10.,dt*10.))
                _poles[side]=t
            var axis:=t.cross(up)
            if axis.length_squared()<.0001:continue
            var along:=v.dot(t)
            var down:=-v.dot(up)
            var radius:=Vector2(along,down).length()
            if radius<.05:continue
            var angle:=acos(clampf((down-lift)/radius,-1.,1.))-atan2(along,down)
            var turn:=Basis(axis.normalized(),clampf(angle,0.,.62 if part=="lowerarm" else .37))
            RigPose.rotate_joint(sk,joint,turn*arm.basis)
            var shift:Vector3=turn*v-v
            tip+=shift
            lift-=shift.dot(up)
            if lift<=.001:break

# Keep only the elbow/shoulder correction, never the whole previous
# animation frame. Let go over several ticks as the hand leaves a slope.
func _free_hands(a,b:FootSupport,dt:float) -> void:
    if _bend.is_empty() and minf(_arm_gap.x,_arm_gap.y)>=SOLE:return
    var sk:=b._sk
    if _arms.is_empty():
        for side in ["_l","_r"]:
            for part in ["upperarm","lowerarm"]:_arms.append(sk.find_bone(part+side))
    var donor:Array[Quaternion]=[]
    for j in _arms:donor.append(sk.get_bone_pose_rotation(j))
    if not _bend.is_empty():
        for i in _arms.size():
            var q:=_bend[i]
            var angle:=q.angle_to(Quaternion.IDENTITY)
            if angle<=dt*12.:continue
            var remaining:=q.slerp(Quaternion.IDENTITY,dt*12./angle)
            sk.set_bone_pose_rotation(_arms[i],(remaining*donor[i]).normalized())
            _folded=true
        if _folded:_measure(b,a.global_position.y,true)
    for side in 2:
        if _arm_gap[side]>.03:_poles[side]=Vector3.ZERO
    for i in 2:
        if minf(_arm_gap.x,_arm_gap.y)>=SOLE:break
        _elbows(sk,dt if i==0 else .0)
        _measure(b,a.global_position.y,true)
    _bend.clear()
    if _folded:
        for i in _arms.size():
            _bend.append((sk.get_bone_pose_rotation(_arms[i])*donor[i].inverse()).normalized())

func _align(a,dt:float,scale:float,full:bool) -> void:
    var b=a._sole
    var sk:Skeleton3D=b._sk
    var plant=a.ref_links.plant
    plant._bind(sk)
    var desired:=Vector2.ZERO
    var local:=sk.global_basis.orthonormalized().transposed()
    var walking:bool=a._action==&"" and a._air_time<.001 and a.is_on_floor()
    var grounded_step:bool=(walking and a.speed_mps<2.2 or a._goal>0.) and a._takeoff<=.0
    var landing:bool=a._flight and not a._flight.grounded and a._elapsed>=a._flight.touch
    var pose:Vector2=_raw
    for leg in 2:
        # Rotate around the ankle before setting the heel/toe height.
        # Fade the tilt through toe-off. Never align a swinging ankle.
        var flat:=pose[leg]
        var weight:=1.-smoothstep(.021*scale,.09*scale,flat)
        if (grounded_step or landing) and flat<=pose[1-leg]:weight=1.
        contact[leg]=weight
        if weight<.001:continue
        var chain:Array=plant._legs[leg]
        var foot:=sk.get_bone_global_pose(chain[2])
        var at:=sk.to_global(foot.origin.lerp(sk.get_bone_global_pose(chain[3]).origin,.40))
        var n:=local*_normal(at.x,at.z,.114*scale)
        var rotate:=Quaternion.IDENTITY.slerp(Quaternion(Vector3.UP,n),weight*.85)
        RigPose.rotate_joint(sk,chain[2],Basis(rotate)*foot.basis)
    _measure(b,a.global_position.y,false)
    var down:=0.
    for leg in 2:
        var target:=lerpf(maxf(SOLE,pose[leg]),SOLE,contact[leg])
        var help:=maxf(contact[leg],1.-smoothstep(.05*scale,.20*scale,pose[leg]))
        desired[leg]=maxf(SOLE-gap[leg],(target-gap[leg])*help)
        down=minf(down,desired[leg]*contact[leg])
    # Lower the pelvis for the downhill leg. The uphill leg bends via
    # the same TwoBoneIK3D solver as a plant at a stair edge.
    down=maxf(-.18*scale,down)
    _pelvis=move_toward(_pelvis,down,dt*scale*(2.8 if walking else 3.6))
    a._model.position.y+=_pelvis
    var offsets:Vector2=desired-Vector2.ONE*_pelvis
    plant.clear_tread(a,offsets.max(Vector2.ZERO).min(Vector2.ONE*.25*scale),dt)
    # A transition can already contain the outgoing foot correction.
    # While the pelvis eases, close the residual at the planted ankle.
    if grounded_step or landing:
        var drop:Vector2=(-offsets).max(Vector2.ZERO).min(Vector2.ONE*.15*scale)*contact
        plant.offset_feet(a,drop,Vector3.DOWN,dt)
    _measure(b,a.global_position.y,full)
    if full and (a._flight or a._pose==a.DUCK or a._goal==a.DUCK or a._landing>0.):
        # A trailing knee may dip into the hill as the low foot takes
        # weight. Leave both ankles in place when raising the pelvis.
        # Flexion can move the uphill thigh closer again when IK
        # restores the ankles. Solve the residual before lifting a foot.
        var room:=.21*scale
        for correction in 3:
            if _knee_gap>=SOLE-.001 or room<=.001:break
            var up:=minf(room,(SOLE-_knee_gap)*1.5)
            room-=up
            a._model.position.y+=up
            plant.offset_feet(a,Vector2.ONE*up,Vector3.DOWN,dt)
            _measure(b,a.global_position.y,true)
        _free_hands(a,b,dt)
    var limit:float=SOLE if landing or _jump_contact(a) else plant.support_limit
    if is_finite(limit):
        # On a cross-slope the lower ankle may already be at maximum
        # extension. Close that final gap with the pelvis only if there
        # is room below the entire visible body. Keep the motor's arc.
        var settle:=_close_gap(a,body_gap,limit,scale,landing)
        gap-=Vector2.ONE*settle
        body_gap-=settle
        if not landing and minf(gap.x,gap.y)<.018:contact[0 if gap.x<gap.y else 1]=1.

func _jump_contact(a:CharacterBody3D) -> bool:
    # The animation may enter its landing range before physical contact.
    return a._landing>0. and a._action==&"" and a._air_time<=.001 and a.is_on_floor() and a.assembly.current.get("cell","")=="land"

func _close_gap(a:CharacterBody3D,clearance:float,limit:float,scale:float,turn:bool) -> float:
    var settle:=clampf(clearance-limit,0.,.08*scale)
    if turn:settle*=smoothstep(0.,.025,a._elapsed-a._flight.touch)
    a._model.position.y-=settle
    return settle

# The flat courts use a cylinder and a box. On either, blending two
# supported poses can lift both soles during push or recovery. Only
# close the remaining vertical gap on a broad, level, confirmed support.
# Movement, air time, single-foot swing and finite edges stay independent.
func _flat_load(a:CharacterBody3D,hit:Dictionary) -> void:
    var turn:bool=a._flight and not a._flight.grounded and not a._action_running
    var landing:bool=turn and not a._flight.open_end and a._elapsed>=a._flight.touch
    var push:bool=turn and a._elapsed<=a._flight.push-.025
    var standing_jump:bool=a._takeoff>0. and a._jump==a.JUMP and a._court_jump
    if not (push or landing or standing_jump or _jump_contact(a)):return
    if hit.is_empty() or hit.normal.y<.99999 or not a.is_on_floor() or a.air_link.active or a.surfaces.stairs.supported:return
    var scale:float=a.fit.ratio
    var rise:float=a.global_position.y-hit.position.y
    if absf(rise)>.015*scale or not a.GroundPatch.safe_surface(hit.collider):return
    var body:StaticBody3D=hit.collider
    var part:=body.shape_owner_get_owner(body.shape_find_owner(hit.shape)) as CollisionShape3D
    if not part or part.global_basis.y.normalized().y<.99999:return
    var p:=part.to_local(hit.position)
    var s:=part.global_basis.get_scale().abs()
    var edge:float
    if part.shape is BoxShape3D:
        var room:Vector3=(.5*part.shape.size-p.abs())*s
        edge=minf(room.x,room.z)
    elif part.shape is CylinderShape3D:
        edge=(part.shape.radius-Vector2(p.x,p.z).length())*minf(s.x,s.z)
    else:return
    if edge<.68*scale:return
    var clearance:float=a._sole.lowest(true)*scale+a._model.position.y+rise
    _close_gap(a,clearance,SOLE,scale,landing)

# For an ordinary ramp only use a common plane while the whole stance
# fits it. A seam, a tread or a ledge retains its own contact solver.
func _continuous(a:CharacterBody3D,hit:Dictionary) -> bool:
    _field=null
    if hit.is_empty():return false
    if a.GroundPatch.continuous_grid(hit):
        _field=hit.collider
        _to_local=_field.global_transform.affine_inverse()
        _world_grid=_to_local==Transform3D.IDENTITY
        return true
    if not a.is_on_floor() or a._pose==a.PRONE or a._goal==a.PRONE or a._flight or a.air_link.active:return false
    if a._action!=&"" and a._goal<=0.:return false
    if hit.normal.y<cos(a.floor_max_angle) or hit.normal.y>.99995 or not a.GroundPatch.safe_surface(hit.collider):return false
    var body:StaticBody3D=hit.collider
    var part:=body.shape_owner_get_owner(body.shape_find_owner(hit.shape)) as CollisionShape3D
    if not part or not part.shape is BoxShape3D:return false
    var local:=part.to_local(hit.position)
    var room:Vector3=(.5*part.shape.size-local.abs())*part.global_basis.get_scale().abs()
    if part.global_basis.y.normalized().dot(hit.normal)<.9999 or minf(room.x,room.z)<.68*a.fit.ratio:return false
    _grade_at=hit.position
    _grade_up=hit.normal
    return true

# While climbing, the two hands own the ledge. A sloping launch pad
# can still meet the back foot below them. Move just that leg.
func clear_launch(a:CharacterBody3D,dt:float) -> void:
    var ledge=a.surfaces.terrain
    if ledge.entering_from_air or a.surfaces.grip.holding or a.position.y-ledge.origin.y>.65*a.fit.ratio:return
    var hit:Dictionary=a.perception.ground(ledge.origin,.10,.17,.78)
    if not a.GroundPatch.continuous_grid(hit) or not _continuous(a,hit):return
    var b:FootSupport=a._sole
    _measure(b,a.position.y,false)
    var lift:Vector2=(Vector2.ONE*SOLE-gap).max(Vector2.ZERO)
    if maxf(lift.x,lift.y)>.001:
        a.ref_links.plant.clear_tread(a,lift.min(Vector2.ONE*.20*a.fit.ratio),dt)
        _measure(b,a.position.y,false)

func prepare(a:CharacterBody3D) -> bool:
    gap=Vector2(INF,INF)
    contact=Vector2.ZERO
    body_gap=INF
    if a.surfaces.active or a.practice.active:
        _pelvis=0.
        return false
    var base:=a.global_position
    var floor_hit:Dictionary=a.perception.ground(base,.14,a.fit.height*1.3 if a._flight or not a.is_on_floor() else .55,.78)
    if rim.prepare(a,floor_hit):
        faces.clear()
        _pelvis=0.
        return true
    # The capsule can rest on a lip even if the ray through its centre
    # hits a hillside far below. Never plant a departing foot on that hill.
    if a._flight and not floor_hit.is_empty() and base.y-floor_hit.position.y>.16*a.fit.ratio:
        if a._elapsed<=a._flight.push or a._elapsed>=a._flight.touch:
            _pelvis=0.
            return false
    if not _continuous(a,floor_hit):
        _flat_load(a,floor_hit)
        _pelvis=0.
        return false
    var scale:float=a.fit.ratio
    var b:FootSupport=a._sole
    slope_deg=rad_to_deg(acos(clampf(floor_hit.normal.y,-1.,1.)))
    if _field:faces=a.perception.upright_panels(base,1.16*scale)
    else:faces.clear()
    var low:bool=a._pose==a.PRONE or a._goal==a.PRONE or a._action in a.ROLLS
    var hand:bool=a._action in [&"ref_056",&"ref_057"] or a._action.ends_with("roundoff_backflip")
    _tilt_ground=low or hand
    if _tilt_ground:
        # The first part of a dive roll and the rebound in a round-off
        # have real airtime. Keep the captured clearance on a level floor.
        _take_gap=SOLE if a._pose==a.PRONE or a._goal==a.PRONE else maxf(SOLE,b.lowest(true)*scale+a._model.position.y)
        var weight:=1.
        if a._goal>0. or a._action!="":
            weight=smoothstep(0.,.17,a._elapsed)
            if a._goal!=a.PRONE:weight*=1.-smoothstep(a._duration-.18,a._duration,a._elapsed)
            if a._pose==a.PRONE:weight=1.-smoothstep(.0,a._duration,a._elapsed)
        if hand and a._flight and not a._flight.grounded:
            weight*=1.-smoothstep(a._flight.push-.14,a._flight.push,a._elapsed)
        _tilt(a,_normal(base.x,base.z,.5*scale),weight)
    return true

# A bent elbow may have cleared the ground by moving a wrist towards
# a side panel. Project the new pose, then carry the feet to the new
# patch of ground, maintaining their support and swing heights.
func _finish_hands(a:CharacterBody3D,b:FootSupport,scale:float,dt:float) -> void:
    var route=a.practice
    var plant=a.ref_links.plant
    for iteration in 2:
        var offset:Vector3=route.panel_offset(a,faces,route._retreat)
        if offset.distance_squared_to(route._retreat)<.000001:break
        var target:=gap
        route._retreat=offset
        a._model.position.x=offset.x
        a._model.position.z=offset.z
        _measure(b,a.global_position.y,true)
        var change:=target-gap
        var move:float=clampf(change.dot(contact)/maxf(.01,contact.x+contact.y),-.14*scale,.14*scale)
        a._model.position.y+=move
        change-=Vector2.ONE*move
        plant.clear_tread(a,change.max(Vector2.ZERO).min(Vector2.ONE*.15*scale),dt)
        plant.offset_feet(a,(-change).max(Vector2.ZERO).min(Vector2.ONE*.15*scale),Vector3.DOWN,dt)
        _measure(b,a.global_position.y,true)
        if iteration==0 and minf(_arm_gap.x,_arm_gap.y)<SOLE:
            _elbows(b._sk,0.)
            _measure(b,a.global_position.y,true)
        else:break

func apply(a:CharacterBody3D,dt:float) -> void:
    if rim.active:
        rim.apply(a,self,dt)
        return
    rim.release(a,dt)
    var b:FootSupport=a._sole
    var scale:float=a.fit.ratio
    var touch:bool=a.is_on_floor() and a._air_time<=.001
    if a._flight and not a._flight.grounded:
        touch=a._elapsed<=a._flight.push or a._elapsed>=a._flight.touch
    elif a._action!=&"" and a._goal<=0. and a._approach<=0.:
        # The unmodified take advances the capsule directly. Its previous
        # slide can still report a floor while the take is already airborne.
        var at:=a.global_position
        if at.y-_level(at.x,at.z)>.032*scale:touch=false
    var knees:bool=a._pose==a.DUCK or a._goal==a.DUCK or a._landing>0.
    if not touch or not knees and not a._flight:
        _poles.fill(Vector3.ZERO)
        _bend.clear()
    var full:bool=_tilt_ground or a.air_link.active or a._flight!=null or knees
    _measure(b,a.global_position.y,full)
    if _tilt_ground:
        _pelvis=0.
        var amount:=clampf(_take_gap-body_gap,-.18*scale,.27*scale)
        if amount<0. and not touch:amount=0.
        a._model.position.y+=amount
        gap+=Vector2.ONE*amount
        body_gap+=amount
    elif touch and minf(_raw.x,_raw.y)<.22*scale:
        _folded=false
        _align(a,dt,scale,full)
        if _folded and not faces.is_empty():_finish_hands(a,b,scale,dt)
    else:_pelvis=0.
    var lift:=clampf(SOLE-body_gap,0.,.24*scale)
    a._model.position.y+=lift
    gap+=Vector2.ONE*lift
    body_gap+=lift
