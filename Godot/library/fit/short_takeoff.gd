extends SkeletonModifier3D
# Near a fence there is no space for the long reaching step in JogToFlip
# or the scissor kick. Reuse the two-foot knee bend in Land for the push,
# then fade into the requested flip once the hands clear the edge.
var actor:CharacterBody3D
var bend:Animation
var tracks:Array[Vector3i]=[]
var lead_thigh:=-1

func bind(a:CharacterBody3D):
    actor=a
    bend=a.animator.get_animation(a.profile.resolve(&"Land"))
    var sk:Skeleton3D=a.skeleton
    lead_thigh=sk.find_bone("thigh_r")
    for i in bend.get_track_count():
        var path:=bend.track_get_path(i)
        var idx:=sk.find_bone(path.get_subname(0))
        if idx>=0:tracks.append(Vector3i(idx,i,bend.track_get_type(i)))
    sk.add_child(self)

func _process_modification_with_delta(_dt:float) -> void:
    if not is_instance_valid(actor):return
    if actor.jump_flip.active:
        actor.jump_flip.align_turn(get_skeleton(),actor.fit.pelvis)
        return
    if actor.action in [&"StepUp",&"LedgeUp",&"ReachUp"] and not actor.terrain.across:
        var u:float=actor._clock/actor._duration
        if actor.action==&"LedgeUp" and lead_thigh>=0:
            # Shorter arms lower the pelvis during support. Keep the lead
            # knee tucked until its toes have swept above the edge.
            var tuck:=clampf((1.-actor.fit.reach_ratio)*10.,0.,1.)
            var lift:=.078*tuck*smoothstep(.18,.295,u)*(1.-smoothstep(.36,.55,u))
            if lift>.0001:
                var sk:=get_skeleton()
                var thigh:=sk.get_bone_global_pose(lead_thigh)
                thigh.basis=thigh.basis.rotated(Vector3.LEFT,lift)
                sk.set_bone_global_pose(lead_thigh,thigh)
        var blend:=smoothstep(.615,.94,u)
        if blend>.001:_bend(lerpf(11.,23.,smoothstep(.81,1.,u)),blend,0.)
        return
    if actor.action not in [&"FrontFlip",&"BackFlip"]:return
    var obstacle=actor.flight.hurdle
    if not obstacle.active or not obstacle.compact:return
    var f:float=36.*actor._clock/actor._duration
    if f>=13.:return
    var space:float=(obstacle.front-maxf(0.,obstacle.launch))/obstacle.scale
    var amount:float=(1.-smoothstep(.70,1.02,space))*(1.-smoothstep(6.5,12.5,f))
    if amount<.001:return
    var key:=23.-11.*smoothstep(0.,4.,f)+12.*smoothstep(4.,7.5,f)
    _bend(key,amount,maxf(.0,.55-space)*(-.67 if obstacle.backward else .67))

func _bend(key:float,amount:float,shift:float):
    var time:=minf(key/30.,bend.length)
    var sk:=get_skeleton()
    for item in tracks:
        if item.z==Animation.TYPE_ROTATION_3D:
            var q:=sk.get_bone_pose_rotation(item.x)
            var target:=bend.rotation_track_interpolate(item.y,time)
            sk.set_bone_pose_rotation(item.x,q.slerp(target,amount).normalized())
        elif item.z==Animation.TYPE_POSITION_3D:
            var p:=sk.get_bone_pose_position(item.x)
            sk.set_bone_pose_position(item.x,p.lerp(bend.position_track_interpolate(item.y,time),amount))
    var hip:=sk.get_bone_global_pose(actor.fit.pelvis)
    hip.origin.z-=amount*shift
    sk.set_bone_global_pose(actor.fit.pelvis,hip)
