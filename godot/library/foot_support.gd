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
var regions:=PackedByteArray()
enum Zone { OTHER, HIP, ARM, HEAD }
var per_foot:=Vector2(INF,INF)
var _leg_bones := 0
var _foot_pose:Array[Projection]=[]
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
    regions.clear()
    var inverse := {}
    for entry in points:
        var bind := Vector3(entry[0],entry[1],entry[2])
        _side.append(int(bind.x<0.))
        var key:String=entry[3][0][0].get_slice("_",0)
        var zone:=Zone.OTHER
        if key in ["pelvis","spine","thigh"]:zone=Zone.HIP
        elif key=="head":zone=Zone.HEAD
        elif key in ["hand","upperarm","lowerarm","index","pinky","middle","ring","thumb"]:zone=Zone.ARM
        regions.append(zone)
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
    _foot_pose.resize(_leg_bones)

# Only the portion of each articulated sole that crosses the tread needs
# support. Keep the trailing heel free to remain on the previous step.
func step_lift(tread:AABB,lead:float) -> Vector2:
    var pose:=_sk.global_transform
    for i in _leg_bones:
        _foot_pose[i]=Projection(pose*_sk.get_bone_global_pose(_joints[i]))
    var lift:=Vector2.ZERO
    var cursor:=0
    var lo:=tread.position
    var hi:=tread.end
    for sample in _feet:
        var vertex:=Vector4.ZERO
        var leg:=_side[sample]
        while cursor<_ends[sample]:
            vertex+=_foot_pose[_indices[cursor]]*_points[cursor]
            cursor+=1
        var height:=hi.y+.003-vertex.y
        if height<=lift[leg]:continue
        # Skin vertices at the heel also carry a small calf influence.
        height+=minf(.006,.035*height)
        var distance:=maxf(maxf(lo.x-vertex.x,vertex.x-hi.x),maxf(lo.z-vertex.z,vertex.z-hi.z))
        lift[leg]=maxf(lift[leg],height*(1.-smoothstep(.054*ratio,lead,distance)))
    return lift

# Transform the blended support samples into a crossed block's local
# coordinates. A trailing foot below the lip may remain behind the wall.
func top_lift(inverse:Transform3D,half:Vector3,head:Vector3,radius:float) -> float:
    var pose:=inverse*_sk.global_transform
    var result:=0.
    var skull:=pose*head
    if absf(skull.x)<half.x+radius and absf(skull.z)<half.z+radius:
        result=maxf(result,half.y+radius+.007-skull.y)
    var joints:Array[Projection]=[]
    for joint in _joints:joints.append(Projection(pose*_sk.get_bone_global_pose(joint)))
    var cursor:=0
    for end in _ends:
        var p:=Vector4.ZERO
        while cursor<end:
            p+=joints[_indices[cursor]]*_points[cursor]
            cursor+=1
        var need:=half.y+.008-p.y
        if need<=result:continue
        var dist:=maxf(absf(p.x)-half.x,absf(p.z)-half.z)
        result=maxf(result,need*(1.-smoothstep(.025*ratio,.15*ratio,dist)))
    return result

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

func clear_edge(normal:Vector3,edge:Vector3,pad:=.010,up:=Vector3.UP,lead:=0.) -> float:
    return _edge_offset(normal,edge,pad,up,false,lead)

func clear_panel(n:Vector3,top:Vector3,span:float,depth:float) -> float:
    return _edge_offset(n,top,.016*ratio,Vector3.UP,false,0.,span,depth)

