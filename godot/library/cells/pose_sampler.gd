extends RefCounted
## A read-only view of the rig-specific Godot tracks. A stage owns only
## its source frames. No clipped animation resources or shared pose state.
const HZ:=60.
var _rig:Skeleton3D
var _animation:Animation
var _rotation:=PackedInt32Array()
var _bones:=PackedInt32Array()
var _stance:=PackedByteArray()
var _pelvis:=-1
var _position:=-1

func bind(player:AnimationPlayer,take:StringName) -> bool:
    if not player.has_animation(take):return false
    _rig=player.get_parent() as Skeleton3D
    if not _rig:return false
    _animation=player.get_animation(take)
    _pelvis=_rig.find_bone("pelvis")
    _position=-1
    _rotation.clear()
    _bones.clear()
    _stance.clear()
    for track in _animation.get_track_count():
        var path:=_animation.track_get_path(track)
        if path.get_subname_count()!=1:continue
        var idx:=_rig.find_bone(path.get_subname(0))
        if idx<0:return false
        match _animation.track_get_type(track):
            Animation.TYPE_POSITION_3D:
                if idx!=_pelvis:return false
                _position=track
            Animation.TYPE_ROTATION_3D:
                _rotation.append(track)
                _bones.append(idx)
                var joint:=String(path.get_subname(0)).get_slice("_",0)
                _stance.append(int(idx==_pelvis or joint in ["thigh","calf","foot","ball"]))
            _:return false
    return _position>=0 and _pelvis in _bones

func sample(part:Dictionary,frame:float,weight:=1.,stance:=false) -> void:
    if weight<=0.:return
    var at:=clampf(frame,part.first,part.limit-1)/HZ
    for slot in _rotation.size():
        # Feet can prepare for impact in flight. Pulling the hands into
        # an early compression pose can instead drive fingers into a slope.
        if stance and not _stance[slot]:continue
        var bone:=_bones[slot]
        var q:=_animation.rotation_track_interpolate(_rotation[slot],at).normalized()
        if weight<1.:
            q=_rig.get_bone_pose_rotation(bone).normalized().slerp(q,weight).normalized()
        _rig.set_bone_pose_rotation(bone,q)
    var pos:=_animation.position_track_interpolate(_position,at)
    if weight<1.:pos=_rig.get_bone_pose_position(_pelvis).lerp(pos,weight)
    _rig.set_bone_pose_position(_pelvis,pos)

# Align the outgoing turn to the incoming contact before touchdown. Read
# the same boundary sample from each complete source only to form a fixed
# correction. This avoids reselecting the quaternion hemisphere mid-blend.
func seam(other,frame:int) -> Dictionary:
    var at:=frame/HZ
    var offsets:Array[Quaternion]=[]
    for i in _rotation.size():
        var idx:int=other._bones.find(_bones[i])
        if idx<0:return {}
        var a:=_animation.rotation_track_interpolate(_rotation[i],at).normalized()
        var b:Quaternion=other._animation.rotation_track_interpolate(other._rotation[idx],at).normalized()
        offsets.append((b*a.inverse()).normalized())
    var delta:Vector3=other._animation.position_track_interpolate(other._position,at)-_animation.position_track_interpolate(_position,at)
    return {"rotation":offsets,"pelvis":delta}

func align(correction:Dictionary,weight:float):
    if weight<=0.:return
    for j in _rotation.size():
        var idx:=_bones[j]
        var offset:=Quaternion.IDENTITY.slerp(correction.rotation[j],weight)
        _rig.set_bone_pose_rotation(idx,(offset*_rig.get_bone_pose_rotation(idx)).normalized())
    _rig.set_bone_pose_position(_pelvis,_rig.get_bone_pose_position(_pelvis)+correction.pelvis*weight)
