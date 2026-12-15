extends RefCounted
# A flip linked from a regular jump only changes pose. Predict the
# existing discrete jump, including the collision step, and fit the turn
# between the selected entry and the foot-strike marker of the clip.
const TERRAIN=preload("res://library/links/terrain.gd")
var active:=false
var reason:=""
var landing:=Vector3.ZERO
var air_time:=0.
var turn_time:=0.
var first:=0
var strike:=0
var elapsed:=0.
var horizontal:=Vector3.ZERO
var kind:StringName=&""
var key:StringName=&""
var backward:=false
var label:=""
var entry_phase:=0.
var strike_phase:=0.
var blend:=0.
var heading:=Vector3.FORWARD
var initial_angle:=0.
var head:=-1
var arc:=PackedVector3Array()

func clear():
    active=false
    reason=""
    air_time=0.
    arc.clear()
    turn_time=0.
    elapsed=0.

func _refuse(message:String) -> bool:
    reason=message
    return false

func _predict(a:CharacterBody3D,dt:float) -> bool:
    var tr:=a.global_transform
    var vy:=a.velocity.y
    var contact:=KinematicCollision3D.new()
    var f:float=a.fit.factor
    var margin:=a.safe_margin
    var min_y:float=a._jump_floor-a.links.max_drop
    var last_step:=ceili((maxf(0.,vy)/a.GRAVITY+1.5)/dt)
    for i in range(1,last_step+1):
        vy-=a.GRAVITY*dt
        var motion:Vector3=(horizontal+Vector3.UP*vy)*dt
        if a.test_move(tr,motion,contact,margin):
            if vy>=0. or contact.get_normal().y<.93:
                return _refuse(label+"路径受阻    仍可按 E 抓沿")
            var ground:=contact.get_collider() as StaticBody3D
            if not ground or ground.is_in_group("no_traversal"):
                return _refuse("落点无法站稳")
            landing=tr.origin+contact.get_travel()
            if landing.y<min_y or not TERRAIN.supported(a,landing,heading,.088*f):
                return _refuse("落脚处太窄或落差太大")
            air_time=i*dt
            return true
        tr.origin+=motion
        if tr.origin.y<min_y:return _refuse("落差超出"+label+"范围")
        arc.append(tr.origin)
    return _refuse("没有找到可站稳的落点")

# The body capsule checks the original travel. The second pass checks
# the tuck or split, using measured bounds for equal fractions of the turn.
# Each row is back, forward, bottom, top, half width at reference stature.
func _swing_clear(a:CharacterBody3D,dt:float,bands:Array) -> bool:
    if bands.is_empty():return false
    var shape:=BoxShape3D.new()
    var q:=PhysicsShapeQueryParameters3D.new()
    q.shape=shape
    q.exclude=[a.get_rid()]
    q.collision_mask=a.collision_mask
    var space:=a.get_world_3d().direct_space_state
    var f:float=a.fit.factor
    var axes:=Basis(Vector3.UP,atan2(heading.x,heading.z))
    var offset:=Vector3.ZERO
    var current:=-1
    for i in arc.size():
        var phase:float=(i+1)*dt/turn_time
        if phase>=1.:break
        var band:=mini(floori(phase*bands.size()),bands.size()-1)
        if band!=current:
            current=band
            var b:Array=bands[current]
            shape.size=Vector3(b[4]*2.,b[3]-b[2],b[0]+b[1])*f
            offset=(heading*(b[1]-b[0])+Vector3.UP*(b[2]+b[3]))*.5*f
        q.transform=Transform3D(axes,arc[i]+offset)
        if not space.intersect_shape(q,1).is_empty():return false
    return true

func plan(a:CharacterBody3D,requested:StringName,dt:float) -> bool:
    clear()
    if not a._jump_can_vault or a.is_on_floor() or a.stance!=0:return false
    if not a.links.accept(a.clip,requested,a.speed):return false
    kind=requested
    backward=kind==&"BackFlip"
    label="后翻" if backward else "前翻"
    key=a.tuning.variant(kind)
    var rule:Dictionary=a.links.air_flips.get(key,{})
    if rule.is_empty():return false
    # Direction of rotation is relative to the character. Keep velocity
    # independent, including a backward turn while still travelling forward.
    horizontal=a.velocity.slide(Vector3.UP)
    heading=a.model.global_basis.z.slide(Vector3.UP).normalized()
    if not _predict(a,dt):return false
    var animation:Animation=a.animator.get_animation(a._motion(key))
    var steps:=maxi(1,roundi(animation.length*a.links.fps))
    strike=int(rule.get("strike",1+roundi(a.tuning.get_value(key,"touchdown")*steps)))-1
    var period:float=a.tuning.seconds(key)
    var chosen:=0
    for k in range(int(rule.entry),int(rule.latest)+1):
        var span:=float(strike-k+1)/steps
        var nominal:=period*span
        var minimum:=maxf(float(rule.min_seconds),nominal/float(rule.max_speedup))
        if air_time+.00001<minimum:continue
        chosen=k
        turn_time=minf(air_time,maxf(nominal*1.18,minimum))
        break
    if chosen==0:return _refuse("来不及完成%s    试试起跳后更早点 %s" % [label,"G" if backward else "F"])
    if not _swing_clear(a,dt,rule.sweep):return _refuse(label+"伸展空间不足    靠近台沿可按 E")
    first=chosen
    entry_phase=float(first-1)/steps
    strike_phase=float(strike)/steps
    blend=minf(float(rule.blend),turn_time*.27)*animation.length*(strike_phase-entry_phase)/turn_time
    return true

