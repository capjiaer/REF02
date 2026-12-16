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
var _desired:=Vector3.ZERO
var _accel:=0.
var _reach:=0.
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
var _support:Dictionary={}
var _clearance:=preload("res://library/links/air_clearance.gd").new()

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
    _support={}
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

func next_velocity(a:CharacterBody3D,at:Vector3,velocity:Vector3,dt:float) -> Vector3:
    return a._route.air_velocity(at,velocity,_desired,_accel,dt,_reach)

func _predict(a:CharacterBody3D,dt:float,gravity:float,scale:float) -> bool:
    var from:=a.global_transform
    var velocity:=a.velocity
    var contact:=KinematicCollision3D.new()
    _arc.clear()
    _arc.append(from.origin)
    for tick in range(1,ceili(1.35/dt)+1):
        var horizontal:=next_velocity(a,from.origin,velocity,dt)
        velocity=horizontal+Vector3.UP*(velocity.y-gravity*dt)
        var delta:=velocity*dt
        if a.perception.test(from,delta,contact):
            if velocity.y>=0. or contact.get_normal().y<cos(a.floor_max_angle) or not Ground.safe_surface(contact.get_collider()):
                return _refuse("翻转路径受阻，继续普通跳跃")
            landing=from.origin+contact.get_travel()
            # move_and_slide uses the rest of the landing tick on the
            # contact plane. At a lip this can place the sole on top.
            var rest:=contact.get_remainder().slide(contact.get_normal())
            if not rest.is_zero_approx():
                var seated:=from
                seated.origin=landing
                if not a.perception.test(seated,rest):landing+=rest
            _support=Ground.moving_landing(a,landing,heading,horizontal,scale)
            if _support.is_empty():
                return _refuse("支撑面太窄，继续普通跳跃")
            length=tick*dt
            _arc.append(landing)
            return true
        from.origin+=delta
        _arc.append(from.origin)
    return _refuse("落差过大，继续普通跳跃")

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
    a.recent.flip_request(a,name,true)
    var reason_cell:String=a.choices.cells.refusal("backflip" if reverse else "frontflip","flight",name)
    if reason_cell!="":return _refuse(reason_cell+"，继续普通跳")
    var span:Dictionary=a.choices.cells.turn_span(name)
    if span.is_empty() or a.velocity.y<-.25:
        return _refuse("起跳后早点按，继续普通落地")
    heading=a._model.global_basis.z.slide(Vector3.UP).normalized()
    if not _predict(a,dt,a.jump_gravity(),a.body_scale):
        return false
    # The scissor reaches its foot support just after its nominal contact.
    first=float(span.first)/60.
    strike=(float(span.limit)+(3. if name.begins_with("ref_061") else 0.))/60.
    var blend:=.137
    # The REF02 rise and tuck already scale in time with sqrt(stature).
    # Apply the same clock to the turn budget for shorter jumps.
    var clock:=minf(1.,sqrt(a.body_scale)) if a._court_jump else 1.
    var family:=&"BackFlip" if reverse else (&"FrontFlipB" if name.begins_with("ref_061") else &"FrontFlip")
    var rule:Dictionary=a.ref_links.RULES.air_flips[family]
    if a.choices.chained and name.begins_with("ref_"):
        var fps:float=a.ref_links.RULES.fps
        var impact:=float(rule.get("strike",1+roundi(float(span.limit)*fps/60.)))
        var entry:=0
        for k in range(int(rule.entry),int(rule.latest)+1):
            var nominal:float=(impact-k)/fps
            if length+.00001>=clock*maxf(rule.min_seconds,nominal/rule.max_speedup):
                entry=k
                break
        if entry==0:return _refuse("起跳后早点按，继续普通落地")
        first=(entry-1.)/fps
        strike=(impact-1.)/fps
        blend=rule.blend
    elif length+1e-5<clock*maxf(MIN_AIR,(strike-first)/MAX_RATE):
        return _refuse("起跳后早点按，继续普通落地")
    var bands:Array=rule.sweep if name.begins_with("ref_") else [[1.36,1.06,-.40,1.90,.825]]
    if not _clearance.clear(a,_arc,heading,bands,_support):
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

func airborne(a,dt:float,desired:Vector3,accel:float,reach:float) -> bool:
    message_time=maxf(0.,message_time-dt)
    if active:
        elapsed+=dt
    elif armed and pending:
        _desired=desired
        _accel=accel
        _reach=reach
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
    var needed:=_clearance.lift(a,sk,head,low)
    _last_lift=maxf(needed,_last_lift-1.6*dt)
    if _last_lift>0.:
        transform.origin.y+=_last_lift
        sk.set_bone_global_pose(hip,transform)

func land(a) -> void:
    if active:
        a._bridge.capture(a._anim,.16,false)
    clear()
