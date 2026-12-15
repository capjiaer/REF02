extends RefCounted
## Project the animated chain outside finite wall panels after blending,
## before history capture. All vectors are world-space, in metres.
## Only rotate bones. The authored twist, joint lengths and mesh are kept.
const PASSES := 14
const EPSILON := .00018
const BEND_COS := .57
const RESPONSE := 16.7
var _sk: Skeleton3D
var _ids := PackedInt32Array()
var _local := PackedVector3Array()
var _length := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _raw := PackedVector3Array()
var _chain := PackedVector3Array()
var _bases: Array[Basis]=[]
var _extent := 0.
var _relax := false
var _forward := Vector3.ZERO

func bind_to(player: AnimationPlayer) -> void:
    _sk=player.get_parent() as Skeleton3D
    _ids.clear()
    _local.clear()
    _length.clear()
    _radius.clear()
    _extent=0.
    _relax=false
    var data: Dictionary=player.get_animation_library(&"").get_meta("support")
    for part in data.get("tail",[]):
        var idx:=_sk.find_bone(part.name)
        var vector:=Vector3(part.vector[0],part.vector[1],part.vector[2])
        _ids.append(idx)
        _local.append(_sk.get_bone_global_rest(idx).basis.inverse()*vector)
        _radius.append(part.radius+.006)
        _length.append(vector.length())
        _extent+=vector.length()
    _chain.resize(_ids.size())
    _raw.resize(_ids.size())
    _bases.resize(_ids.size())

func reset() -> void:
    _relax=false

func _load(space: Transform3D,dt: float) -> void:
    _forward=space.basis.z.normalized()
    var recovering:=_relax
    _relax=false
    var t:=1.-exp(-RESPONSE*dt)
    for i in _ids.size():
        _bases[i]=space.basis*_sk.get_bone_global_pose(_ids[i]).basis
        _raw[i]=_bases[i]*_local[i]
        if recovering and _raw[i].distance_squared_to(_chain[i])>.000004:
            _chain[i]=_chain[i].lerp(_raw[i],t).normalized()*_length[i]
            _relax=true
        else:
            _chain[i]=_raw[i]

func _project(towards: Vector3,room: float,ground: bool) -> bool:
    var sum:=0.
    var worst:=EPSILON
    var last:=-1
    for i in _chain.size():
        sum+=towards.dot(_chain[i])
        var radius:=_radius[i]
        if ground:
            radius=minf(radius,.135-.011*i)
        var depth:=sum+radius-room
        if depth>worst:
            worst=depth
            last=i
    if last<0:
        return false
    # Distribute the contact correction over the joints up to this point.
    # For a fixed-length bone, only the tangent component can move its end.
    var compliance:=0.
    for i in last+1:
        var c:=_chain[i].dot(towards)/_length[i]
        compliance+=_length[i]*(1.-c*c)
    var amount:=1.07*worst/maxf(compliance,.001)
    for i in last+1:
        var dir:=_chain[i]/_length[i]
        var grad:=towards-dir*dir.dot(towards)
        _chain[i]=(dir-grad*amount).normalized()*_length[i]
    return true

func _limit_bend() -> bool:
    var changed:=false
    for i in range(1,_ids.size()):
        var a:=_chain[i-1]/_length[i-1]
        var b:=_chain[i]/_length[i]
        if a.dot(b)<BEND_COS:
            # A slightly smaller restoring angle avoids chatter at the limit.
            var half:=(a+b).normalized()*.9063078
            var diff:=(a-b).normalized()*.4226183
            _chain[i-1]=(half+diff)*_length[i-1]
            _chain[i]=(half-diff)*_length[i]
            changed=true
    return changed

func _avoid_legs() -> bool:
    # During a pivot keep the chain aft of the pelvis. The body rotates
    # faster than the release of wall contact, especially near the heels.
    if _raw[0].dot(_forward)>-.109:
        return false
    return _project(_forward,0.,false)

func _solve(base: Vector3,box: AABB) -> void:
    var rel:=base-box.get_center()
    var space:=rel.abs()-box.size*.5
    var axis:=0 if space.x>space.z else 2
    var gap:=space[axis]
    if gap<.01 or gap>_extent+.18:
        return
    var p:=base
    var touching:=false
    for i in _chain.size():
        var q:=p+_chain[i]
        if box.grow(_radius[i]).intersects_segment(p,q)!=null:
            touching=true
            break
        p=q
    if not touching and not _relax:
        return
    var normal:=Vector3.ZERO
    normal[axis]=-signf(rel[axis])
    for pass_index in PASSES:
        var changed:=_avoid_legs()
        if touching:
            changed=_project(normal,gap,false) or changed
        changed=_project(Vector3.DOWN,base.y,true) or changed
        changed=_limit_bend() or changed
        if not changed:
            break
        _relax=true

func apply(panels: Dictionary,dt: float,active: bool,floor_y:=-INF) -> void:
    if _ids.is_empty() or (not active and not _relax and not is_finite(floor_y)):
        return
    var space:=_sk.global_transform
    var base:=space*_sk.get_bone_global_pose(_ids[0]).origin
    var ready:=false
    if active:
        for panel in panels:
            var box: AABB=panels[panel]
            if not box.grow(_extent+.18).has_point(base):
                continue
            if not ready:
                _load(space,dt)
                ready=true
            _solve(base,box)
    if not ready and (_relax or is_finite(floor_y)):
        _load(space,dt)
    # A shortened airborne link can bring the distal tail below the known
    # landing plane. Project the current pose only, without delaying the
    # subsequent airborne rotation or lifting the controller.
    var grounded:=false
    if is_finite(floor_y):
        for pass_index in PASSES:
            if not _project(Vector3.DOWN,base.y-floor_y-.009,true):
                break
            _limit_bend()
            grounded=true
    if not _relax and not grounded:
        return
    var parent:=space.basis*_sk.get_bone_global_pose(_sk.get_bone_parent(_ids[0])).basis
    for i in _chain.size():
        var arc:=Quaternion(_raw[i].normalized(),_chain[i].normalized())
        var basis:=Basis(arc)*_bases[i]
        _sk.set_bone_pose_rotation(_ids[i],(parent.inverse()*basis).get_rotation_quaternion())
        parent=basis