func begin(a:CharacterBody3D):
    active=true
    var sk:Skeleton3D=a.skeleton
    head=sk.find_bone("Head")
    if head>=0:
        var spine:=sk.get_bone_global_pose(head).origin-sk.get_bone_global_pose(a.fit.pelvis).origin
        initial_angle=atan2(spine.z,spine.y)
    var flight=a.flight
    flight.hurdle.clear()
    flight.grade.clear()
    flight.stride.clear()
    flight.interrupted=false
    flight.active=true
    flight.duration=turn_time/(strike_phase-entry_phase)
    flight.start=entry_phase*flight.duration
    flight.end=strike_phase*flight.duration
    flight.entry=flight.start
    flight.drop=maxf(0.,a._jump_floor-landing.y)
    flight.height=maxf(0.,a.velocity.y)*maxf(0.,a.velocity.y)/(2.*a.GRAVITY)
    flight.total=air_time
    flight.planned=horizontal.length()*air_time
    flight.distance=flight.planned
    flight.approach=0.
    var s=flight.stride
    s.active=horizontal.length()>1.95 and horizontal.normalized().dot(heading)>.80
    s.entry_speed=horizontal.length()
    s.landing_speed=s.entry_speed
    s.landing_at=flight.end
    s.landing_side=0 if backward else 1
    a.foot_side=-1
    a.foot_weight=0.
    a._landing_plant=false
    a._jump_can_vault=false
    a._jump_vault_tapped=false
    a._air_grab=0.
    a._flip_pending=&""
    a._direction=horizontal.normalized() if s.active else heading
    a._air_kind=kind
    a._next_pair={"entry":first,"frame":1+floori(a.animator.current_animation_position*a.links.fps),"blend":blend,"support":"air"}
    a.last_exit=""
    a._begin(kind,1.2,key,blend)
    a._duration=flight.duration
    a._clock=flight.start
    a.animator.speed_scale=a.animator.current_animation_length/flight.duration
    var title:="后空翻" if backward else ("前翻 A" if key==&"FrontFlip" else "前翻 B")
    a._say("跳跃接%s    保持原有轨迹" % title,.52)

# Blending joint rotations directly into the inverted scissor can use
# most of the first half-turn in just a few frames. Distribute the pitch
# over flight time, keeping the recorded leg split, tuck and landing.
func align_turn(sk:Skeleton3D,pelvis:int):
    if head<0:return
    var u:=clampf(elapsed/turn_time,0.,1.)
    var hip:=sk.get_bone_global_pose(pelvis)
    var spine:=sk.get_bone_global_pose(head).origin-hip.origin
    var phase:=u-.16*sin(TAU*u)/TAU
    var target:=lerpf(initial_angle,-TAU+.76 if backward else TAU+.18,phase)
    var adjust:=angle_difference(atan2(spine.z,spine.y),target)
    var influence:=1. if backward else 1.-smoothstep(.77,1.,u)
    hip.basis=hip.basis.rotated(Vector3.RIGHT,adjust*influence)
    if backward:
        # Lift the split landing foot with the pelvis while it unfolds.
        # Only the skin moves. The capsule continues its original fall.
        hip.origin.y+=.063*smoothstep(.76,.95,u)
    sk.set_bone_global_pose(pelvis,hip)

func advance(a:CharacterBody3D,dt:float,stick:Vector2):
    elapsed+=dt
    a.velocity=horizontal+Vector3.UP*(a.velocity.y-a.GRAVITY*dt)
    a.move_and_slide()
    a._air_peak=maxf(a._air_peak,a.position.y)
    a._drop_speed=maxf(a._drop_speed,-a.velocity.y)
    var hit:=a.is_on_wall() or a.is_on_ceiling()
    var grounded:=a.is_on_floor()
    if not hit and not grounded and elapsed+.0001<turn_time:return
    active=false
    var flight=a.flight
    flight.active=false
    flight.interrupted=hit
    if grounded and not hit and a._jump_floor-a.position.y<a.links.roll_drop:
        if flight.stride.active and a._resume_stride(stick):return
    flight.stride.clear()
    if grounded:
        a.action=&""
        a._coyote=.092
        if a._queue==&"" or hit:
            if hit:a._queue=&""
            a._land(a._air_peak-a.position.y,stick.length_squared()>.01,heading)
        return
    # A lower floor or a newly appeared obstacle can leave time to fall
    # after the turn. Never push upward or teleport to the predicted point.
    a.action=&"Drop"
    a._direction=-heading if backward else heading
    a._start.y=a._air_peak
    a._queue=&""
    a._play(&"Fall",.75,.10)
    if hit:a._say(label+"被挡，转为下落",.6)
