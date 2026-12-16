extends RefCounted
## Apply a skeleton-space correction without writing the local scale or
## length. The motion bank overwrites rotations and pelvis translation,
## but has no scale tracks to undo rounding errors in a whole transform.
static func rotate_joint(sk:Skeleton3D,bone:int,target:Basis) -> void:
    var parent:=sk.get_bone_parent(bone)
    if parent>=0:target=sk.get_bone_global_pose(parent).basis.inverse()*target
    sk.set_bone_pose_rotation(bone,target.get_rotation_quaternion().normalized())

static func move_pelvis(sk:Skeleton3D,bone:int,target:Vector3) -> void:
    var parent:=sk.get_bone_parent(bone)
    if parent>=0:target=sk.get_bone_global_pose(parent).affine_inverse()*target
    sk.set_bone_pose_position(bone,target)
