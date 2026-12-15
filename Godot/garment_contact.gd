extends RefCounted
# Collision proxies for independent spring-bone attachments. These are not world physics
# bodies and do not add any joints to the 65-bone character skeleton.
static func bind_to(rig: Skeleton3D) -> Array[Node3D]:
    var sampler := SpringBoneSimulator3D.new()
    sampler.name = "AttachmentCollisions"
    rig.add_child(sampler)
    var result: Array[Node3D] = []
    var torso := [
        [&"pelvis",&"spine_01",.113],
        [&"spine_01",&"spine_02",.096],
        [&"spine_02",&"spine_03",.110],
        [&"spine_03",&"neck_01",.128],
        [&"neck_01",&"Head",.053]
    ]
    for side in ["l","r"]:
        for row in [["upperarm","lowerarm",.046],["lowerarm","hand",.039],
                ["hand","middle_01",.038],["thigh","calf",.086],
                ["calf","foot",.057],["foot","ball",.046]]:
            torso.append([StringName(row[0]+"_"+side),StringName(row[1]+"_"+side),row[2]])
    var debug_mat := StandardMaterial3D.new()
    debug_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    debug_mat.albedo_color = Color(0.01,.67,.82,.41)
    debug_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    debug_mat.no_depth_test = true
    for row in torso:
        var bone := rig.find_bone(row[0])
        var endpoint := rig.find_bone(row[1])
        var local := rig.get_bone_global_rest(bone).affine_inverse()*rig.get_bone_global_rest(endpoint).origin
        var cap := SpringBoneCollisionCapsule3D.new()
        cap.name = "Fit_" + str(row[0])
        sampler.add_child(cap)
        cap.set_bone(bone)
        cap.set_radius(row[2])
        cap.set_height(local.length()+row[2]*1.22)
        cap.set_position_offset(local*.5)
        cap.set_rotation_offset(Quaternion(Vector3.UP,local.normalized()))
        var mesh := CapsuleMesh.new()
        mesh.radius = cap.radius
        mesh.height = cap.height
        mesh.radial_segments = 14
        mesh.rings = 5
        var ghost := MeshInstance3D.new()
        ghost.mesh = mesh
        ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        ghost.material_override = debug_mat
        cap.add_child(ghost)
        cap.visible = false
        result.append(cap)
    return result
