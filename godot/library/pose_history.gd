extends RefCounted
## Short, in-memory history of the *blended* player poses, including manual
## support adjustments. Scrubbing changes a visible child, never the capsule,
## animation clock, input queue or physics world. One rig per history.
const SideFlip=preload("res://library/side_flip.gd")
const SECONDS := 6.0
const CAPACITY := 2400
var frames: Array[Dictionary] = []
var offset := 0
var _rig: Skeleton3D
var _pelvis := -1
var _time := 0.0
var _pending:Dictionary={}
var _exit:=""
var _impact:Dictionary={}
var _roll_events:Array[Dictionary]=[]

func reset(rig: Skeleton3D) -> void:
    _rig = rig
    _pelvis = rig.find_bone(&"pelvis")
    frames.clear()
    offset = 0
    _time = 0.
    _pending={}
    _exit=""
    _impact={}
    _roll_events=[]

func roll_event(stage:String,at:float,reason:="") -> void:
    var event:={"stage":stage,"clip_seconds":at}
    if reason!="":event.reason=reason
    _roll_events.append(event)

func has_event() -> bool:
    return not _pending.is_empty() or _exit!="" or not _roll_events.is_empty()

# Attach facts to a physics frame, not a raw keyboard history. K can arrive
# after a short obstruction message or while inspecting a previous attempt.
func flip_request(actor,clip:StringName,air:=false) -> void:
    var p:Vector3=actor.global_position
    var face:Vector3=actor._model.global_basis.z.normalized() if air else actor._facing
    _pending={"clip":String(clip),"air":air,"origin_m":[p.x,p.y,p.z],
        "facing_degrees":rad_to_deg(atan2(face.x,face.z)),"speed_mps":actor.speed_mps}

# Only copy ordinary numbers and labels into K. A resource id is local to
# this process, and the contact may have been removed before a replay.
func grip_check(target:Dictionary,hit:Dictionary) -> void:
    if _pending.is_empty():return
    var n:Vector3=target.normal
    var p:Vector3=target.position
    _pending.grip_check={"surface":String(target.collider.name),"shape":target.shape,
        "normal":[n.x,n.y,n.z],"point_m":[p.x,p.y,p.z],
        "confirmed":not hit.is_empty(),"shared_edge":hit.get("shared_edge",false)}

# Keep every attempted arc, including the first reason from the long route.
func side_attempts(plan,flight) -> void:
    if _pending.is_empty():return
    if not plan.rejected.is_empty():_pending.long_obstruction=plan.rejected[0].reason
    var decision:Dictionary=plan.selected.duplicate()
    decision.rejected=plan.rejected.duplicate(true)
    decision.direction=SideFlip.direction(_pending.clip)
    if flight:
        decision.entry_frame=roundi(flight.entry*flight.HZ)
        decision.lead_frames=flight.side_lead
        if flight.side_lead:decision.plant=SideFlip.plant_foot(_pending.clip)
    _pending.side=decision

func flip_exit(actor,falling:bool,hit:KinematicCollision3D=null) -> void:
    _exit="转入自由下落" if falling else "碰撞后收势"
    _impact={}
    if not hit:return
    var p:=hit.get_position()
    var normal:=hit.get_normal()
    var stage:="空中"
    var flight=actor._flight
    if flight and actor._elapsed<=flight.push:stage="蹬地"
    elif flight and (flight.braked or actor._elapsed>=flight.touch):stage="落地"
    if flight and flight.braked:_exit="落地收步"
    # Store only numbers from the actual sweep. A collider may no longer
    # exist by the time K or the replay controls are used.
    _impact={"phase":stage,"clip_seconds":actor._elapsed,
        "position_m":[p.x,p.y,p.z],"normal":[normal.x,normal.y,normal.z],
        "remaining_m":hit.get_remainder().length()}

func last_flip() -> Dictionary:
    var index:=frames.size()-1-offset
    if index<0:return {}
    var outcome:=""
    var contact:Dictionary={}
    var follow:Array=[]
    for i in range(index,-1,-1):
        var f:Dictionary=frames[i]
        if f.has("roll_link"):follow=f.roll_link+follow
        if f.has("flip_exit") and outcome.is_empty():
            outcome=f.flip_exit
            contact=f.get("impact",{})
        if not f.has("flip"):continue
        var note:Dictionary=f.flip.duplicate()
        note.seconds_ago=frames[index].stamp-f.stamp
        if not outcome.is_empty():note.exit=outcome
        if not contact.is_empty():note.impact=contact
        if not follow.is_empty():note.roll_link=follow
        return note
    return {}

