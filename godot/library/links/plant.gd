extends RefCounted
const RigPose=preload("res://library/links/rig_pose.gd")
## REF02 library/fit/plant.gd adapted to the fitted clips. Use one copy of the
## active leg so the engine's IK and the sole sampler see the SAME physics key,
## even when several keys are evaluated in one frame (preview, tests, replay).
var _rig:Skeleton3D
var _solver:Skeleton3D
var _target:Node3D
var _pole:Node3D
var _ik:TwoBoneIK3D
var _legs:=[]
var _hip:=-1
var _result:=[]
var _side:=-1
var _land:=false
var _start:=Vector3.ZERO
var _anchor:=Vector3.ZERO
var _clock:=0.
var _span:=0.
var _limit:=0.
var _axis:=Vector3.ZERO
var _fresh:=false

func clear() -> void:
    _takeoff_from=Vector2.INF
    _side=-1
    _clock=0.

func _bind(sk:Skeleton3D) -> void:
    if is_instance_valid(_rig) and _rig==sk:return
    _rig=sk
    _hip=sk.find_bone("pelvis")
    _legs.clear()
    for suffix in ["l","r"]:
        var chain:=[]
        for joint in ["thigh_","calf_","foot_","ball_"]:
            chain.append(sk.find_bone(joint+suffix))
        _legs.append(chain)
    _solver=Skeleton3D.new()
    _solver.name="ContactLeg"
    _solver.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
    sk.add_child(_solver)
    for j in 3:
        _solver.add_bone(["Upper","Lower","Ankle"][j])
        if j:_solver.set_bone_parent(j,j-1)
    _target=Node3D.new()
    _pole=Node3D.new()
    _ik=TwoBoneIK3D.new()
    _solver.add_child(_target)
    _solver.add_child(_pole)
    _solver.add_child(_ik)
    _ik.setting_count=1
    _ik.set_root_bone(0,0)
    _ik.set_middle_bone(0,1)
    _ik.set_end_bone(0,2)
    _ik.set_target_node(0,_ik.get_path_to(_target))
    _ik.set_pole_node(0,_ik.get_path_to(_pole))
    _ik.set_pole_direction(0,SkeletonModifier3D.SECONDARY_DIRECTION_NONE)
    _ik.modification_processed.connect(_solved)

func _solved() -> void:
    # Skeleton3D restores the original pose after notifying its consumers.
    _result=[_solver.get_bone_global_pose(0),_solver.get_bone_global_pose(1)]

func start(a,side:int,landing:bool,direction:Vector3,seconds:float) -> void:
    clear()
    _bind(a._anim.get_parent() as Skeleton3D)
    _side=side
    _land=landing
    _start=a.global_position
    _axis=direction
    _limit=seconds
    _fresh=true
    var chain:Array=_legs[_side]
    var scale:float=a.fit.ratio
    _anchor=_rig.to_global(_rig.get_bone_global_pose(chain[3]).origin)
    var reach:=(_anchor-_start).dot(direction)
    if landing:
        var touch:=.375*scale
        _anchor+=direction*(touch-reach)
        reach=touch
    _span=clampf(reach+(.36 if landing else .39)*scale,.17*scale,.75*scale)

# A rotation blend can lift both feet, even when the outgoing stance
# and incoming push are each firmly grounded. Read the incoming soles
# before applying the bridge, preserving the actual airborne run stride.
var _takeoff_from:=Vector2.INF
var support_limit:=INF

func begin_load(a) -> void:
    var b=a._sole
    b.lowest(false,Vector3.UP,true)
    _takeoff_from=b.per_foot.max(Vector2.ZERO)

