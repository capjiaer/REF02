extends SkeletonModifier3D
const sizing = preload("res://library/fit/heights.tres")
const Handoff = preload("res://library/fit/hand_orientation.gd")
var actor: CharacterBody3D
var factor := 1.0
var height := 1.68
var reach_ratio := 1.0
var arm := 0.0
var leg := 0.0
var span := 0.0
var build := "default"
var lengths := [0.0,0.0]
var pose_roots := {}
var wrists := []
var fingertips:Array[int]=[]
var elbows := []
var shoulders := []
var targets := []
var poles := []
var solvers := []
var weights := [0.0,0.0]
var axes := [Basis.IDENTITY,Basis.IDENTITY]
var goals := [Vector3.ZERO,Vector3.ZERO]
var errors := [0.0,0.0]
var world_wrist := [Vector3.ZERO,Vector3.ZERO]
var pelvis: int
var _rig: Skeleton3D

func bind(character: CharacterBody3D) -> void:
    actor=character
    _rig=actor.skeleton
    _rig.add_child(self)
    _rig.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
    pelvis=_rig.find_bone("pelvis")
    for side in ["l","r"]:
        var s := _rig.find_bone("upperarm_"+side)
        var e := _rig.find_bone("lowerarm_"+side)
        var w := _rig.find_bone("hand_"+side)
        shoulders.append(s)
        elbows.append(e)
        wrists.append(w)
        fingertips.append(_rig.find_bone("middle_04_leaf_"+side))
        pose_roots[e]=_rig.get_bone_rest(e)
        pose_roots[w]=_rig.get_bone_rest(w)
        var goal := Node3D.new()
        var pole := Node3D.new()
        var ik := TwoBoneIK3D.new()
        goal.name="WristGoal_"+side
        pole.name="ElbowPole_"+side
        ik.name="ContactIK_"+side
        ik.influence=0.0
        _rig.add_child(goal)
        _rig.add_child(pole)
        _rig.add_child(ik)
        ik.setting_count=1
        ik.set_root_bone(0,s)
        ik.set_middle_bone(0,e)
        ik.set_end_bone(0,w)
        ik.set_target_node(0,ik.get_path_to(goal))
        ik.set_pole_node(0,ik.get_path_to(pole))
        ik.set_pole_direction(0,SECONDARY_DIRECTION_NONE)
        ik.set_mutable_bone_axes(true)
        solvers.append(ik)
        poles.append(pole)
        targets.append(goal)
    var guard := Handoff.new()
    guard.fit=self
    guard.name="PalmOrientation"
    _rig.add_child(guard)
    leg=_rig.get_bone_rest(_rig.find_bone("calf_l")).origin.length()+_rig.get_bone_rest(_rig.find_bone("foot_l")).origin.length()
    configure(actor.profile.height,1.0)

func configure(metres: float,arm_ratio: float) -> void:
    height=clampf(metres,1.20,1.80)
    factor=height/sizing.reference_height
    reach_ratio=clampf(arm_ratio,.9,1.1)
    actor.model.scale=Vector3.ONE*factor
    build="compact" if metres<1.40 else ("tall" if metres>1.72 else "default")
    # Separate joint offsets and skin scaling. Avoid shear from scaling the
    # parent chain. The hand mesh retains its original size and orientation.
    for i in 2:
        lengths[i]=0.0
        for idx in [elbows[i],wrists[i]]:
            var rest: Transform3D=pose_roots[idx]
            rest.origin*=reach_ratio
            _rig.set_bone_rest(idx,rest)
            _rig.set_bone_pose_position(idx,rest.origin)
            lengths[i]+=rest.origin.length()
        for idx in [shoulders[i],elbows[i]]:
            _rig.set_bone_skin_scale(idx,Vector3(1,reach_ratio,1))
        solvers[i].reset()
    arm=minf(lengths[0],lengths[1])
    span=(_rig.get_bone_global_rest(shoulders[0]).origin.y+arm-.15)*factor
    for proxy in actor.bodies:
        var idx: int = proxy.get_bone()
        if idx in shoulders or idx in elbows:
            var attached: int = _rig.get_bone_children(idx)[0]
            var link := _rig.get_bone_rest(attached).origin
            proxy.set_height(link.length()+proxy.get_radius()*1.22)
            proxy.set_position_offset(link*.5)
            proxy.get_child(0).mesh.height=proxy.get_height()

func wall_distance() -> float:
    return (.304+(arm-.400)*.58)*factor

func arm_span() -> float:
    return arm*factor

# Shared by the sweep and the IK target. Project each planted hand on the
# floor, using anatomical spacing even when the player changes travel.
func cart_plant(origin:Vector3,along:Vector3,facing:Vector3,first:bool,extra:float) -> Vector3:
    var dx:=1.15001 if first else 1.69051
    var dz:=-.17109 if first else -.26174
    return origin+along*(dx*factor+.5*extra)+facing*dz*factor

