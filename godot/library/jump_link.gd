extends RefCounted
## An optional pose link inside the existing jump, following REF02 jump_flip.gd.
## All animation times are sampled on the 60 Hz donor. The controller alone
## integrates gravity. A refusal never queues a fresh grounded flip.
const Ground = preload("res://library/ground_patch.gd")
const MIN_AIR:=.39
const MAX_RATE:=1.82
var armed:=false
var active:=false
var pending:=0
var clip:=&""
var horizontal:=Vector3.ZERO
var heading:=Vector3.FORWARD
var landing:=Vector3.ZERO
var elapsed:=0.
var length:=0.
var first:=0.
var strike:=0.
var start_pitch:=0.
var reason:=""
var message_time:=0.
var _arc:=PackedVector3Array()
var _last_lift:=0.

func clear() -> void:
    armed=false
    active=false
    clip=&""
    pending=0
    elapsed=0.
    length=0.
    message_time=0.
    reason=""
    _last_lift=0.
    _arc.clear()

func request(code:int) -> bool:
    if (not armed and not active) or code not in [KEY_Q,KEY_E]:
        return false
    if armed and not pending:
        pending=code
    return true

func _refuse(label:String) -> bool:
    reason=label
    message_time=.68
    return false

func _predict(a:CharacterBody3D,dt:float,gravity:float,scale:float) -> bool:
    var from:=a.global_transform
    var vertical:=a.velocity.y
    var contact:=KinematicCollision3D.new()
    _arc.clear()
    _arc.append(from.origin)
    for tick in range(1,ceili(1.35/dt)+1):
        vertical-=gravity*dt
        var delta:Vector3=(horizontal+Vector3.UP*vertical)*dt
        if a.test_move(from,delta,contact,a.safe_margin):
            if vertical>=0. or contact.get_normal().y<Ground.MIN_UP or not Ground.safe_surface(contact.get_collider()):
                return _refuse("翻转路径受阻，继续普通跳跃")
            landing=from.origin+contact.get_travel()
            if not Ground.supported(a,landing,heading,scale):
                return _refuse("支撑面太窄，继续普通跳跃")
            length=tick*dt
            _arc.append(landing)
            return true
        from.origin+=delta
        _arc.append(from.origin)
    return _refuse("落差过大，继续普通跳跃")

func _room(a:CharacterBody3D,scale:float) -> bool:
    var query:=PhysicsShapeQueryParameters3D.new()
    var box:=BoxShape3D.new()
    var basis:=Basis(Vector3.UP,atan2(heading.x,heading.z))
    query.shape=box
    query.collision_mask=a.collision_mask
    query.exclude=[a.get_rid()]
    var state:=a.get_world_3d().direct_space_state
    # Sweep the volumes between neighbouring samples as well as the capsule.
    # Leave the contact plane itself out of the clearance query.
    var stride:=maxi(1,(_arc.size()-1)/16)
    var first_point:=0
    while first_point<_arc.size()-1:
        var last:=mini(_arc.size()-1,first_point+stride)
        var local:=basis.inverse()*(_arc[last]-_arc[first_point])
        var low:=maxf(landing.y+.038,minf(_arc[first_point].y,_arc[last].y)-.40*scale)
        var high:=maxf(_arc[first_point].y,_arc[last].y)+1.90*scale
        if high<=low:
            return false
        box.size=Vector3(1.65*scale+absf(local.x),high-low,2.42*scale+absf(local.z))
        var centre:=(_arc[first_point]+_arc[last])*.5-heading*.15
        centre.y=(low+high)*.5
        query.transform=Transform3D(basis,centre)
        if not state.intersect_shape(query,1).is_empty():
            return false
        first_point=last
    return true

func _pitch(sk:Skeleton3D) -> float:
    var delta:=sk.get_bone_global_pose(sk.find_bone(&"head")).origin-sk.get_bone_global_pose(sk.find_bone(&"pelvis")).origin
    return atan2(delta.z,delta.y)

