extends RefCounted
## Sprint_Exit plants on the right. Reflect the same take when the left
## foot leads, in the fitted rest frames (the two bone axes need not align).
## No edits to the shared AnimationLibrary or to the original R012.
var _rig:Skeleton3D
var _from:=PackedInt32Array()
var _pre:Array[Quaternion]=[]
var _post:Array[Quaternion]=[]
var _pose:Array[Quaternion]=[]
var _hips:=-1

func _bind(sk:Skeleton3D) -> void:
    _rig=sk
    _hips=sk.find_bone("pelvis")
    var count:=sk.get_bone_count()
    _pose.resize(count)
    _from.resize(count)
    _pre.resize(count)
    _post.resize(count)
    # Two reflections cancel their signs, so both factors are proper rotations.
    var flip:=Quaternion(1.,0.,0.,0.)
    var world:Array[Quaternion]=[]
    for i in count:world.append(sk.get_bone_global_rest(i).basis.get_rotation_quaternion())
    for i in count:
        var label:=sk.get_bone_name(i)
        var j:=i
        if label.ends_with("_l") or label.ends_with("_r"):
            j=sk.find_bone(label.left(-1)+("r" if label.ends_with("_l") else "l"))
            if j<0:j=i
        var p:=sk.get_bone_parent(i)
        var q:=sk.get_bone_parent(j)
        _from[i]=j
        _pre[i]=world[p].inverse()*flip*world[q] if p>=0 and q>=0 else flip
        _post[i]=world[j].inverse()*flip*world[i]

func apply(sk:Skeleton3D) -> void:
    if not is_instance_valid(_rig) or _rig!=sk:_bind(sk)
    for i in _from.size():_pose[i]=sk.get_bone_pose_rotation(i)
    for i in _from.size():
        sk.set_bone_pose_rotation(i,(_pre[i]*_pose[_from[i]]*_post[i]).normalized())
    var bind:=sk.get_bone_rest(_hips).origin
    sk.set_bone_pose_position(_hips,bind-_pre[_hips]*(sk.get_bone_pose_position(_hips)-bind))
