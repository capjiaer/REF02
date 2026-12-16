extends RefCounted
## Short, in-memory history of the *blended* player poses, including manual
## support adjustments. Scrubbing changes a visible child, never the capsule,
## animation clock, input queue or physics world. One rig per history.
const SECONDS := 6.0
const CAPACITY := 2400
var frames: Array[Dictionary] = []
var offset := 0
var _rig: Skeleton3D
var _pelvis := -1
var _time := 0.0
var _pending:Dictionary={}
var _exit:=""

func reset(rig: Skeleton3D) -> void:
    _rig = rig
    _pelvis = rig.find_bone(&"pelvis")
    frames.clear()
    offset = 0
    _time = 0.
    _pending={}
    _exit=""

# Attach facts to a physics frame, not a raw keyboard history. K can arrive
# after a short obstruction message or while inspecting a previous attempt.
func flip_request(actor,clip:StringName,air:=false) -> void:
    var p:Vector3=actor.global_position
    var face:Vector3=actor._model.global_basis.z.normalized() if air else actor._facing
    _pending={"clip":String(clip),"air":air,"origin_m":[p.x,p.y,p.z],
        "facing_degrees":rad_to_deg(atan2(face.x,face.z)),"speed_mps":actor.speed_mps}

func flip_exit(falling:bool) -> void:
    _exit="转入自由下落" if falling else "碰撞后收势"

func last_flip() -> Dictionary:
    var index:=frames.size()-1-offset
    if index<0:return {}
    var outcome:=""
    for i in range(index,-1,-1):
        var f:Dictionary=frames[i]
        if f.has("flip_exit"):outcome=f.flip_exit
        if not f.has("flip"):continue
        var note:Dictionary=f.flip.duplicate()
        note.seconds_ago=frames[index].stamp-f.stamp
        if not outcome.is_empty():note.exit=outcome
        return note
    return {}

func _store_flip(actor) -> void:
    if not _pending.is_empty():
        var result:="已接入"
        if actor.surfaces.grip.pending():result="起跳探沿"
        elif _pending.air and not actor.air_link.active:result=actor.air_link.reason
        elif actor._blocked>0.:result=_surface(actor)
        _pending.result=result
        frames[-1].flip=_pending
        _pending={}
    if not _exit.is_empty():
        frames[-1].flip_exit=_exit
        _exit=""

# Record the decision made during physics. Rewinding must not raycast
# today's world or present the live actor's status as a historical frame.
func _surface(actor) -> String:
    if actor._blocked>0.:
        return actor._obstruction if actor._obstruction!="" else "动作空间不足"
    var s=actor.surfaces
    if s.grip.holding:return "双手已抓沿"
    if s.grip.pending():return "起跳探沿"
    if s.active:return "台沿  %.0f cm" % (100.*s.terrain.rise)
    if actor._carry_fall:return "自由下落"
    var jump=actor.air_link
    if jump.active:
        var reverse:bool=jump.clip==&"backflip" or jump.clip.begins_with("ref_044")
        return "%s  ·  预计 %.2f 秒落地"%["空中后翻" if reverse else "空中前翻",maxf(0.,jump.length-jump.elapsed)]
    if jump.armed and jump.message_time>0.:return jump.reason.get_slice("，",0)
    var f=actor._flight
    if f:
        if f.open_end:return "未探到落点"
        if f.terrain.uncertain_landing:return "台沿落脚待确认"
        if f.terrain.grade.active:return "沿坡  %+.0f cm" % (100.*f.terrain.grade.rise)
        if f.terrain.hurdle.active:return "%s  %.0f cm" % [f.terrain.title,100.*f.terrain.hurdle.rise]
        if f.drop>0.:return "落差  %.0f cm" % (100.*f.drop)
        return "翻转路径可用"
    if s.stairs.supported:return "前脚有支撑"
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
