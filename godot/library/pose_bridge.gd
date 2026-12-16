extends RefCounted
## Blending two back-facing pelvis poses through the rest orientation can
## send the entire body around the long arc. Cross the seam directly in
## local joint space. Every next target still comes from the running clip.
const RigPose=preload("res://library/links/rig_pose.gd")
var _limbs:Dictionary[int,Quaternion]={}
var _incoming:Dictionary[int,Quaternion]={}
var _rig: Skeleton3D
var _old: Array[Quaternion] = []
var _pelvis := -1
var _hip := Vector3.ZERO
var _left := -1
var _right := -1
var _length := 0.
var _time := 0.
var _anchor_palms := true
var _first := true
var _steps:=false
var _legs:=PackedInt32Array()

# When an elbow and wrist support the trunk, interpolating both joints
# in local space adds the shoulder swing to the wrist. Match orientations
# in skeleton space instead. Always solve proximal to distal.
func capture_prone(player:AnimationPlayer,duration:float) -> void:
    capture(player,duration,false)
    for side in ["l","r"]:
        for key in ["upperarm_","lowerarm_","hand_","thigh_","calf_","foot_"]:
            var i:=_rig.find_bone(key+side)
            if i>=0:_limbs[i]=_rig.get_bone_global_pose(i).basis.get_rotation_quaternion().normalized()

func clear() -> void:
    _limbs.clear()
    _incoming.clear()
    _old.clear()
    _rig=null

func capture(player: AnimationPlayer, duration: float, anchor_palms := true, footsteps:=false) -> void:
    clear()
    _anchor_palms=anchor_palms
    _first=true
    _rig=player.get_parent() as Skeleton3D
    _steps=footsteps
    if _steps:
        _legs.clear()
        for key in ["thigh_l","thigh_r","calf_l","calf_r","foot_l","foot_r","ball_l","ball_r"]:
            _legs.append(_rig.find_bone(key))
    _length=duration
    _time=0.
    _pelvis=_rig.find_bone(&"pelvis")
    _hip=_rig.get_bone_pose_position(_pelvis)
    _left=_rig.find_bone(&"hand_l")
    _right=_rig.find_bone(&"hand_r")
    for i in _rig.get_bone_count():
        _old.append(_rig.get_bone_pose_rotation(i).normalized())

func busy() -> bool:
    return _rig!=null

func starting() -> bool:
    return _rig!=null and _first

func _support() -> Vector3:
    return (_rig.get_bone_global_pose(_left).origin+_rig.get_bone_global_pose(_right).origin)*.5

func apply(dt: float) -> void:
    if not _rig:
        return
    _time+=dt
    if _time>=_length:
        clear()
        return
    # Controller travel already follows the new (lower or recover) clip.
    # Preserve its wrist centre while rotating out of a hanging pose so
    # interpolation does not drag both hands through the edge.
    var palms:=_support() if _anchor_palms else Vector3.ZERO
    var u:=smoothstep(0.,_length,_time)
    # Sample all incoming limbs before changing any of their ancestors.
    for i in _limbs:
        _incoming[i]=_rig.get_bone_global_pose(i).basis.get_rotation_quaternion().normalized()
    for i in _old.size():
        if _limbs.has(i):continue
        var target:=_rig.get_bone_pose_rotation(i).normalized()
        if _anchor_palms or (_steps and i in _legs):
            _rig.set_bone_pose_rotation(i,_old[i].slerp(target,u).normalized())
        else:
            # Decay the initial offset in joint space. Recomputing the
            # shortest arc to a moving wrist can switch sides at 180°.
            if _first:
                _old[i]=(_old[i]*target.inverse()).normalized()
            var correction:=_old[i].slerp(Quaternion.IDENTITY,u)
            _rig.set_bone_pose_rotation(i,(correction*target).normalized())
    for i in _limbs:
        var q:=_incoming[i]
        if _first:_limbs[i]=(_limbs[i]*q.inverse()).normalized()
        var blended:=(_limbs[i].slerp(Quaternion.IDENTITY,u)*q).normalized()
        RigPose.rotate_joint(_rig,i,Basis(blended))
    _first=false
    _rig.set_bone_pose_position(_pelvis,_hip.lerp(_rig.get_bone_pose_position(_pelvis),u))
    if not _anchor_palms:
        return
    var delta:=palms-_support()
    var parent:=_rig.get_bone_global_pose(_rig.get_bone_parent(_pelvis))
    _rig.set_bone_pose_position(_pelvis,_rig.get_bone_pose_position(_pelvis)+parent.basis.inverse()*delta)
