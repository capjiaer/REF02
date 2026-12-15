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

func reset(rig: Skeleton3D) -> void:
    _rig = rig
    _pelvis = rig.find_bone(&"pelvis")
    frames.clear()
    offset = 0
    _time = 0.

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
    frames.append({
        "stamp": _time, "clip": clip, "at": at,
        "action": actor.action_label, "speed": actor.speed_mps,"facing_mode":actor.footwork.enabled,
        "origin": actor.global_position, "height": actor._pose,
        "model": actor._model.global_transform, "rotations": rotations, "face": actor.expression.values,
        "pelvis": _rig.get_bone_pose_position(_pelvis)
    })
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