func takeoff_limit(a,dt:float) -> Vector2:
    support_limit=INF
    if not _takeoff_from.is_finite():return Vector2.INF
    var flight=a._flight
    if not flight or not a._bridge.busy() or a._elapsed>flight.push:
        _takeoff_from=Vector2.INF
        return Vector2.INF
    var b=a._sole
    b.lowest(false,Vector3.UP,true)
    var end:float=minf(a._bridge._length,.095)
    var weight:=smoothstep(0.,end,a._bridge._time+dt)
    var to:Vector2=b.per_foot.max(Vector2.ZERO)
    # A high downhill foot can be the incoming stance foot. Interpolating
    # each height independently can leave both feet up during the handoff.
    # Keep one load-bearing foot only if both source poses have one.
    var prior:=minf(_takeoff_from.x,_takeoff_from.y)
    var next:=minf(to.x,to.y)
    if maxf(prior,next)<.018:
        support_limit=maxf(.004,lerpf(prior,next,weight)*a.fit.ratio)
    var goal:Vector2=_takeoff_from.lerp(to,weight)
    return goal.max(Vector2.ONE*.004)*a.fit.ratio

func keep_load(a,goal:Vector2,plane:float,dt:float) -> void:
    if not is_finite(plane) or absf(plane)>.14*a.fit.ratio:return
    var b=a._sole
    b.lowest(false,Vector3.UP,true)
    var raised:Vector2=b.per_foot*a.fit.ratio-Vector2.ONE*plane-goal
    if maxf(raised.x,raised.y)<.002:return
    offset_feet(a,raised.clamp(Vector2.ZERO,Vector2.ONE*.29*a.fit.ratio),Vector3.DOWN,dt)

func protect(a,plane:float,dt:float,launching:=false) -> void:
    # A crossfade can drive a swinging foot through the ground. Protect
    # only the loaded portion. Once airborne the donor knee is free.
    if _side>=0 or not is_finite(plane):return
    if not launching and (not a._bridge.busy() or absf(plane)>.025):return
    var threshold:float=plane/a.fit.ratio-.028
    if a._sole.lowest(false,Vector3.UP,true)>=threshold:return
    _bind(a._anim.get_parent() as Skeleton3D)
    for leg in 2:
        var lift:float=threshold-a._sole.per_foot[leg]
        if lift<=0.:continue
        var c:Array=_legs[leg]
        _solve(c,_rig.get_bone_global_pose(c[0]),_rig.get_bone_global_pose(c[1]),
            _rig.get_bone_global_pose(c[2]),Vector3.UP*minf(lift,.22 if launching else .18),1.,dt,launching)

func clear_tread(a,lift:Vector2,dt:float) -> void:
    offset_feet(a,lift,Vector3.UP,dt)

func offset_feet(a,shift:Vector2,direction:Vector3,dt:float) -> void:
    if shift.x<.002 and shift.y<.002:return
    _bind(a._anim.get_parent() as Skeleton3D)
    var local:=_rig.global_basis.inverse()*direction
    for side in 2:
        if shift[side]<.002:continue
        var leg:Array=_legs[side]
        _solve(leg,_rig.get_bone_global_pose(leg[0]),_rig.get_bone_global_pose(leg[1]),
            _rig.get_bone_global_pose(leg[2]),local*shift[side],1.,dt,true)

