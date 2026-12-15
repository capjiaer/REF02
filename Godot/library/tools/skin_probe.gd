extends SkeletonModifier3D
# Test-only skinning after the runtime pose and IK modifiers. Shared by
# the two flip directions and the crouched shoulder roll.
var verts:PackedVector3Array
var indices:PackedInt32Array
var weights:PackedFloat32Array
var binds:Array[Transform3D]
var bones:Array[int]
var poses:Array[Transform3D]
var host:CharacterBody3D
var high:=0.
var sampling:=false
var samples:=0
func bind(a):
    host=a
    var sk:Skeleton3D=a.skeleton
    var mesh:MeshInstance3D=sk.get_node("Skin/Body")
    var ar:=mesh.mesh.surface_get_arrays(0)
    verts=ar[Mesh.ARRAY_VERTEX]
    indices=ar[Mesh.ARRAY_BONES]
    weights=ar[Mesh.ARRAY_WEIGHTS]
    for i in mesh.skin.get_bind_count():
        binds.append(mesh.skin.get_bind_pose(i))
        bones.append(sk.find_bone(mesh.skin.get_bind_name(i)))
        poses.append(Transform3D.IDENTITY)
    sk.add_child(self)

func update_transforms():
    var sk:=get_skeleton()
    for i in poses.size():poses[i]=sk.global_transform*sk.get_bone_global_pose(bones[i])*binds[i]
    samples+=1

func vertex(i:int) -> Vector3:
    var p:=Vector3.ZERO
    for j in range(i*4,i*4+4):
        if weights[j]>0.:p+=(poses[indices[j]]*verts[i])*weights[j]
    return p