func wall_sequence() -> Array:
    var result:=[]
    var end:=frames.size()-1-offset
    var prior:=""
    for i in range(end+1):
        var f:=frames[i]
        var state:String=f.get("climb","")
        if state==prior:continue
        prior=state
        if state!="":
            result.append({"state":state,"clip":f.clip,"height_m":f.origin.y,
                "seconds_ago":frames[end].stamp-f.stamp})
    return result

func _store_flip(actor) -> void:
    if not _roll_events.is_empty():
        frames[-1].roll_link=_roll_events
        _roll_events=[]
    if not _pending.is_empty():
        var result:="已接入"
        if actor.surfaces.grip.pending():result="起跳探沿"
        elif _pending.air and not actor.air_link.active:result=actor.air_link.reason
        elif actor._blocked>0.:result=_surface(actor)
        if _pending.air and actor.air_link.active:
            _pending.gain_m=actor.air_link.gain
        elif not _pending.air and actor._blocked<=0. and actor._flight and actor._flight.stationary:
            _pending.in_place=true
            _pending.retreat_m=actor._flight.terrain.retreat
            if _pending.clip in SideFlip.COMPANY:_pending.matched_turn=actor._flight.matched()
        elif not _pending.air and actor._blocked<=0. and _pending.clip in SideFlip.COMPANY:
            _pending.matched_turn=actor._flight!=null and actor._flight.matched()
            if actor._flight and actor._flight.terrain.grade.active:
                _pending.grade_m=actor._flight.terrain.grade.rise
            if actor._flight and actor._flight.side_rise():
                _pending.rise_m=actor._flight.terrain.rise
            if actor._flight and actor._flight.side_drop():
                _pending.drop_m=actor._flight.drop
                _pending.lip_extra_m=actor._flight.lip_extra
        if not _pending.air and actor._flight and actor._flight.brake_trim>0.:
            _pending.brake_trim_m=actor._flight.brake_trim
        if not _pending.air and actor._flight and not actor._flight.terrain.glance_heading.is_zero_approx():
            var heading:Vector3=actor._flight.terrain.glance_heading
            _pending.wall_heading_degrees=rad_to_deg(atan2(heading.x,heading.z))
            _pending.wall_offset_m=actor._flight.terrain.wall_offset
        if not _pending.air and actor.assembly.decision.get("action")=="frontflip" and actor._blocked<=0.:
            _pending.assembly=actor.assembly.decision.duplicate(true)
        _pending.result=result
        frames[-1].flip=_pending
        _pending={}
    if not _exit.is_empty():
        frames[-1].flip_exit=_exit
        if not _impact.is_empty():frames[-1].impact=_impact
        _exit=""
        _impact={}

# Record the decision made during physics. Rewinding must not raycast
# today's world or present the live actor's status as a historical frame.
func _surface(actor) -> String:
    if actor._blocked>0.:
        return actor._obstruction if actor._obstruction!="" else "动作空间不足"
    var s=actor.surfaces
    if s.grip.holding:return "双手已抓沿"
    if s.grip.pending():return "起跳探沿"
    if s.grip.from_fall:return "下落抓沿"
    if s.seeking_wall:return "等待抓取"
    if s.active:return "台沿  %.0f cm" % (100.*s.terrain.rise)
    if actor._carry_fall:return "自由下落"
    var jump=actor.air_link
    if jump.active:
        var reverse:bool=jump.clip==&"backflip" or jump.clip.begins_with("ref_044")
        var title:="空中后翻" if reverse else "空中前翻"
        if jump.gain>0.:title+="  +%.2f m"%jump.gain
        return "%s  ·  预计 %.2f 秒落地"%[title,maxf(0.,jump.length-jump.elapsed)]
    if jump.armed and jump.message_time>0.:return jump.reason.get_slice("，",0)
    var f=actor._flight
    if f:
        if f.open_end:return "未探到落点"
        if f.terrain.uncertain_landing:return "台沿落脚待确认"
        if not f.terrain.glance_heading.is_zero_approx():return "沿墙翻转"
        if f.stationary:return "原地侧翻"
        if f.brake_trim>0.:return "缩短刹步  %.0f cm" % (100.*f.brake_trim)
        if f.side_rise():return "侧翻上台  +%.0f cm" % (100.*f.terrain.rise)
        if f.terrain.grade.active and f.drop==0.:return "沿坡  %+.0f cm" % (100.*f.terrain.grade.rise)
        if f.terrain.hurdle.active:return "%s  %.0f cm" % [f.terrain.title,100.*f.terrain.hurdle.rise]
        if f.drop>0.:return "落差  %.0f cm" % (100.*f.drop)
        if f.matched():return "侧翻 · 后翻腾空距离"
        return "翻转路径可用"
    if actor._action in SideFlip.COMPANY:return "侧翻 · 原短距离"
    if actor.footing.rim.active:return actor.footing.rim.mode
    if s.stairs.supported:return "前脚有支撑"
    var climbing:String=actor.practice.climb_state(actor)
    if climbing!="":return climbing
    if actor.practice.active:return "墙面动作"
    return "脚下有支撑" if actor.is_on_floor() else "离地"