func _edge_offset(normal:Vector3,edge:Vector3,pad:float,up:Vector3,lift:bool,lead:=0.,span:=INF,depth:=INF) -> float:
    # Check blended palms and fingertips below the lip. A hand already on
    # top of the wall must be allowed to cross the near face.
    var pose:=_sk.global_transform
    var root:=pose.origin-edge
    var dn:=root.dot(normal)
    var side:=PackedVector4Array()
    side.resize(_joints.size())
    var finite:=is_finite(span)
    var cross:=normal.cross(up)
    var rows:=PackedVector4Array()
    if finite:rows.resize(_joints.size())
    for i in _joints.size():
        var tr:=pose.basis*_sk.get_bone_global_pose(_joints[i]).basis
        var p:=pose.basis*_sk.get_bone_global_pose(_joints[i]).origin
        side[i]=Vector4(normal.dot(tr.x),normal.dot(tr.y),normal.dot(tr.z),normal.dot(p))
        if finite:rows[i]=Vector4(cross.dot(tr.x),cross.dot(tr.y),cross.dot(tr.z),cross.dot(p))
        _rows[i]=Vector4(tr.x.dot(up),tr.y.dot(up),tr.z.dot(up),p.dot(up))
    var cursor:=0
    var result:=0.
    for end in _ends:
        var y:=root.dot(up)
        var distance:=dn
        var first:=cursor
        while cursor<end:
            var joint:=_indices[cursor]
            y+=_points[cursor].dot(_rows[joint])
            distance+=_points[cursor].dot(side[joint])
            cursor+=1
        if finite:
            if y>pad or y < -depth-pad or distance>=pad:continue
            var lateral:=cross.dot(root)
            for k in range(first,end):lateral+=_points[k].dot(rows[_indices[k]])
            if absf(lateral)>span+pad:continue
        if lift:
            if y<pad and distance<.075*ratio:
                var coverage:=1.-smoothstep(.009*ratio,.075*ratio,distance)
                var approach:=smoothstep(-.12*ratio,-.053*ratio,y)
                # Prefer a small step away from the vertical face while
                # there is almost no overlap. Once the hand passes the
                # rim, carry its full weight on the sloping plane.
                var near:=.018*ratio+maxf(0.,-distance)
                result=maxf(result,coverage*minf(near,approach*(pad-y)/up.y))
        elif y<pad+.002:result=maxf(result,pad-distance)
        elif lead>0. and distance<pad:
            # During descent ease away before the first face sample
            # crosses the lip. Do not anticipate a planted hand.
            result=maxf(result,(pad-distance)*(1.-smoothstep(pad,pad+lead,y)))
    return result

func apply(model: Node3D, plane: float, dt: float, full: bool, transfer:=false) -> void:
    var need := maxf(0.0,plane+0.002-lowest(full)*ratio) if is_finite(plane) else 0.0
    # The crouched entry changes support from two bent knees to one toe.
    # Give the blended foot the range it needs, then release that correction
    # quickly as the original transfer arrives at its own support height.
    _lift=maxf(minf(.18 if transfer else .105,need),_lift-dt*(2.6 if transfer else .74))
    model.position.y = _lift


# Resolve support against the actual grade normal. A fixed Y adjustment
# cannot distinguish the uphill toe from the downhill heel.
func fit_grade(a:CharacterBody3D,dt:float) -> void:
    if a._pose!=a.HEIGHT or a.practice.active:return
    if a.surfaces.active:
        var terrain=a.surfaces.terrain
        if terrain.graded_mount():
            # Only lift points actually over the rim. The hanging foot is
            # still allowed below the supporting hand until it crosses.
            var extra:=_edge_offset(terrain.normal,terrain.top,.006,terrain.top_up,true)
            a._model.position.y+=minf(extra,.18*ratio)
        return
    if a._action!=&"" and (not a._flight or not a._flight.terrain.grade.active):return
    var hit:Dictionary=a.perception.ray(a.position+Vector3.UP*.08,a.position-Vector3.UP*.43*ratio)
    if hit.is_empty() or hit.normal.y>=.9999 or hit.normal.y<.91:return
    var n:Vector3=hit.normal
    var axis:=_sk.global_basis.transposed()*n
    lowest(false,axis,true)
    var distance:float=(_sk.global_position-hit.position).dot(n)
    var need:Vector2=((Vector2.ONE*(.005-distance)-per_foot)/n.y).max(Vector2.ZERO)
    if need.x>=.001 or need.y>=.001:
        a.ref_links.plant.clear_tread(a,need.min(Vector2.ONE*.22*ratio),dt)
    var gap:=distance+lowest(a._flight!=null,axis)
    a._model.position.y+=clampf((.004-gap)/n.y,0.,.18*ratio)

func reset_pose(model: Node3D) -> void:
    _lift = 0.0
    model.position = Vector3.ZERO
