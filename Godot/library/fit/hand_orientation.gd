extends SkeletonModifier3D
# TwoBoneIK3D places the wrist. Keep the orientation recorded for the palm,
# so elbow compensation cannot rotate the fingers into the surface.
var fit: SkeletonModifier3D

func _process_modification_with_delta(_delta: float) -> void:
    if not is_instance_valid(fit): return
    var sk := get_skeleton()
    for i in range(2):
        if fit.weights[i]<.0001: continue
        var index: int = fit.wrists[i]
        var pose := sk.get_bone_global_pose(index)
        pose.basis = fit.axes[i]
        sk.set_bone_global_pose(index,pose)
        fit.errors[i] = pose.origin.distance_to(fit.goals[i])*fit.factor
        fit.world_wrist[i] = sk.to_global(pose.origin)