func apply(a,plane:float,dt:float) -> void:
    if _side<0:return
    var lateral:bool=a._flight!=null and a._flight.side_lead>0
    if not is_instance_valid(_rig) or _rig!=a._anim.get_parent() or not is_finite(plane) or (not lateral and absf(plane)>.025):
        clear()
        return
    if _land and (a._action!=&"" or not a.is_on_floor() or a._pose!=a.HEIGHT or a._takeoff>0. or a.surfaces.active):
        clear()
        return
    var dist:float=(a.global_position-_start).length()
    var t:=_clock/_limit if lateral else maxf(dist/_span,_clock/_limit)
    if t>=1.:
        clear()
        return
    var weight:=1.-smoothstep(.55 if _land else .62,1.,t)
    _clock+=dt
    var c:Array=_legs[_side]
    var thigh:=_rig.get_bone_global_pose(c[0])
    var knee:=_rig.get_bone_global_pose(c[1])
    var foot:=_rig.get_bone_global_pose(c[2])
    var toe:=_rig.get_bone_global_pose(c[3]).origin
    var offset:=_rig.to_local(_anchor)-toe
    offset.y=0.
    if _fresh:
        # A running cut-in can start with the push foot still in the air.
        # Follow that foot until it touches down, then hold its world anchor.
        if lateral:
            if a._elapsed>a._flight.push:
                clear()
                return
            a._sole.lowest(false,Vector3.UP,true)
            if a._sole.per_foot[_side]>.025:
                _anchor=_rig.to_global(toe)
                return
        # A skipped gait key can leave the previous sample on the swing leg.
        if offset.length()>.16:
            _anchor=_rig.to_global(toe)
            _span=clampf((_anchor-_start).dot(_axis)+.36*a.fit.ratio,.17*a.fit.ratio,.75*a.fit.ratio)
            offset=Vector3.ZERO
        _fresh=false
    if not _land:
        weight*=1.-smoothstep(.075,.175,toe.y)
        if weight<.001:
            clear()
            return
    # Use the fitted sole samples instead of a fixed ankle pivot height.
    var gap:float=a._sole.lowest(false)-(plane+.002)/a.fit.ratio
    # On a side launch release the foot as it rises with the capture.
    offset.y=clampf(-gap,0. if lateral else -.105,.075)
    # Fade the target itself. The engine emits modification_processed
    # before applying influence, so fading only the modifier would snap.
    offset=offset.limit_length(.38 if lateral else .26)*weight
    _solve(c,thigh,knee,foot,offset,weight,dt,lateral)

func _solve(c:Array,thigh:Transform3D,knee:Transform3D,foot:Transform3D,offset:Vector3,weight:float,dt:float,tread:=false) -> void:
    for j in 3:_solver.set_bone_rest(j,_rig.get_bone_rest(c[j]))
    var target:=foot.origin+offset
    var reach:=thigh.origin.distance_to(knee.origin)+knee.origin.distance_to(foot.origin)-.003
    var delta:=target-thigh.origin
    var adjust:=(delta-delta.limit_length(reach)).limit_length(.095)*weight
    if adjust.length_squared()>.00000001:
        var hip:=_rig.get_bone_global_pose(_hip)
        hip.origin+=adjust
        RigPose.move_pelvis(_rig,_hip,hip.origin)
        thigh.origin+=adjust
        knee.origin+=adjust
    var pole:=(knee.origin-thigh.origin).slide((target-thigh.origin).normalized())
    if pole.length()<.0005:pole=Vector3.BACK
    _target.position=target
    _pole.position=knee.origin+pole.normalized()*.24
    if tread:
        # Carry the donor's bend plane with the ankle as it rises. Using
        # the old knee relative to the raised foot can reverse the pole.
        var axis:=(foot.origin-thigh.origin).normalized()
        var aim:=(target-thigh.origin).normalized()
        var bend:=(knee.origin-thigh.origin).slide(axis)
        # On the ground a straight leg can lose its pole. In mid-flip the
        # knee must keep the bend plane of the rotating take instead.
        if absf(offset.y)>.00001 or bend.length_squared()<.0000001:
            # The clip can be facing backwards relative to its model
            # during a twist or a turn finish. Take the bend direction
            # from the animated thigh, including the donor's bone roll.
            var swing:=thigh.basis*_rig.get_bone_global_rest(c[0]).basis.inverse()
            var forward:Vector3=(swing*Vector3.BACK).slide(axis).normalized()
            bend+=forward*maxf(.0,.025-bend.dot(forward))
        _pole.position=thigh.origin+Quaternion(axis,aim)*bend.normalized()*.42
    _solver.set_bone_pose(0,thigh)
    _solver.set_bone_pose(1,_rig.get_bone_pose(c[1]))
    _solver.set_bone_pose(2,_rig.get_bone_pose(c[2]))
    _result.clear()
    _solver.advance(dt)
    _solver.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
    if _result.is_empty():return
    RigPose.rotate_joint(_rig,c[0],_result[0].basis)
    RigPose.rotate_joint(_rig,c[1],_result[1].basis)
    # Keep the capture's heel roll and ankle orientation.
    RigPose.rotate_joint(_rig,c[2],foot.basis)