func movement() -> Dictionary:
    return frames[frames.size()-1-offset].motion if not frames.is_empty() else {}

func record(actor,dt: float) -> void:
    if not _rig or offset != 0:
        return
    _time += dt
    var player: AnimationPlayer = actor._anim
    var clip := player.current_animation
    var at := player.current_animation_position if clip else 0.
    if not clip and player.assigned_animation:
        clip = player.assigned_animation
        at = player.get_animation(clip).length
    var rotations := PackedVector4Array()
    rotations.resize(_rig.get_bone_count())
    for i in rotations.size():
        var q := _rig.get_bone_pose_rotation(i)
        rotations[i] = Vector4(q.x,q.y,q.z,q.w)
    var vertical:float=(actor.global_position.y-frames[-1].origin.y)/dt if dt>0. and not frames.is_empty() else 0.
    var sensors=actor.perception
    frames.append({
        "motion":{"surface":_surface(actor),"cell":actor.choices.cells.at(clip,at),
            "vertical_mps":vertical,"rays":sensors.ray_count,
            "shapes":sensors.shape_count,"sweeps":sensors.sweep_count},
        "stamp": _time, "clip": clip, "at": at,
        "entry":actor.ref_links.last_entry.duplicate(), "exit":actor.ref_links.last_exit.duplicate(),
        "collision_height":actor._capsule.height,
        "action": actor.action_label, "speed": actor.speed_mps,"facing_mode":actor.footwork.enabled,
        "origin": actor.global_position, "height": actor._pose,
        "model": actor._model.global_transform, "rotations": rotations, "face": actor.expression.values,
        "pelvis": _rig.get_bone_pose_position(_pelvis)
    })
    if not actor.assembly.decision.is_empty():
        frames[-1].motion.assembly=actor.assembly.decision.duplicate(true)
        if not actor.assembly.current.is_empty():
            frames[-1].motion.assembly.playing=actor.assembly.current.duplicate()
    if is_finite(actor.footing.gap.x) or actor.footing.rim.active:
        # Save contact locations with the measured gaps. Replaying a
        # frame must not resample the live pose or the current floor.
        var points:=[]
        var gaps:=[]
        for i in 2:
            var p:Vector3=actor.footing.supports[i]
            var gap:float=actor.footing.gap[i]
            # Over open air there is no contact point to draw or finite
            # distance to record. Keep the other foot's actual measurement.
            points.append([p.x,p.y,p.z] if is_finite(gap) else null)
            gaps.append(snappedf(gap*1000.,.1) if is_finite(gap) else null)
        frames[-1].motion.foot_ground_m=points
        frames[-1].motion.slope_deg=snappedf(actor.footing.slope_deg,.1)
        frames[-1].motion.feet_mm=gaps
        if actor.footing.rim.active:
            frames[-1].motion.ledge_stance=actor.footing.rim.report()
        frames[-1].motion.plant_weights=[snappedf(actor.footing.contact.x,.01),snappedf(actor.footing.contact.y,.01)]
    var climbing:String=actor.practice.climb_state(actor)
    if actor.surfaces.grip.from_fall:climbing="双手已抓沿" if actor.surfaces.grip.holding else "下落抓沿"
    if climbing!="":frames[-1].climb=climbing
    _store_flip(actor)
    while frames.size() > CAPACITY or _time - frames[0].stamp > SECONDS + .00001:
        frames.pop_front()

func current() -> Dictionary:
    return frames[frames.size()-1-offset] if offset>0 else {}

func age() -> float:
    return _time-current().stamp if offset>0 else 0.

func seek(model: Node3D,back: int) -> void:
    if frames.is_empty():
        return
    back = clampi(back,0,frames.size()-1)
    if back==offset:
        return
    offset = back
    var pose := frames[frames.size()-1-offset]
    model.global_transform = pose.model
    model.get_meta("expression").write(pose.face)
    _rig.set_bone_pose_position(_pelvis,pose.pelvis)
    var rotations: PackedVector4Array = pose.rotations
    for i in rotations.size():
        var q := rotations[i]
        _rig.set_bone_pose_rotation(i,Quaternion(q.x,q.y,q.z,q.w))

func skip(model: Node3D,seconds: float) -> void:
    if frames.is_empty():
        return
    var index := frames.size()-1-offset
    var target: float = frames[index].stamp + seconds
    while index>0 and seconds<0. and frames[index].stamp>target+.00001:
        index-=1
    while index<frames.size()-1 and seconds>0. and frames[index].stamp<target-.00001:
        index+=1
    seek(model,frames.size()-1-index)
