extends RefCounted
## A wing has a broad membrane with several fingers. Deform a few hull
## points from the actual skin, then fold the shoulder only as far as needed.
## This leaves the donor's wrist, fingers and membrane motion intact.
var _bone := -1
var _ids := PackedInt32Array()
var _weights := PackedFloat32Array()
var _origins := PackedVector3Array()
var _ends := PackedInt32Array()
var _points := PackedVector3Array()
var _bones := PackedInt32Array()
var _transforms: Array[Transform3D]=[]
var _correction := Quaternion.IDENTITY
var _span := 0.
var _reach := 0.
const APPROACH := .16

func _init(sk: Skeleton3D,part: Dictionary) -> void:
    _bone=sk.find_bone(part.root)
    var root:=sk.get_bone_global_rest(_bone).origin
    for sample in part.samples:
        var bind:=Vector3(sample[0],sample[1],sample[2])
        _span=maxf(_span,bind.distance_to(root))
        for entry in sample[3]:
            var joint:=sk.find_bone(entry[0])
            if not _bones.has(joint):
                _bones.append(joint)
            _ids.append(_bones.find(joint))
            _origins.append(sk.get_bone_global_rest(joint).affine_inverse()*bind)
            _weights.append(entry[1])
        _ends.append(_ids.size())
    _points.resize(_ends.size())
    _transforms.resize(_bones.size())

func reset() -> void:
    _correction=Quaternion.IDENTITY

func _skin(sk: Skeleton3D,root: Vector3) -> void:
    var space:=sk.global_transform
    for i in _bones.size():
        _transforms[i]=space*sk.get_bone_global_pose(_bones[i])
    var cursor:=0
    _reach=0.
    for i in _ends.size():
        var tip:=Vector3.ZERO
        while cursor<_ends[i]:
            tip+=(_transforms[_ids[cursor]]*_origins[cursor])*_weights[cursor]
            cursor+=1
        _points[i]=tip-root
        _reach=maxf(_reach,_points[i].length())

func _fold(box: AABB,base: Vector3) -> void:
    var rel:=base-box.get_center()
    var gap:=rel.abs()-box.size*.5
    var axis:=0 if gap.x>gap.z else 2
    # A shoulder passing below an edge must keep solving against the
    # underside until the last wing tip is clear of that edge.
    var ceiling:=rel.y<0. and gap.y>.01
    if ceiling or gap.y>gap[axis]:axis=1
    if gap[axis]<.01:
        return
    var towards:=Vector3.ZERO
    towards[axis]=-signf(rel[axis])
    var room:=maxf(.01,gap[axis]-.024)
    var shape:=box.grow(.024)
    if ceiling:
        if room>=_reach:return
        # Horizontal extent of the skinned wing at the clearance plane.
        # Ease into the fold while outside that envelope, in either direction.
        var edge:=Vector2(maxf(gap.x,0.),maxf(gap.z,0.)).length()
        var extent:=sqrt(maxf(0.,_reach*_reach-room*room))
        room=lerpf(room,_reach,smoothstep(extent,extent+APPROACH,edge))
    for attempt in 4:
        var worst:=.0001
        var contact:=Vector3.ZERO
        for point in _points:
            var tip:=_correction*point
            var depth:=towards.dot(tip)-room
            if depth>worst and (ceiling or shape.intersects_segment(base,base+tip)!=null):
                worst=depth
                contact=tip
        if contact.is_zero_approx():
            break
        var turn:=towards.cross(contact).normalized()
        if turn.is_zero_approx():
            turn=towards.cross(Vector3.RIGHT if axis==1 else Vector3.DOWN)
        var arc:=acos(clampf(room/contact.length(),0.,1.))-towards.angle_to(contact)
        _correction=(Quaternion(turn,arc)*_correction).normalized()

func apply(sk: Skeleton3D,panels: Dictionary,dt: float,active: bool) -> void:
    if _correction!=Quaternion.IDENTITY:
        _correction=_correction.slerp(Quaternion.IDENTITY,1.-exp(-21.*dt)).normalized()
        if _correction.get_angle()<.001:
            reset()
    var space:=sk.global_transform
    var base:=space*sk.get_bone_global_pose(_bone).origin
    var ready:=false
    if active:
        var margin:=_span*space.basis.x.length()+APPROACH
        for panel in panels:
            var box: AABB=panels[panel]
            if not box.grow(margin).has_point(base):
                continue
            if not ready:
                _skin(sk,base)
                ready=true
            _fold(box,base)
    if _correction==Quaternion.IDENTITY:
        return
    var parent:=space.basis*sk.get_bone_global_pose(sk.get_bone_parent(_bone)).basis
    var turn:=(parent.inverse()*Basis(_correction)*parent).get_rotation_quaternion()
    sk.set_bone_pose_rotation(_bone,(turn*sk.get_bone_pose_rotation(_bone)).normalized())
