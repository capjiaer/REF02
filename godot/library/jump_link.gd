extends RefCounted
const RigPose=preload("res://library/links/rig_pose.gd")
## An optional pose link inside the existing jump, following REF02 jump_flip.gd.
## All animation times are sampled on the 60 Hz donor. The controller alone
## integrates gravity. A refusal never queues a fresh grounded flip.
const Ground = preload("res://library/ground_patch.gd")
const MIN_AIR:=.39
const MAX_RATE:=1.82
const LEAP_GAIN:=.20
const STANDING_REACH:=.38
var _extra:=Vector3.ZERO
var _window:=0.
var gain:=0.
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
var _landing_blend:=0.
var _support:Dictionary={}
var _clearance:=preload("res://library/links/air_clearance.gd").new()

func clear() -> void:
    _extra=Vector3.ZERO
    _window=0.
    gain=0.
    armed=false
    active=false
    clip=&""
    pending=0
    elapsed=0.
    length=0.
    message_time=0.
    reason=""
    _last_lift=0.
    _landing_blend=0.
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

# A single horizontal pulse. Its velocity is zero at both ends. Sampling
# over an integral number of physics ticks gives the same added distance
# at every rate. The ordinary wall guard still owns the combined velocity.
func _pulse(t:float) -> Vector3:
    if t<=0. or t>=_window:return Vector3.ZERO
    return _extra*((1.-cos(TAU*t/_window))/_window)

func next_velocity(a:CharacterBody3D,at:Vector3,velocity:Vector3,dt:float,clock:float=-1.) -> Vector3:
    if _window<=0.:return a._route.air_velocity(at,velocity,_desired,_accel,dt,_reach)
    var t:=elapsed if clock<0. else clock
    var prior:=_pulse(t)
    # A wall may have clipped the pulse. Never subtract more forward
    # speed than remains, or a stopped character would rebound.
    var axis:=_extra.normalized()
    velocity-=axis*clampf(velocity.dot(axis),0.,prior.length())
    return a._route.air_velocity(at,velocity,_desired,_accel,dt,_reach,_pulse(t+dt))

func _predict(a:CharacterBody3D,dt:float,gravity:float,scale:float) -> bool:
    var from:=a.global_transform
    var velocity:=a.velocity
    var contact:=KinematicCollision3D.new()
    _arc.clear()
    _arc.append(from.origin)
    for tick in range(1,ceili(1.35/dt)+1):
        var horizontal:=next_velocity(a,from.origin,velocity,dt,(tick-1)*dt)
        velocity=horizontal+Vector3.UP*(velocity.y-gravity*dt)
        var delta:=velocity*dt
        var level:float=a.perception.level_crossing(from.origin,delta)
        if is_finite(level):delta.y=a.motor.approach(from.origin,level)
        var hit:bool=a.perception.test(from,delta,contact)
        if hit or is_finite(level):
            if hit:
                if velocity.y>=0. or contact.get_normal().y<cos(a.floor_max_angle) or not Ground.safe_surface(contact.get_collider()):
                    return _refuse("翻转路径受阻，继续普通跳跃")
                landing=from.origin+contact.get_travel()
                # Use the remainder of the landing tick along the contact.
                var rest:=contact.get_remainder().slide(contact.get_normal())
                if not rest.is_zero_approx():
                    var seated:=from
                    seated.origin=landing
                    if not a.perception.test(seated,rest):landing+=rest
            else:
                landing=from.origin+delta
                landing.y=level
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
    var plain:=_predict(a,dt,a.jump_gravity(),a.body_scale)
    if reverse:
        return plain and _connect(a,name,span,true)

    # Measure the same jump from Space, including the takeoff steps. If
    # that path ends in a gap, try the longer arc against real supports too.
    var start:Vector3=a._jump_origin
    var target:=landing
    var time:=length
    if not plain:
        # Same-height time of flight with the controller's semi-implicit
        # gravity step. Include the height already gained before Q.
        var gravity:float=a.jump_gravity()
        var vy:float=a.velocity.y-.5*gravity*dt
        var rise:float=a.global_position.y-start.y
        time=ceilf((vy+sqrt(maxf(0.,vy*vy+2.*gravity*rise)))/(gravity*dt))*dt
        target=a.global_position+a.velocity.slide(Vector3.UP)*time
    var travel:Vector3=(target-start).slide(Vector3.UP)
    if time>=.24:
        _window=time
        if travel.length()<.05:
            _extra=heading*STANDING_REACH*a.body_scale
        else:
            _extra=travel*LEAP_GAIN
        _extra=_extra.limit_length(minf(1.20*a.body_scale,4.5*time*time))
        if _predict(a,dt,a.jump_gravity(),a.body_scale):
            var ahead:float=(landing-target).slide(Vector3.UP).dot(_extra.normalized())
            if (not plain or (ahead>.02 and landing.y>=target.y-.035)) and _connect(a,name,span,false):
                gain=maxf(0.,ahead)
                return true
        # A short platform, ceiling or wall can leave room for a normal
        # tuck even when the longer route has no valid landing.
        _window=0.
        _extra=Vector3.ZERO
        plain=_predict(a,dt,a.jump_gravity(),a.body_scale)
    return plain and _connect(a,name,span,false)

func _connect(a,name:StringName,span:Dictionary,reverse:bool) -> bool:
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
    RigPose.rotate_joint(sk,hip,transform.basis)
    RigPose.move_pelvis(sk,hip,transform.origin)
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
        RigPose.move_pelvis(sk,hip,transform.origin)

func wall_offset(a:CharacterBody3D,previous:Vector3,dt:float) -> Vector3:
    if active:return _clearance.withdrawal(a,previous,(elapsed+.5*dt)/length)
    if _landing_blend<=0.:return Vector3.ZERO
    # A head or foot can still be against the wall while the outgoing
    # turn is blended into the compression clip, after physics has landed.
    _landing_blend=maxf(0.,_landing_blend-dt)
    return _clearance.withdrawal(a,previous,1.1)

func land(a) -> void:
    var blend:=.16 if active else 0.
    if active:a._bridge.capture(a._anim,blend,false)
    clear()
    if not _clearance.wall.is_empty():_landing_blend=blend