func _process_modification_with_delta(_delta: float) -> void:
    if not is_instance_valid(actor) or solvers.size()!=2: return
    var key: StringName = actor.clip
    var timer: AnimationPlayer = actor.animator
    var phase := timer.current_animation_position/maxf(.001,timer.current_animation_length) if timer.is_playing() else 1.0
    var cart: bool = actor.action==&"Cartwheel"
    var wall: bool = actor.action==&"Wall"
    var mounting:bool=actor.action in [&"LedgeUp",&"ReachUp"]
    var mantle: bool = actor.action==&"Mantle"
    var vault: bool = actor.action==&"Vault"
    var support := Vector3.ZERO
    var strongest := 0.0
    for i in 2:
        solvers[i].influence=0.0
        weights[i]=0.0
        errors[i]=0.0
        if not (cart or wall or mantle or vault or mounting or actor.action==&"Grab"): continue
        var w: float = sizing.hand_weight(key,i,phase)
        if wall: w=1.0 if key==&"Cling" else .84
        if w<.0001: continue
        var wrist := _rig.get_bone_global_pose(wrists[i])
        var goal := wrist.origin
        axes[i]=wrist.basis
        if cart:
            var left := key==&"CartwheelLeft"
            var first := (i==0)==left
            var world:=cart_plant(actor._start,actor._direction,actor.model.global_basis.z.normalized(),first,actor.flight.cart_offset)
            world.y+=.0608*factor
            goal=_rig.to_local(world)
        elif vault:
            var top: float=(_rig.to_local(Vector3(actor.position.x,actor._wall_top,actor.position.z))).y
            # Offset from the wrist to the lowest palm vertex through the support.
            var frame := phase*22
            goal.y=top+lerpf(.082,.139,clampf((frame-9.0)/2.0,0,1))
            var surface: Vector3 = actor._wall_center
            var depth := _rig.to_local(surface).z
            goal.z=clampf(goal.z,depth-.245/factor,depth+.245/factor)
        elif mounting:
            # Bring the hands up outside the lip before reaching over it.
            var edge_depth:=lerpf(-.220,.007,smoothstep(.237,.308,phase))
            var contact:Vector3=actor.terrain.top+actor._direction*edge_depth*factor
            var at_edge:=_rig.to_local(contact)
            goal.y=at_edge.y+(.080 if key==&"LedgeUp" else .063+.009*smoothstep(.43,.54,phase))
            if key==&"LedgeUp" and fingertips[i]>=0:
                # Flatten the supporting palm as the shoulder passes over
                # the edge. Keep the captured wrist twist and elbow pole.
                var tip:=_rig.get_bone_global_pose(fingertips[i]).origin-wrist.origin
                var axis:=tip.cross(Vector3.UP)
                if axis.length_squared()>.000001:
                    var pitch:=asin(clampf(tip.normalized().y,-1.,1.))
                    var limit:=asin(clampf(-.049/maxf(.001,tip.length()),-1.,1.))
                    axes[i]=wrist.basis.rotated(axis.normalized(),maxf(0.,limit-pitch)*w)
            goal.z=at_edge.z
            goal.x=clampf(goal.x,-.25,.25)
        elif mantle:
            var local_top := _rig.to_local(actor._wall_center+Vector3.UP*(actor._wall_top-actor._wall_center.y))
            goal.y=local_top.y+.037
            goal.z=wall_distance()/factor+.035-actor._direction.dot(actor.position-actor._start)/factor
        else:
            goal.z=wall_distance()/factor-.058
            if actor._wall_top>0:
                goal.y=minf(goal.y,(actor._wall_top-actor.position.y)/factor+.022)
        var from := _rig.get_bone_global_pose(shoulders[i]).origin
        var ray := goal-from
        var excess := ray.length()-float(lengths[i])+.003
        if excess>0 and (cart or vault or mantle or mounting or wall):
            var move := ray.normalized()*minf(excess,.205 if mounting else .158)*w
            if move.length()>strongest:
                strongest=move.length()
                support=move
        goals[i]=goal
        weights[i]=w
    if mounting and strongest>0:
        # Both wrists may carry weight at the same time. Fit one pelvis
        # correction to both reach spheres so the second hand stays attached.
        for pass_index in 3:
            for i in 2:
                if weights[i]<.98:continue
                var delta:Vector3=goals[i]-_rig.get_bone_global_pose(shoulders[i]).origin-support
                var reachable:float=lengths[i]-.002
                support+=delta-delta.limit_length(reachable)
                support=support.limit_length(.256)
    if strongest>0:
        var pose := _rig.get_bone_global_pose(pelvis)
        pose.origin+=support
        _rig.set_bone_global_pose(pelvis,pose)
    for i in 2:
        var w: float=weights[i]
        if w<.0001: continue
        var base := _rig.get_bone_global_pose(shoulders[i]).origin
        var bent := _rig.get_bone_global_pose(elbows[i]).origin
        var goal: Vector3=goals[i]
        var axis := (goal-base).normalized()
        var pole := bent-base-axis*(bent-base).dot(axis)
        if pole.length()<.0003: pole=Vector3.BACK
        poles[i].position=bent+pole.normalized()*.15
        targets[i].position=base+(goal-base).limit_length(float(lengths[i])-.0002)
        solvers[i].influence=w