func try_link(a,dt:float) -> bool:
    var reverse:=pending==KEY_E
    pending=0
    var name:=&"backflip" if reverse else (&"ref_061" if a._left_leads() else &"ref_061_r")
    if a.choices.selected.air=="company":
        name=(&"ref_044" if a._left_leads() else &"ref_044_r") if reverse else (&"ref_043" if a._left_leads() else &"ref_043_r")
    if not a._anim.has_animation(name):
        return false
    var take:Animation=a._anim.get_animation(name)
    var marks:Array=take.get_meta("markers",[])
    if marks.size()<2 or a.velocity.y<-.25:
        return _refuse("起跳后早点按，继续普通落地")
    horizontal=Vector3(a.velocity.x,0.,a.velocity.z)
    heading=a._model.global_basis.z.slide(Vector3.UP).normalized()
    if not _predict(a,dt,a.jump_gravity(),a.body_scale):
        return false
    # The scissor reaches its foot support just after its nominal contact.
    first=float(marks[0][1])/60.
    strike=(float(marks[1][1])+(3. if name.begins_with("ref_061") else 0.))/60.
    var blend:=.137
    if a.choices.chained and name.begins_with("ref_"):
        var family:=&"BackFlip" if reverse else (&"FrontFlipB" if name.begins_with("ref_061") else &"FrontFlip")
        var rule:Dictionary=a.ref_links.RULES.air_flips[family]
        var fps:float=a.ref_links.RULES.fps
        var impact:=float(rule.get("strike",1+roundi(float(marks[1][1])*fps/60.)))
        var entry:=0
        for k in range(int(rule.entry),int(rule.latest)+1):
            var nominal:float=(impact-k)/fps
            if length+.00001>=maxf(rule.min_seconds,nominal/rule.max_speedup):
                entry=k
                break
        if entry==0:return _refuse("起跳后早点按，继续普通落地")
        first=(entry-1.)/fps
        strike=(impact-1.)/fps
        blend=rule.blend
    elif length+1e-5<maxf(MIN_AIR,(strike-first)/MAX_RATE):
        return _refuse("起跳后早点按，继续普通落地")
    if not _room(a,a.body_scale):
        return _refuse("伸展空间不足，继续普通跳跃")
    reason=""
    elapsed=0.
    active=true
    armed=false
    clip=name
    start_pitch=_pitch(a._anim.get_parent())
    a._bridge.capture(a._anim,minf(blend,length*.27),false)
    a._play(clip,"空中后翻" if reverse else ("团身前翻" if name.begins_with("ref_043") else "剪式前翻"),0.)
    return true

func airborne(a,dt:float) -> bool:
    message_time=maxf(0.,message_time-dt)
    if active:
        elapsed+=dt
    elif armed and pending:
        try_link(a,dt)
    if not active:
        if armed:
            a.hint=reason if message_time>0. else ("Q  前翻     E  后翻" if a.velocity.y>1.0 else "")
        return false
    var phase:=clampf(elapsed/length,0.,1.)
    a._anim.seek(lerpf(first,strike,phase),false)
    a._clip_tick=0.
    return true

func align_pose(a,dt:float) -> void:
    if not active:
        return
    var sk:=a._anim.get_parent() as Skeleton3D
    var hip:=sk.find_bone(&"pelvis")
    var transform:=sk.get_bone_global_pose(hip)
    var u:=clampf(elapsed/length,0.,1.)
    var phase:=u-.19*sin(TAU*u)/TAU
    var finish:float=-TAU+1.50 if clip==&"backflip" or clip.begins_with("ref_044") else TAU+.13
    var correction:=angle_difference(_pitch(sk),lerpf(start_pitch,finish,phase))
    transform.basis=transform.basis.rotated(Vector3.RIGHT,correction)
    # Match the turning pelvis to the smaller arc of an ordinary jump.
    # Only correct the mesh. The body retains its unmodified momentum.
    transform.origin.y=maxf(transform.origin.y,(.74+.05*sin(PI*u))*a.body_scale/a.fit.ratio*smoothstep(0.,.19,u)*(1.-smoothstep(.70,1.,u)))
    sk.set_bone_global_pose(hip,transform)
    var head:=sk.get_bone_global_pose(sk.find_bone(&"head")).origin
    var low:=minf(a._sole.lowest(true),head.y-.17*a.body_scale/a.fit.ratio)
    for horn in [&"horn_tip_l",&"horn_tip_r"]:
        var id:=sk.find_bone(horn)
        if id>=0:
            low=minf(low,sk.get_bone_global_pose(id).origin.y-.012)
    var needed:=maxf(0.,(landing.y-a.global_position.y+.007)/a.fit.ratio-low)
    _last_lift=maxf(needed,_last_lift-1.6*dt)
    if _last_lift>0.:
        transform.origin.y+=_last_lift
        sk.set_bone_global_pose(hip,transform)

func land(a) -> void:
    if active:
        a._bridge.capture(a._anim,.16,false)
    clear()
