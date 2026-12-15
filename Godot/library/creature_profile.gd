extends Resource

# A family describes how an intent is realized. No controller has to know the
# animation author's naming scheme, or the bone layout of a different family.
@export var key: StringName
@export var label: String
@export var rig: PackedScene
@export var motions: AnimationLibrary
@export var flow: AnimationLibrary
@export var skin: PackedScene
@export var actions: Dictionary
@export var sockets: Dictionary
@export var height := 1.68
@export var radius := 0.255
@export var camera_height := 1.04
@export var walk_speed := 1.34
@export var run_speed := 4.35
@export var ground_offset := 0.0

func supports(intent: StringName) -> bool:
    return actions.has(intent) and motions.has_animation(actions[intent])

func resolve(intent: StringName) -> StringName:
    if supports(intent): return actions[intent]
    return &""

func new_model(with_skin := true) -> Node3D:
    var model := Node3D.new()
    model.name = "Model"
    var skeleton := rig.instantiate() as Skeleton3D
    model.add_child(skeleton)
    skeleton.reset_bone_poses()
    if with_skin:
        var surface := skin.instantiate()
        skeleton.add_child(surface)
        for mesh in surface.get_children():
            if mesh is MeshInstance3D: mesh.skeleton = NodePath("../..")
    for key_name in sockets:
        var parent_index := skeleton.find_bone(sockets[key_name])
        if parent_index<0:
            push_error("Unknown socket parent "+str(sockets[key_name]))
            continue
        var socket := BoneAttachment3D.new()
        socket.name = key_name
        skeleton.add_child(socket)
        socket.bone_idx = parent_index
        # A BoneAttachment inherits the bone's exact transform. Offsets belong
        # to the child mount and are measured in the skeleton's rest frame.
        var mount := Node3D.new()
        mount.name = "Mount"
        socket.add_child(mount)
        if key_name in [&"WingLeftSocket", &"WingRightSocket"]:
            var sign_x := 1.0 if key_name == &"WingLeftSocket" else -1.0
            var rest := skeleton.get_bone_global_rest(parent_index)
            mount.position = rest.basis.inverse() * Vector3(sign_x * .104, .028, -.084)
    var animator := AnimationPlayer.new()
    animator.name = "AnimationPlayer"
    model.add_child(animator)
    animator.add_animation_library(&"",motions)
    if flow:animator.add_animation_library(&"flow",flow)
    animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
    return model
