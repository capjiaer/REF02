extends RefCounted
## Blend-space contacts. A linear blend of two grounded clips can put the
## metatarsals inside the floor. Evaluate only the Y row of their actual skin.
var _sk: Skeleton3D
var _joints := PackedInt32Array()
var _rows := PackedVector4Array()
var _indices := PackedInt32Array()
var _points := PackedVector4Array()
var _ends := PackedInt32Array()
var _feet := 0
var _side:=PackedByteArray()
var per_foot:=Vector2(INF,INF)
var _leg_bones := 0
var _lift := 0.0
var ratio:=1.

func bind_to(player: AnimationPlayer) -> void:
    _sk = player.get_parent() as Skeleton3D
    var bank: Dictionary = player.get_animation_library(&"").get_meta("support")
    _feet = int(bank.foot_count)
    var points: Array = bank.points
    _joints.clear()
    _indices.clear()
    _points.clear()
    _ends.clear()
    _side.clear()
    var inverse := {}
    for entry in points:
        var bind := Vector3(entry[0],entry[1],entry[2])
        _side.append(int(bind.x<0.))
        for pair in entry[3]:
            var joint := _sk.find_bone(pair[0])
            if not inverse.has(joint):
                inverse[joint] = _sk.get_bone_global_rest(joint).affine_inverse()
                _joints.append(joint)
            var point: Vector3 = inverse[joint] * bind
            _points.append(Vector4(point.x,point.y,point.z,1.0)*float(pair[1]))
            _indices.append(_joints.find(joint))
        _ends.append(_indices.size())
        if _ends.size() == _feet:
            _leg_bones = _joints.size()
    _rows.resize(_joints.size())

func lowest(full: bool, axis:=Vector3.UP,split:=false) -> float:
    if split:per_foot=Vector2(INF,INF)
    for i in (_joints.size() if full else _leg_bones):
        var tr := _sk.get_bone_global_pose(_joints[i])
        _rows[i] = Vector4(tr.basis.x.dot(axis),tr.basis.y.dot(axis),tr.basis.z.dot(axis),tr.origin.dot(axis))
    var cursor := 0
    var result := INF
    for sample in (_ends.size() if full else _feet):
        var end := _ends[sample]
        var y := 0.0
        while cursor < end:
            y += _points[cursor].dot(_rows[_indices[cursor]])
            cursor += 1
        if split and sample<_feet:
            var leg:=_side[sample]
            per_foot[leg]=minf(per_foot[leg],y)
        result = minf(y,result)
    return result

func clear_edge(normal:Vector3,edge:Vector3) -> float:
    # Check blended palms and fingertips below the lip. A hand already on
    # top of the wall must be allowed to cross the near face.
    var pose:=_sk.global_transform
    var root:=pose.origin-edge
    var dn:=root.dot(normal)
    var side:=PackedVector4Array()
    side.resize(_joints.size())
    for i in _joints.size():
        var tr:=pose.basis*_sk.get_bone_global_pose(_joints[i]).basis
        var p:=pose.basis*_sk.get_bone_global_pose(_joints[i]).origin
        side[i]=Vector4(normal.dot(tr.x),normal.dot(tr.y),normal.dot(tr.z),normal.dot(p))
        _rows[i]=Vector4(tr.x.y,tr.y.y,tr.z.y,p.y)
    var cursor:=0
    var result:=0.
    for end in _ends:
        var y:=root.y
        var distance:=dn
        while cursor<end:
            var joint:=_indices[cursor]
            y+=_points[cursor].dot(_rows[joint])
            distance+=_points[cursor].dot(side[joint])
            cursor+=1
        if y<.012:result=maxf(result,.010-distance)
    return result

func apply(model: Node3D, plane: float, dt: float, full: bool, transfer:=false) -> void:
    var need := maxf(0.0,plane+0.002-lowest(full)*ratio) if is_finite(plane) else 0.0
    # The crouched entry changes support from two bent knees to one toe.
    # Give the blended foot the range it needs, then release that correction
    # quickly as the original transfer arrives at its own support height.
    _lift=maxf(minf(.18 if transfer else .105,need),_lift-dt*(2.6 if transfer else .74))
    model.position.y = _lift

func reset_pose(model: Node3D) -> void:
    _lift = 0.0
    model.position = Vector3.ZERO
