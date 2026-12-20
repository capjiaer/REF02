extends CharacterBody3D
## 模型面向本地 +Z，物理原点在脚底。动作位移均由碰撞体执行。

const Office=preload("res://library/office_course.gd")
var office:=false
const Mountain=preload("res://library/mountain_course.gd")
var mountain:Mountain
var surfaces:=preload("res://library/office_surfaces.gd").new()
var _jump_origin:=Vector3.ZERO
var _jump_floor:=0.
var station:=1
const Traversal = preload("res://traversal.gd")
const MotionPath = preload("res://library/motion_path.gd")
const FlipFlight = preload("res://library/flip_flight.gd")
const RefMoves = preload("res://library/ref_moves.gd")
const Choices = preload("res://library/motion_choices.gd")
const GroundPatch = preload("res://library/ground_patch.gd")
const Avatar = preload("res://library/avatar.gd")
const FacingGait = preload("res://library/facing_gait.gd")
const HEIGHT := 1.83
const DUCK := 1.60
const PRONE := 0.68
const RADIUS := 0.34
const GRAVITY := 9.81
# REF02 uses a height-dependent launch velocity and a shorter flight.
const COURT_GRAVITY:=18.
const COURT_IMPULSE:=6.45
const WALK_LEAP_SPEED:=2.65
const WALK_ACCEL:=26.
const AIR_ACCEL:=9.
const PRELOAD_TIME:=.067
const TUCK_CONTACT:=.022 # Last grounded part of R017 before the knee tuck.
var _court_jump:=false
var _air_peak:=0.
var _carry_fall:=false

func jump_gravity() -> float:
    if _carry_fall:return FlipFlight.GRAVITY
    return COURT_GRAVITY if _court_jump and (air_link.armed or air_link.active) else GRAVITY
const Course=preload("res://library/course_controls.gd")
const FollowCamera=preload("res://library/follow_camera.gd")
# 由当前真实速度决定，原地按住 Shift 不会进入助跑片段。
const RUN_THRESHOLD := 2.45
const JUMP := [&"jump_start",&"jump_air",&"jump_land"]
const LEAP_LEFT := [&"walk_jump_start",&"walk_jump_air",&"walk_jump_land"]
const LEAP_RIGHT := [&"walk_jump_r_start",&"walk_jump_r_air",&"walk_jump_r_land"]
const TAKE_LEFT := [&"run_jump_start",&"run_jump_air",&"run_jump_land"]
const TAKE_RIGHT := [&"run_jump_r_start",&"run_jump_r_air",&"run_jump_r_land"]
const SideFlip=preload("res://library/side_flip.gd")
const SidePlan=preload("res://library/links/side_plan.gd")
const SideRoute=preload("res://library/links/side_route.gd")
const RUN_VARIANTS := {
    &"moon_twist": &"run_moon_twist",
    &"roundoff_backflip": &"run_roundoff_backflip",
    &"roll": &"run_roll", &"frontflip": &"run_frontflip", &"backflip": &"run_backflip",
    SideFlip.STAND[0]:SideFlip.RUN[0],SideFlip.STAND[1]:SideFlip.RUN[1]
}
const ACTION_KEYS := [KEY_Y, KEY_N, KEY_J, KEY_SPACE, KEY_Q, KEY_E, KEY_X, KEY_U, KEY_I, KEY_V, KEY_F, KEY_C, KEY_Z, KEY_CTRL]
const ROLLS := [&"roll", &"run_roll", &"landing_roll"] + RefMoves.LOW

var action_label: String = "站立"
var hint: String = ""
var speed_mps: float = 0.0
var choices := Choices.new()
var parkour_sprint:bool:
    get: return choices.selected.run=="parkour"
    set(value): choices.set_one("run","parkour" if value else "regular")
var body_scale:=1.
var fit:=preload("res://library/body_fit.gd").new()
var _action_rate:=1.
var _action_running:=false
var _selected_jump:=false
var frozen := false
var recent := preload("res://library/pose_history.gd").new()
var footwork := FacingGait.new()
var expression: RefCounted
var inspecting := false
var _single_step := false

var _model: Node3D
var _anim: AnimationPlayer
var _shape := CollisionShape3D.new()
var _capsule := CapsuleShape3D.new()
var perception:=preload("res://library/movement/perception.gd").new(self)
var motor:=preload("res://library/movement/motor.gd").new(self)
var _links := preload("res://library/gait_links.gd").new()
var assembly:=preload("res://library/cells/assembly.gd").new()
var footing:=preload("res://library/links/footing.gd").new()
var _sole := preload("res://library/foot_support.gd").new()
var _tail := preload("res://library/tail_contact.gd").new()
const WingContact=preload("res://library/wing_contact.gd")
var _wings: Array[WingContact]=[]
var _bridge := preload("res://library/pose_bridge.gd").new()
var _pose := HEIGHT
var _goal := 0.0
var _rise_jump := false
var _facing := Vector3.FORWARD
var _key := 0
var _jump_follow := 0
var _takeoff := 0.0
var _launch_plane := 0.0
var _landing := 0.0
var _quiet := 0.0
var _air_time := 0.0
var _jump_buffer := 0.0
var _reach_buffer := 0.0
var _reach: Dictionary
var _blocked := 0.0
var _obstruction:=""
var _jump: Array = JUMP
var ref_links:=preload("res://library/ref_links.gd").new()
var _jog:=false
var air_link := preload("res://library/jump_link.gd").new()
var _next_key := 0
var _next_side := 0
# Last explicit horizontal input, in camera space. Reset only with a new player.
var _side_preference := 1
const RollLink=preload("res://library/links/landing_roll.gd")
var roll_link:=RollLink.new()
var _exit_pace:=0.
var _next_window := 0.0

var _action: StringName = &""
var _path := PackedVector3Array()
var _flight: FlipFlight
var _clip_tick:=0.
var _elapsed := 0.0
var _duration := 0.0
var _start := Vector3.ZERO
var _axis := Vector3.FORWARD
var _route := Traversal.new(self)
var practice := preload("res://library/ref_routes.gd").new()
var _approach := 0.0
var _approach_run := false
var _backward := false
var _reverse_crawl := false
var _braced := false
var _grip_time := -1.0
var _held := Vector3.ZERO
var _sprint := false

var _camera:=FollowCamera.new()
var _yaw:=0.
var _panels: Dictionary[Node3D, AABB] = {}


func _ready() -> void:
    collision_layer = 2
    collision_mask = 1
    floor_snap_length = 0.15
    floor_stop_on_slope = true
    _capsule.radius = RADIUS
    # 求解器允许少量接触误差，起身检测只关心新增的头部空间。
    _shape.shape = _capsule
    add_child(_shape)
    _set_height(HEIGHT)
    add_child(_camera)
    _camera.current = true


func _bind_contacts() -> void:
    assembly.clear(true)
    expression=_model.get_meta("expression")
    _camera.bind_focus(_anim.get_parent() as Skeleton3D)
    surfaces.bind(_anim)
    _sole.bind_to(_anim)
    _tail.bind_to(_anim)
    var bank:=_anim.get_animation_library(&"")
    fit.bind(self,float(Avatar.registry.profiles[_model.get_meta("profile")].height_m))
    _wings.clear()
    for definition in bank.get_meta("support").get("wings",[]):
        _wings.append(WingContact.new(_anim.get_parent() as Skeleton3D,definition))


func setup(model: Node3D, anim: AnimationPlayer, preview:=false) -> void:
    _model = model
    _anim = anim
    # Editor, playback tools and tests explicitly choose their own profile.
    if not preview and get_tree().get_script()==null:
        choices.read_local()
    _bind_contacts()
    if not preview:
        office=get_parent().get_node("Arena").office
        mountain=get_parent().get_node("Arena").mountain
        _cache_panels()
        _camera.start_mouse_look.call_deferred()
    reset_player()

func change_model(model: Node3D, anim: AnimationPlayer) -> void:
    recent.seek(_model,0)
    recent.reset(anim.get_parent() as Skeleton3D)
    _bridge.clear()
    var clip := _anim.current_animation
    var at := _anim.current_animation_position if not clip.is_empty() else 0.0
    var face: Vector3=expression.values
    # A new skeleton has its own rest pose and ankle targets.
    footing.reset(_model)
    model.transform = _model.transform
    anim.speed_scale = _anim.speed_scale
    _model = model
    _anim = anim
    _bind_contacts()
    _anim.play(clip if not clip.is_empty() else &"idle", 0.0)
    _anim.seek(at, true)
    expression.write(face)


func _capture_mouse() -> void:
    _camera.capture_mouse()


func has_mouse_look() -> bool:
    return _camera.has_mouse_look()


func release_mouse_look() -> void:
    _camera.release_mouse_look()


func reset_player(lane: int = 0) -> void:
    assembly.clear()
    practice.clear()
    surfaces.reset(self)
    ref_links.clear()
    _finish_action()
    footwork.reset()
    air_link.clear()
    _tail.reset()
    for wing in _wings:
        wing.reset()
    _quiet=0.
    _bridge.clear()
    recent.reset(_anim.get_parent() as Skeleton3D)
    frozen = false
    _single_step = false
    _restore_panels()
    Course.place(self,lane)
    velocity = Vector3.ZERO
    speed_mps = 0.0
    _key = 0
    _jump_follow = 0
    _route.clear()
    _links.cancel()
    _goal = 0.0
    _rise_jump = false
    _reverse_crawl = false
    _held = Vector3.ZERO
    _takeoff = 0.0
    _landing = 0.0
    _air_time = 0.0
    _carry_fall=false
    _air_peak=global_position.y
    _jump_buffer = 0.0
    _reach_buffer = 0.0
    _blocked = 0.0
    _obstruction=""
    _jump = JUMP
    _selected_jump=false
    _court_jump=false
    _exit_pace=0.
    _sprint=false
    _jog=false
    _next_side=0
    _next_key = 0
    _next_window = 0.0
    _set_height(HEIGHT)
    _yaw=Course.yaw(self)
    _facing = Vector3.FORWARD.rotated(Vector3.UP,_yaw)
    if _model:
        footing.reset(_model)
        _sole.reset_pose(_model)
        _model.rotation.y = PI+_yaw
        # Reset is a teleport. Do not start a recovery blend with the airborne
        # or climbing pose left at the previous station.
        _anim.stop()
        _play(&"idle", "站立", 0.0)
        _anim.seek(0.,true)
        expression.write(Vector3.ZERO)
    _camera.reset_view(self)
    hint = ""
    reset_physics_interpolation()


func _rotate_view(motion: Vector2) -> void:
    _yaw=_camera.drag(motion,_yaw,frozen)


func _toggle_facing() -> void:
    if frozen:
        return
    footwork.enabled=not footwork.enabled
    footwork.reset()
    _links.cancel()


func _unhandled_input(event: InputEvent) -> void:
    if inspecting:
        if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not has_mouse_look():
            _capture_mouse()
        return
    if event is InputEventMouseMotion:
        if has_mouse_look() and Engine.get_process_frames() > _camera.capture_frame:
            _rotate_view(event.screen_relative)
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT and not has_mouse_look():
            _capture_mouse()
        elif event.button_index == MOUSE_BUTTON_RIGHT and has_mouse_look() and not recent.offset:
            _key = KEY_J
        elif event.button_index == MOUSE_BUTTON_MIDDLE and has_mouse_look():
            _toggle_facing()
        else:
            _camera.wheel(event.button_index)
    elif event is InputEventKey and event.pressed:
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if event.echo and code not in [KEY_PERIOD, KEY_COMMA, KEY_N, KEY_LEFT, KEY_RIGHT]:
            return
        var lane:=Course.destination(self,code,event.shift_pressed)
        if lane>=0:
            reset_player(lane)
            return
        match code:
            KEY_A, KEY_D:
                # A quick tap can start and finish between two physics ticks.
                if not frozen and not recent.offset and not Input.is_physical_key_pressed(KEY_D if code==KEY_A else KEY_A):
                    _side_preference=-1 if code==KEY_A else 1
            KEY_L: _toggle_facing()
            KEY_F2:
                if not frozen and _anim.has_animation(&"parkour_run"):
                    choices.cycle_run()
            KEY_P: freeze(not frozen)
            KEY_COMMA, KEY_PERIOD, KEY_N:
                if code==KEY_N and not frozen:
                    if not event.echo:
                        _key=KEY_N
                    return
                freeze(true)
                if code==KEY_COMMA or recent.offset>0:
                    recent.seek(_model,recent.offset+(1 if code==KEY_COMMA else -1))
                else:
                    _single_step=true
            KEY_LEFT, KEY_RIGHT:
                if frozen:
                    recent.skip(_model,-.25 if code==KEY_LEFT else .25)
            KEY_HOME:
                if frozen:
                    recent.seek(_model,0)
            KEY_Y, KEY_C, KEY_Z, KEY_CTRL, KEY_Q, KEY_E, KEY_X, KEY_U, KEY_I, KEY_J, KEY_F, KEY_G, KEY_V, KEY_SPACE:
                if not recent.offset:
                    # Two key-downs can arrive before the next physics tick.
                    # Keep Space first. Discard the follow-up if it cannot launch.
                    if _key==KEY_SPACE and code in [KEY_Q,KEY_E] and not air_link.armed and not air_link.active:
                        _jump_follow=code
                        return
                    _key = code
                    _jump_follow = 0


func freeze(enabled: bool) -> void:
    if enabled and not frozen:
        _camera.start_orbit(_yaw)
    if not enabled:
        recent.seek(_model,0)
    frozen = enabled
    _single_step = false


func _physics_process(delta: float) -> void:
    if office and not inspecting and Course.outside(self):reset_player(station)
    if not _model or inspecting or (frozen and not _single_step):
        return
    _single_step = false
    var x := int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
    var z := int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
    _drive(delta, x, z, Input.is_physical_key_pressed(KEY_SHIFT),Input.is_physical_key_pressed(KEY_F),Input.is_physical_key_pressed(KEY_ALT))
    recent.record(self,delta)


func _drive(delta: float, x: int, z: int, sprint: bool, grip := false, jog := false) -> void:
    footing.untilt(_model)
    perception.begin_tick()
    # An unavailable sprint falls back to ordinary directional movement.
    # Never suppress a jump request just because Shift is held.
    if sprint and (not choices.run_available() or (_landing>0. and choices.cells.abut("land","stride")!="allowed")):
        sprint=false
    var direction := Vector3(x, 0.0, z).normalized().rotated(Vector3.UP, _yaw)
    var auto_face:=choices.camera_walk and not sprint and _pose!=PRONE
    footwork.choose(x,z,_yaw,direction,_pose==DUCK,_pose==PRONE,auto_face)
    if footwork.stride!=&"" and not _anim.has_animation(footwork.stride):
        footwork.stride=&""
        footwork.facing=direction
    _held = direction
    _sprint = sprint
    _jog=jog
    hint = ""
    practice.cool(delta)
    practice.regrip_input(self)
    surfaces.step(self,delta,grip)
    if air_link.request(_key):
        _key=0
    var before := global_position
    if _action in [&"wave",&"ref_055"] and (direction != Vector3.ZERO or _key):
        _finish_action()
    if _braced and _key==KEY_SPACE:
        _braced=false
        _key=0
        _begin(&"ledge_recover")
    _next_window = maxf(0.0,_next_window-delta)
    _reach_buffer = maxf(0.0,_reach_buffer-delta)
    _blocked = maxf(0.0,_blocked-delta)
    if _blocked<=0. or _key!=0:_obstruction=""
    if _approach<=0. and roll_link.window.y>0.:_request_roll(delta)
    # Resolve X on the request tick, before any landing or exit buffer.
    # A neutral stick does not change the last unambiguous strafe.
    if x!=0:_side_preference=signi(x)
    var request_side:=_side_preference if _key==KEY_X else x
    var matched:=false
    if not practice.active and _action!=&"" and _approach<=0.:
        matched=ref_links.queue(self,delta,request_side)
    if not practice.active and not matched and _action != &"" and (_duration-_elapsed)/maxf(.01,_action_rate)<.19 and _key in ACTION_KEYS:
        _next_key = _key
        _next_side = request_side
        _next_window = 0.22
    if _action == &"":
        var side := request_side
        if _pose==PRONE and direction!=Vector3.ZERO:
            _reverse_crawl=z>0
        if not is_on_floor() and _key in ACTION_KEYS and _key!=KEY_SPACE:
            _next_key = _key
            _next_side = request_side
            _next_window = 0.18
            if choices.chained:
                _next_window=maxf(_next_window,ref_links.FLOW.landing_request(self,_key,delta))
        if is_on_floor():
            if _key == 0 and _next_window > 0.0:
                _key = _next_key
                side = _next_side
            _next_window = 0.0
        # The office layout also accepts the original lateral Q/E bindings.
        # Keep running E as the requested backwards evade.
        if choices.chained and choices.camera_walk and not sprint and is_on_floor() and _pose==HEIGHT and side!=0 and z==0:
            if _key==KEY_Q:_key=KEY_Y
            elif _key==KEY_E:_key=KEY_X
        if not surfaces.grip.pending() and not air_link.active and direction != Vector3.ZERO and _key not in [KEY_X, KEY_J, KEY_Y]:
            _facing = -direction if _pose==PRONE and _reverse_crawl else footwork.facing
        ref_links.request(self,delta)
        _check_interaction(side)
        if _jump_follow and _key==KEY_SPACE and _takeoff>0.:
            air_link.request(_jump_follow)
        if ref_links.waiting:hint="匹配蹬地脚"
    _exit_pace=0.
    _clip_tick=delta
    var transfer_tick:=surfaces.active
    if surfaces.active:
        surfaces.tick(self,delta)
    elif practice.active:
        practice.tick(self,delta,x,z)
        # A mantle requested by climbing starts at t=0 on the current frame.
        if surfaces.active:_clip_tick=0.
    elif _action == &"":
        _locomotion(direction, delta, sprint,jog)
    else:
        _advance_action(delta,grip)
    _key = 0
    _jump_follow = 0
    if _links.rotating():
        _model.rotation.y = _links.yaw()
    else:
        var yaw_goal:=atan2(_facing.x,_facing.z)
        var fast:=choices.quick and _pose==HEIGHT and _action==&""
        var smoothed:=lerp_angle(_model.rotation.y,yaw_goal,1.0-exp((-33. if fast else -22.)*delta))
        var limit:=7.0 if _pose==PRONE else (21. if fast else 12.6)
        _model.rotation.y=rotate_toward(_model.rotation.y,smoothed,delta*limit)
    speed_mps = global_position.distance_to(before)/delta if practice.active else Vector2(global_position.x - before.x, global_position.z - before.z).length()/delta
    # One physics clock for capsule travel, visual animation and support.
    var tick:=_clip_tick
    # R017 is already tucking by frame 2. Only consume the first planted
    # sample until the capsule actually lifts from the floor.
    if _court_jump and _jump==JUMP and _anim.current_animation==&"ref_017":
        if _takeoff>0.:
            tick=minf(tick,TUCK_CONTACT*delta/(PRELOAD_TIME*_anim.speed_scale))
        elif _air_time>0. and _air_time<=delta+.00001:
            # The first released toe is still blending from planted support.
            # Limit only its source-clock jump. The launch and fall clocks
            # and the following cell's time of entry stay with the motor.
            tick=minf(tick,3.*delta/_anim.speed_scale)
    # AnimationPlayer clears current_animation when a non-looping take
    # reaches its exact end. Keep the last authored pose through this tick
    # for an assembled landing, even in the full-clip playback mode.
    var hold_last:=(choices.chained or not assembly.queue.is_empty()) and not _anim.current_animation.is_empty() and _anim.get_animation(_anim.current_animation).loop_mode==Animation.LOOP_NONE
    if hold_last or transfer_tick or choices.original(_anim.current_animation) in _jump or _links.clip!=&"":
        # A jump stage or step link may last one physics tick longer than the
        # imported take. Hold its last sample instead of starting it again.
        tick=minf(tick,maxf(0.,_anim.current_animation_length-_anim.current_animation_position-.0005)/maxf(.001,_anim.speed_scale))
    if not assembly.queue.is_empty():assembly.prepare(self,tick)
    elif not assembly.decision.is_empty() and _action==&"" and _takeoff<=0. and _landing<=0. and not air_link.armed and not air_link.active:
        assembly.clear()
    _anim.advance(tick)
    if not assembly.queue.is_empty():assembly.apply(self,delta)
    _links.match_stop(self)
    if _anim.current_animation:
        expression.sample(_anim.current_animation,_anim.current_animation_position,_anim.current_animation_length,delta)
    if _bridge.starting():
        # The bridge captured the already folded wings. Let the contact
        # solve only the residual instead of applying that fold twice.
        for wing in _wings:wing.reset()
    var support_limit:Vector2=ref_links.plant.takeoff_limit(self,delta)
    _bridge.apply(delta)
    air_link.align_pose(self,delta)
    footwork.turn_spine(_anim.get_parent() as Skeleton3D,delta,_action==&"" and _takeoff<=0. and _landing<=0. and is_on_floor() and _pose!=PRONE)
    var plane:=_support_plane()
    ref_links.plant.apply(self,plane,delta)
    if support_limit.is_finite():ref_links.plant.keep_load(self,support_limit,plane,delta)
    var launching:bool=_flight!=null and _elapsed<=_flight.push
    if launching or (choices.chained and _anim.current_animation in [&"ref_012",&"ref_017"]):
        ref_links.plant.protect(self,plane,delta,launching)
    if _flight and _flight.terrain.pose:
        _flight.terrain.sides.apply(self,delta,plane)
        _flight.terrain.clear_trailing_foot(self,delta)
    _sole.apply(_model,plane,delta,_pose==PRONE or _goal==PRONE or _action in ROLLS,
        (_flight!=null and _flight.terrain.active) or _action==&"ref_065" or _anim.current_animation in [&"ref_012",&"ref_017"] or _landing>0. and _bridge.busy() or (_pose==DUCK and choices.selected.sneak=="company"))
    if office:
        _model.position.y+=surfaces.stairs.visual
        surfaces.stairs.fit_feet(self,delta)
    if footing.prepare(self):
        # Clear finite side faces first. Read the terrain at the resulting
        # feet, never at the previous frame's model offset.
        practice.align_surface(self,delta,footing.faces)
        footing.apply(self,delta)
    else:
        _sole.fit_grade(self,delta)
        practice.align_surface(self,delta)
        footing.rim.release(self,delta)
        if surfaces.active:footing.clear_launch(self,delta)
    var avoid:=practice.active or _action==&"" or _goal>0. or _action==&"wave" or _flight!=null
    var floor_contact:=air_link.landing.y if air_link.active else global_position.y if _action in [&"ref_053",&"ref_054"] else -INF
    _tail.apply(_panels,delta,avoid,floor_contact)
    for wing in _wings:
        wing.apply(_anim.get_parent() as Skeleton3D,_panels,delta,avoid)
    if _blocked > 0.0 and _action == &"":
        hint=_obstruction if not _obstruction.is_empty() else "动作空间不足"
        # Report the failed action and preserve a usable route, e.g. F
        # to climb the very wall that prevents a forward roll.
        if _route.clip!=&"" and _route.hint.begins_with("F"):
            hint+="     "+_route.hint.get_slice("     ",0)
        elif _obstruction.is_empty():hint+="，换个方向再试"


func _support_plane() -> float:
    # Relative to the controller origin. A hanging foot is allowed below
    # the ledge. The pivot and the takeoff are still supported by the top.
    if surfaces.active:
        return surfaces._plane-global_position.y
    if practice.active:
        return practice.box.position.y-global_position.y
    # A moving posture change walks over the live ground. Its first
    # foot height is no longer the support after a downhill step.
    if _action == &"" or _approach > 0.0 or _goal>0.:
        # A fast landing can be flagged as grounded one tick before the
        # capsule finishes depenetrating. Measure the surface independently.
        var grounded:=is_on_floor()
        if grounded or velocity.y<0.0:
            var floor_hit:=perception.ground(global_position,.04,.12,.95)
            if not floor_hit.is_empty() and floor_hit.normal.y>.95:
                var relative: float=floor_hit.position.y-global_position.y
                return maxf(0.,relative) if grounded else relative
        return 0. if grounded else -INF
    if _flight and _flight.braked:return 0.
    if _flight and _flight.terrain.active:
        return _start.y+_flight.terrain.plane(_elapsed)-global_position.y
    if _flight and _elapsed>_flight.push:
        return _start.y-_flight.drop-global_position.y
    if _action.ends_with("_down"):
        return 0.0 if _elapsed < 0.77 else -INF
    if _action==&"ledge_recover":
        return -INF
    if _action.ends_with("_drop"):
        return 0.0 if _elapsed < 0.35 else -INF
    return _start.y - global_position.y


func _collision_height(value:float) -> float:
    if value==HEIGHT:return fit.standing(HEIGHT)
    if office and value==DUCK and choices.selected.duck=="company" and choices.selected.sneak=="company":return minf(1.16,1.16*fit.ratio)
    if office and value==PRONE:return minf(.635,.635*fit.ratio)
    return value*fit.ratio

func _set_height(value: float) -> void:
    _pose=value
    var h:=_collision_height(value)
    _capsule.radius=minf(RADIUS*fit.ratio,h*.485)
    _capsule.height=h
    _shape.position.y=h*.5


func _fits(value: float) -> bool:
    # 给脚底留出容差，避免把支撑地面误判为顶板。
    value=_collision_height(value)
    var centre:=global_position+Vector3.UP*(value*.5+.02)
    return perception.capsule_clear(centre,(RADIUS-.008)*fit.ratio,value-.035)


func _ground_speed() -> float:
    # The contact-only floor snap at the end of a take reports zero
    # horizontal speed. Retain its explicit outgoing pace for one input tick.
    return maxf(_exit_pace,Vector2(get_real_velocity().x,get_real_velocity().z).length())


func _is_running() -> bool:
    return _pose == HEIGHT and _ground_speed() >= RUN_THRESHOLD


func _left_leads() -> bool:
    var sk := _anim.get_parent() as Skeleton3D
    var left := sk.get_bone_global_pose(sk.find_bone("foot_l")).origin
    var right := sk.get_bone_global_pose(sk.find_bone("foot_r")).origin
    return left.z >= right.z


func _check_interaction(side_input := 0) -> void:
    if _key == KEY_SPACE:
        _jump_buffer = 0.15
    _route.clear()
    # The swept step has already found load-bearing ground for the lead
    # foot. Waiting for the capsule centre can outlast the jump buffer.
    var stair_jump:=office and surfaces.stairs.supported and _jump_buffer>0. and not air_link.armed
    if (not is_on_floor() and not stair_jump) or _takeoff > 0.0:
        return
    _route.sample(_facing, _is_running())
    if _key in [KEY_C, KEY_CTRL, KEY_Z]:
        var target := DUCK if _key == KEY_C else PRONE
        _stance(HEIGHT if target == _pose else target)
        return
    if _pose==DUCK and _key==KEY_V and _anim.has_animation(&"ref_065"):
        _begin(&"ref_065")
        return
    if _pose < HEIGHT:
        if not _can_rise(HEIGHT):
            hint = "净空不足，爬出绿台再起身"
            _jump_buffer = 0.0
        elif _jump_buffer > 0.0:
            _stance(HEIGHT)
            _rise_jump = _goal == HEIGHT
        else:
            hint = "S  匍匐后退     Z / Ctrl  起身     C  转半蹲" if _pose == PRONE else "C  起身     Z  转匍匐     V  潜行翻滚"
        return
    hint = _route.hint
    if practice.consider(self):
        return
    if office and _jump_buffer<=0. and surfaces.consider(self):return
    if _jump_buffer > 0.0 and _route.leap != &"":
        _jump_buffer = 0.0
        _use_route(_route.leap)
        return
    if _key == KEY_F:
        _reach_buffer = 0.16
    if _reach_buffer > 0.0 and _route.clip != &"" and _jump_buffer <= 0.0:
        _reach_buffer = 0.0
        _use_route(_route.clip)
        return
    if _jump_buffer > 0.0:
        start_jump(stair_jump)
        return
    match _key:
        KEY_Q: _begin(&"frontflip")
        KEY_E: _begin(&"backflip")
        KEY_U: _begin(&"roundoff_backflip")
        KEY_I:
            if _route.clip==&"wall":
                _route.select_rebound()
                _use_route(_route.clip)
            else:
                _begin(&"moon_twist")
        KEY_X, KEY_J, KEY_Y:
            # 相机为基准。只有 X 在松键后沿用左右选择。
            _facing = Vector3.FORWARD.rotated(Vector3.UP, _yaw)
            if _key==KEY_Y:
                _begin(&"ref_056" if side_input<0 else &"ref_057")
            elif _key == KEY_J:
                _begin(&"step_left" if side_input < 0 else &"step_right")
            else:
                _begin(SidePlan.take(side_input,choices.selected.side,_is_running(),footwork.enabled,
                    _anim.has_animation(SideFlip.COMPANY[0])))
        KEY_N: _begin(&"ref_slide")
        KEY_V: _begin(&"roll")
        KEY_G: _begin(&"ref_055" if _sprint and _anim.has_animation(&"ref_055") else &"wave")


func _cell_entry(running:bool) -> String:
    if _landing>0.:return "land"
    return "stride" if running else ""

func _deny_cell(reason:String) -> void:
    _blocked=.76
    _obstruction=reason
    ref_links.waiting=0
    ref_links.opening={}

# Shared by physical takeoff and the height shown at an unreachable rim.
func jump_apex(take:Array,court:bool) -> float:
    if court:return COURT_IMPULSE*COURT_IMPULSE*body_scale/(2.*COURT_GRAVITY)
    var flight_time:=_anim.get_animation(take[1]).length
    return GRAVITY*flight_time*flight_time*.125

func start_jump(stair_jump:=false) -> void:
    _jump_buffer = 0.0
    var reason:=choices.cells.refusal("jump",_cell_entry(_is_running()))
    if not reason.is_empty():
        _deny_cell(reason)
        return
    _jump = JUMP
    _selected_jump=choices.selected.jump=="company"
    if footwork.stride==&"" and _is_running():
        _jump = TAKE_LEFT if _left_leads() else TAKE_RIGHT
    elif footwork.stride==&"" and _ground_speed() > 0.86:
        _jump = LEAP_LEFT if _left_leads() else LEAP_RIGHT
    var heading:=_facing
    if _jump!=JUMP:
        var pace:=WALK_LEAP_SPEED if _jump in [LEAP_LEFT,LEAP_RIGHT] else float(_anim.get_animation(&"run").get_meta("speed_mps"))
        var runup:=_anim.get_animation(_jump[0]).length
        var needed:=float(_reach.leap)+pace*(runup+.065)
        if _held.is_zero_approx():
            heading=Vector3(velocity.x,0.,velocity.z).normalized()
        # Use the standing take if the leading leg cannot extend. The
        # same guard still projects velocity onto the wall tangent.
        if _route.jump_space(heading,needed)<needed:
            _jump=JUMP
    var take:Array=_jump
    if _jump==JUMP and _selected_jump:
        take=[Choices.CHANNELS.jump[JUMP[0]],Choices.CHANNELS.jump[JUMP[1]],Choices.CHANNELS.jump[JUMP[2]]]
    if not choices.cells.binding("jump",take):
        _jump=JUMP
        _deny_cell("跳跃片段组合未登记")
        return
    if not choices.cells.sources.is_empty():
        var drive:Array=assembly.begin(self,"jump",take)
        if _jump==JUMP:_selected_jump=drive[0]==&"ref_017"
    else:assembly.clear()
    # R017 already tucks during its takeoff clip. Even in full-clip
    # mode the body must leave the floor with that source's impulse.
    # Running and walking leaps still own their original approach.
    _court_jump=_selected_jump and (_jump==JUMP or choices.chained)
    var apex:=jump_apex(_jump,_court_jump)
    if not perception.headroom(apex+.014):
        _obstruction="起跳上方净空不足"
        _blocked=.76
        _jump=JUMP
        return
    _blocked=0.
    _links.cancel()
    _launch_plane=global_position.y
    _jump_origin=global_position
    _jump_floor=global_position.y
    if not stair_jump:surfaces.stairs.supported=false
    air_link.clear()
    air_link.armed=true
    if office and _court_jump and _jump==JUMP:
        surfaces.stairs.prepare_jump(apex)
    var original:=_anim.get_animation(_jump[0]).length
    var prep:=PRELOAD_TIME if _court_jump else original
    _takeoff=prep+get_physics_process_delta_time()
    _landing=0.
    var rate:=1.
    if _court_jump:
        # Preserve the authored knee and arm motion as the feet leave
        # the ground instead of waiting for the entire clip on the floor.
        _bridge.capture(_anim,.105,false,_jump==JUMP)
        if _jump==JUMP:
            var fraction:=TUCK_CONTACT/_anim.get_animation(&"ref_017").length
            rate=original*(1.-fraction)/(.24*sqrt(body_scale))
        else:
            var trim:=maxf(0.,original-prep-.07)
            _play(_jump[0],_jump_label("起跳"),0.)
            _anim.seek(trim,false)
            return
    _play(_jump[0],_jump_label("起跳"),.09 if _jump!=JUMP else .055,rate)

func _jump_label(stage: String) -> String:
    if _jump == JUMP:
        return stage
    return ("跨跳" if _jump == LEAP_LEFT or _jump == LEAP_RIGHT else "跑跳") + stage


func _prone_clearance() -> float:
    return _reach.prone+.014*fit.ratio

func _can_rise(height: float) -> bool:
    if not _fits(height):
        return false
    if _pose != PRONE:
        return true
    # Head and back extend beyond the upright capsule during a press-up.
    var origin := global_position + Vector3.UP * 1.05
    return perception.ray(origin-_facing*.63,origin+_facing*float(_reach.prone),true).is_empty()


func _stance(target: float) -> void:
    _jump_buffer = 0.0
    if target > _pose and not _can_rise(target):
        hint = "净空不足，先离开顶板"
        return
    var move: StringName
    if target == PRONE:
        _reverse_crawl=false
        move = &"crawl_enter" if _pose == HEIGHT else &"crouch_to_prone"
    elif _pose == PRONE:
        move = &"crawl_exit" if target == HEIGHT else &"prone_to_crouch"
    elif _key==KEY_C and speed_mps>.045 and footwork.change_level(_anim,choices,speed_mps):
        # A dedicated forward step would move the body across the planted
        # feet here. Keep both lateral and backward cycles in phase.
        _set_height(target)
        return
    else:
        if _held != Vector3.ZERO and footwork.stride==&"" and (speed_mps>.045 or _route.clip==&""):
            if target==DUCK:
                move=&"run_crouch" if _is_running() else &"walk_crouch"
            else:
                move=&"crouch_run_rise" if _sprint else &"crouch_walk_rise"
            if move==&"walk_crouch" and speed_mps<=.045 and _left_leads():
                move=&"walk_crouch_mirror"
            else:
                move=_links.match_step(_anim,move)
        else:
            move = &"crouch_enter" if target == DUCK else &"crouch_exit"
    _begin(move)
    if _action==&"":return
    _goal = target
    if target == PRONE:
        # Reserve the full forward reach before transferring weight to the
        # hands, even if the player has already walked against the lintel.
        var origin := global_position + Vector3.UP * 1.05
        # The rise probe must fit inside the reserved space. Placing it
        # exactly on a vertical face makes a valid exit depend on rounding.
        var reach:=maxf(1.,_prone_clearance())
        for h in [1.05,0.42]:
            origin.y = global_position.y + h
            var hit:=perception.ray(origin,origin+_facing*reach)
            if not hit.is_empty() and hit.normal.y<cos(floor_max_angle):
                var gap := origin.distance_to(hit.position)
                _backward = true
                _start = global_position - _facing * (reach - gap)
                _approach = (reach - gap) / float(_anim.get_animation(&"walk").get_meta("speed_mps"))
                break


func _use_route(move: StringName) -> void:
    _facing = _route.axis
    var forward := (_route.start - global_position).dot(_facing)
    var approach_speed := float(_anim.get_animation(&"walk").get_meta("speed_mps"))
    _backward = forward < -0.03
    _approach_run = _is_running() and forward > 0.03
    if _approach_run:
        approach_speed = float(_anim.get_animation(&"run").get_meta("speed_mps"))
    _begin(move)
    if _action!=move:
        return
    _start = _route.start
    _approach = global_position.distance_to(_start) / approach_speed


func _locomotion(direction: Vector3, dt: float, sprint := false, jog := false) -> void:
    _jump_buffer = maxf(0.0, _jump_buffer - dt)
    _landing = maxf(0.0, _landing - dt)
    var stride := &"run" if sprint else &"walk"
    if _pose == DUCK:
        stride = &"crouch_walk"
    elif _pose == PRONE:
        stride = &"crawl_back" if _reverse_crawl else &"crawl"
    var lateral:=footwork.stride
    if jog and not sprint and lateral==&"" and _pose==HEIGHT and not direction.is_zero_approx() and _anim.has_animation(&"ref_060"):
        lateral=&"ref_060"
    var previous_stride:=choices.original(_anim.current_animation)
    if direction==Vector3.ZERO and previous_stride in FacingGait.CLIPS+FacingGait.DIAGONALS+FacingGait.CRAWLS:
        lateral=previous_stride
    if lateral!=&"":
        stride=lateral
        _links.cancel()
    var speed := footwork.pace(stride,footwork.target_speed(_anim,stride),dt)
    var accel := 24.0 if is_on_floor() else AIR_ACCEL
    var previous := Vector3(velocity.x, 0.0, velocity.z)
    if is_on_floor() and _pose == HEIGHT and not sprint and previous.length() < RUN_THRESHOLD:
        accel = 13.0
    if office and _court_jump and air_link.armed and _jump==JUMP:
        var pace:=surfaces.stairs.jump_pace(self,direction,WALK_LEAP_SPEED)
        if pace>speed and is_on_floor() and choices.quick:
            # Keep the normal walk response during the short takeoff.
            accel=maxf(accel,WALK_ACCEL)
        # Apply the remaining forward push on the last grounded tick.
        # The ordinary brake and collision sweep still cap this velocity.
        if _takeoff>0. and _takeoff<=dt and pace>0. and previous.dot(direction)>=0.:
            accel=maxf(accel,(pace-previous.dot(direction))/dt)
        speed=maxf(speed,pace)
    var desired: Vector3 = _links.steer(direction * speed)
    if choices.quick and is_on_floor() and _pose==HEIGHT and _takeoff<=0. and _landing<=0.:
        # The original REF02 strafes instead of following a recorded arc.
        # Keep the real turn for the pose, but steer the capsule immediately.
        desired=direction*speed
        var braking:=direction.is_zero_approx() or previous.dot(direction)<-.05
        if previous.length()>RUN_THRESHOLD or sprint:
            accel=41. if braking else 30.
        else:
            accel=28. if braking else WALK_ACCEL
    if _jump != JUMP and (_takeoff > 0.0 or not is_on_floor()):
        # Releasing W on the takeoff frame must not turn a running jump into
        # a vertical jump. Allow steering while preserving launch momentum.
        accel = 4.6 if direction != Vector3.ZERO else 0.92
        if direction != Vector3.ZERO:
            var launch := WALK_LEAP_SPEED if _jump == LEAP_LEFT or _jump == LEAP_RIGHT else speed
            desired = direction * maxf(launch, previous.length())
    if _carry_fall:
        # Keep launch momentum until contact unless the player steers.
        accel=0. if direction.is_zero_approx() else 4.6
    if practice.recovering:
        accel=3.75 if direction.is_zero_approx() else 6.3
    var horizontal := previous.move_toward(desired, accel * dt)
    var reach:=float(_reach.ground)
    if _pose==PRONE:
        reach=_reach.reverse if _reverse_crawl else _prone_clearance()
    elif _jump!=JUMP and (_takeoff>0. or not is_on_floor() or _landing>0.):
        reach=_reach.leap
    elif lateral!=&"":
        reach=maxf(reach,float(_reach.get(lateral,.85*body_scale)))
    if air_link.active:
        horizontal=air_link.next_velocity(self,global_position,velocity,dt)
    else:
        horizontal=_route.guard(horizontal,dt,reach,_pose==PRONE)
    velocity.x = horizontal.x
    velocity.z = horizontal.z
    if _takeoff > 0.0:
        _takeoff = maxf(0.0, _takeoff - dt)
        if _takeoff <= 0.0:
            # Match the full flight clip. Only the controller translates the body.
            surfaces.stairs.supported=false
            var flight := _anim.get_animation(_jump[1]).length
            velocity.y=COURT_IMPULSE*sqrt(body_scale)+COURT_GRAVITY*dt*.5 if _court_jump else (flight+dt)*GRAVITY*.5
    velocity.y-=jump_gravity()*dt
    # Keep floor snap on level ground without pushing the sole through
    # the plane. Retain gravity on the very first step off a ledge.
    if is_on_floor() and velocity.y<0. and get_floor_normal().y>.99999:
        if is_finite(perception.level_crossing(global_position,velocity*dt)):velocity.y=0.
    if office and surfaces.stairs.supported and _takeoff>0.:
        # Keep the planted height through the takeoff frames.
        velocity.y=0.
        motor.slide()
    elif office and _pose==HEIGHT and _takeoff<=0. and velocity.y<=0. and (is_on_floor() or surfaces.stairs.supported) and not air_link.armed and not air_link.active:
        surfaces.stairs.walk(self,dt,&"Walk")
    elif _air_time>0. and velocity.y<0.:
        motor.descend(dt)
    else:
        motor.slide()
    if not is_on_floor() and not (office and surfaces.stairs.supported):
        _links.cancel()
        if _air_time<=0.:
            _air_peak=global_position.y
            if choices.chained and not air_link.active and not air_link.armed:
                _selected_jump=choices.selected.jump=="company"
                if velocity.y<0. and not _carry_fall and not practice.recovering and not _bridge.starting():
                    # The last walking tick can precede a drop by several
                    # round-edge contacts. Sample the actual outgoing pose.
                    _bridge.capture(_anim,.115,false,true)
        _air_peak=maxf(_air_peak,global_position.y)
        _air_time += dt
        if not air_link.airborne(self,dt,desired,AIR_ACCEL if _jump==JUMP else accel,reach):
            var quick_jump:=_court_jump and air_link.armed
            if office and quick_jump and _jump==JUMP:
                var remaining:=surfaces.stairs.landing_time(self,dt)
                if is_finite(remaining):
                    # Lower the feet before contact. The compression clip
                    # itself only advances once the capsule has landed.
                    if _anim.current_animation!=Choices.CHANNELS.jump[JUMP[2]]:
                        _bridge.capture(_anim,maxf(.068,remaining+dt),false,true)
                    _play(JUMP[2],"准备落地",0.)
                    _clip_tick=0.
                    return
            var ascend:=.24*sqrt(body_scale) if _jump==JUMP else .065
            if not quick_jump or _air_time>=ascend:
                _play(_jump[1],_jump_label("腾空"),.095 if quick_jump else .018)
        return
    if _carry_fall:
        # A shallow drop can touch before the flip-to-fall blend ends.
        _bridge.capture(_anim,.115,false)
        _carry_fall=false
    if _air_time>0. and (air_link.active or air_link.armed):
        air_link.land(self)
    if _air_time > 0.10:
        # Match REF02's roll on a high fall only when the destination can
        # really support the entire move. Player input has priority.
        var drop:=_air_peak-global_position.y
        if choices.chained and drop>=ref_links.RULES.roll_drop and _pose==HEIGHT and _next_window<=0. and _jump_buffer<=0. and not direction.is_zero_approx():
            _facing=direction
            var interrupted:=_blocked
            _begin(&"roll")
            if _action!=&"":
                _air_time=0.
                _jump=JUMP
                practice.recovering=false
                _advance_action(dt)
                return
            _blocked=interrupted
        if practice.recovering:
            _bridge.capture(_anim,.14,false)
            practice.recovering=false
        _landing = _anim.get_animation(_jump[2]).length
        if choices.chained and _selected_jump:
            _landing=.37 if direction.is_zero_approx() else .296
    _air_time = 0.0
    if _takeoff > 0.0:
        return
    var travel := Vector2(get_real_velocity().x, get_real_velocity().z).length()
    var moving := travel > 0.045
    # Once a landing has yielded to a step it must never restart if the
    # player releases movement while the landing tail is still buffered.
    if moving and _landing<=.17:
        _landing=0.0
    var rate := clampf(travel / speed, 0.0, 1.25)
    if _pose==DUCK or _pose==PRONE:
        # Match the distance actually travelled, including acceleration and
        # wall braking. _play converts this to the selected recording once.
        var recorded:float=_anim.get_animation(stride).get_meta("speed_mps")
        rate=travel/(recorded*fit.ratio)
    # A reversal crosses zero speed while the direction key is still held.
    # Entering idle for that single tick discards the planted forearm phase.
    if _pose==PRONE and footwork.enabled and not moving and (direction.is_zero_approx() or _route.braking) and _anim.has_animation(&"ref_027"):
        _play(&"ref_027","俯卧待机",.20)
        return
    if lateral!=&"" and _landing<=0.:
        # A reversal crosses zero speed for a tick. Keep the incoming phase
        # while held instead of blending to idle and starting the step twice.
        if moving or direction!=Vector3.ZERO and not _route.braking:
            _play(stride,_anim.get_animation(stride).get_meta("title"),footwork.blend_time(),rate)
        elif _pose==DUCK:
            _play(&"crouch_idle","半蹲",.16)
        else:
            _play(&"idle","站立",.14)
        return
    var intent:=Vector3.ZERO if _route.braking else direction
    if _pose == HEIGHT and _landing <= 0.0 and _links.update(self,dt,previous,intent,travel,sprint):
        return
    if _landing > 0.0:
        var land_rate:=_anim.get_animation(_jump[2]).length/.37 if choices.chained and _selected_jump and _jump==JUMP else 1.
        _play(_jump[2], _jump_label("落地"), .055 if choices.chained else .02,land_rate)
    elif _pose == PRONE:
        var label: String="匍匐后退" if _reverse_crawl else "匍匐前进"
        _play(stride, label if moving else "匍匐", 0.14 if _anim.current_animation in [&"crawl",&"crawl_back"] else 0.035, rate if moving else 0.0)
    elif _pose == DUCK:
        _play(&"crouch_walk" if moving else &"crouch_idle", "蹲行" if moving else "下蹲", 0.18, rate if moving else 1.0)
    elif not moving:
        # Three complete standing cycles before looking around. Looking
        # never owns input or turns the camera, and stops in facing mode.
        if direction==Vector3.ZERO and not footwork.enabled and _route.clip==&"":
            if _anim.current_animation==&"look":
                return
            _quiet+=dt
            if _quiet>=3.*_anim.get_animation(&"idle").length:
                _play(&"look","环顾",.14)
                return
        else:
            _quiet=0.
        _play(&"idle", "站立")
    else:
        # 松开 Shift 后让支撑腿完成减速，不让步行以数倍速启动。
        var running := sprint or travel > 1.25 * float(_anim.get_animation(&"walk").get_meta("speed_mps"))
        if choices.chained and not sprint and previous_stride in [&"ref_060",&"ref_060_old",&"walk"]:running=false
        var moving_clip := &"run" if running else &"walk"
        var recorded_speed := float(_anim.get_animation(moving_clip).get_meta("speed_mps"))
        _play(moving_clip, "奔跑" if running else "行走", 0.13, travel / recorded_speed)


func sprint_clip() -> StringName:
    # Keep older local banks playable while the optional extra take is baking.
    var key:=choices.sprint()
    return key if _anim.has_animation(key) else &"run"


func _play(clip: StringName, label: String, blend := 0.13, rate := 1.0) -> void:
    var canonical:=clip
    # Preserve the physical time of a start, a stop or a jump when its
    # animation changes. Never retime a ballistic path or another action.
    if clip in JUMP:
        if _selected_jump:
            clip=Choices.CHANNELS.jump[clip]
    elif clip==&"run":
        clip=sprint_clip()
        if label=="奔跑":
            label="公司冲刺" if clip==&"ref_010" else ("跑酷冲刺" if clip==&"parkour_run" else "常规奔跑")
        # The acceleration records end on the ACCAD cycle. Preserve the
        # support phase and mix the shoulders into the alternate take.
        if clip!=&"run" and blend==0.:
            blend=.095
    elif clip in [&"walk_turn",&"run_turn"] and choices.selected.turn=="company":
        clip=&"ref_013" if _links.left_turn() else &"ref_014"
    else:
        clip=choices.loops.get(clip,clip)
    if clip!=canonical and canonical!=&"run":
        var src:=_anim.get_animation(canonical)
        var dst:=_anim.get_animation(clip)
        if src.loop_mode==Animation.LOOP_NONE or canonical in JUMP:
            rate*=dst.length/src.length
        elif src.get_meta("speed_mps",0.)>0. and dst.get_meta("speed_mps",0.)>0.:
            rate*=float(src.get_meta("speed_mps"))/float(dst.get_meta("speed_mps"))
        if canonical==&"ref_060":
            label="旧版慢跑"
    if canonical!=&"idle":
        _quiet=0.
    action_label = label
    if _anim.current_animation != clip:
        # 三种跑姿按步相切换。
        var gaits := [&"walk", &"run", &"parkour_run", &"ref_060", &"crouch_walk"]+FacingGait.CLIPS+FacingGait.DIAGONALS
        var previous:=choices.original(_anim.current_animation)
        var sync := canonical in gaits and previous in gaits
        var phase := _anim.current_animation_position / _anim.current_animation_length if sync else 0.0
        if canonical in gaits and not sync and (previous in [TAKE_LEFT[2],TAKE_RIGHT[2],LEAP_LEFT[2],LEAP_RIGHT[2],JUMP[2]] or not _anim.current_animation.is_empty() and _anim.get_animation(_anim.current_animation).loop_mode == Animation.LOOP_NONE):
            # 以落地时在前的脚接下一步。不给另一只脚强行跳回第 0 帧。
            phase = 0.0 if _left_leads() else 0.5
            blend = 0.165
            sync = true
        # A pose bridge already owns the outgoing rotation and translation.
        # Mixing the previous take again would change the offset on frame two.
        if choices.quick and (canonical in gaits or canonical==&"idle") and _pose==HEIGHT and _landing<=0. and not _bridge.busy():
            blend=minf(blend,.085 if sync else .07)
        # Native clip blending can only recover from the carrier. When
        # landing was replaced, start recovery from the displayed bones.
        var custom_landing:bool=assembly.current.get("cell","")=="land" and assembly.current.clip!=assembly.current.carrier
        if (choices.chained or custom_landing) and not _bridge.starting() and not _anim.current_animation.is_empty():
            var outgoing:=_anim.current_animation
            if _action==&"" and (_anim.get_animation(outgoing).loop_mode==Animation.LOOP_NONE or outgoing in [&"ref_060",&"ref_060_old"]):
                if canonical in gaits or canonical in [&"idle",&"crawl",&"crawl_back",&"ref_027",&"crouch_idle"]:
                    _bridge.capture(_anim,ref_links.FLOW.RECOVERY_FADE.get(outgoing,.11),false)
            elif _action!=&"" and _goal>0. and _pose!=PRONE and not _bridge.busy():
                _bridge.capture(_anim,.16 if _goal==DUCK else .105,false,_goal==DUCK)
        if canonical in FacingGait.PRONE_LOOPS and previous in FacingGait.PRONE_LOOPS:
            if canonical!=&"ref_027":
                phase=FacingGait.support_phase(_anim,clip)
                sync=true
            _bridge.capture_limbs(_anim,.13)
        _anim.play(clip, 0. if _bridge.starting() else blend)
        if sync:
            _anim.seek(phase * _anim.current_animation_length, false)
    _anim.speed_scale = rate


# The link consumes input only. The ordinary route still decides whether
# the landing roll fits, and a rejection leaves the front flip in control.
func _request_roll(dt:float) -> void:
    var request:=roll_link.request(_key,_elapsed,dt)
    if request!=RollLink.Request.PASS:
        _key=0
        if request==RollLink.Request.LATE:
            _next_key=KEY_V
            _next_window=_duration-_elapsed+.05
            recent.roll_event("ground_buffer",_elapsed)
        else:
            recent.roll_event("queued",_elapsed)
    if roll_link.queued:hint="触地后接滚翻"
    if not roll_link.consume(_elapsed,dt):return
    var at:=_elapsed
    _begin(&"landing_roll")
    if _action==&"landing_roll":
        recent.roll_event("entered",at)
    else:
        hint="前方空间不足，收势落地"
        recent.roll_event("blocked",at,_obstruction if _obstruction!="" else hint)


func _begin(move: StringName) -> void:
    var running:=_is_running()
    if move==&"frontflip" and choices.chained and _anim.current_animation in [&"ref_060",&"ref_060_old"] and _ground_speed()>1.95:
        running=true
    if RUN_VARIANTS.has(move) and running:
        move = RUN_VARIANTS[move]
    var intent:=""
    if move in [&"frontflip",&"run_frontflip"]:intent="frontflip"
    elif move in [&"backflip",&"run_backflip"]:intent="backflip"
    elif move in SideFlip.TAKES:intent=SideFlip.INTENT
    move=choices.action(move,running,_left_leads())
    move=ref_links.take(self,move,running)
    if intent!="":
        var refusal:=choices.cells.refusal(intent,_cell_entry(running),move)
        if not refusal.is_empty():
            recent.flip_request(self,move)
            _deny_cell(refusal)
            return
    var assembled:=intent=="frontflip" and not choices.cells.sources.is_empty()
    if assembled:move=assembly.begin(self,intent,[move])[0]
    var flight: FlipFlight
    var checked:=false
    if not _anim.has_animation(move):
        _blocked=.76
        return
    var clip:=_anim.get_animation(move)
    if move in RefMoves.GROUND or move in ROLLS:
        var ground:=FlipFlight.new()
        if ground.ground_track(self,clip,Basis(Vector3.UP,atan2(_facing.x,_facing.z)),move in RefMoves.DODGE):
            flight=ground
        elif move in RefMoves.GROUND and not GroundPatch.grounded_path(self,clip,_facing,body_scale):
            _blocked=.76
            _obstruction="移动路径缺少连续支撑"
            return
    if move.contains("flip") or move.ends_with("moon_twist") or move in RefMoves.FLIPS:
        recent.flip_request(self,move)
        flight=FlipFlight.new()
        ref_links.plan(self,move,flight)
        var arc:Dictionary=choices.cells.turn_span(move)
        var facing:=Basis(Vector3.UP,atan2(_facing.x,_facing.z))
        if flight.matched() or (intent=="sideflip" and clip.has_meta("clearance_frames")):
            var side_route:=SideRoute.new()
            flight=side_route.resolve(self,move,clip,facing,arc,flight)
            recent.side_attempts(side_route.plan,flight)
            if not flight:
                _obstruction=side_route.plan.reason
                _blocked=.76
                return
            checked=true
        elif not flight.plan(self,clip,facing,RADIUS*fit.ratio,arc):
            if surfaces.grip.try_jump(self,_facing*signf(flight._along.z),flight.terrain.hurdle):return
            _obstruction=flight.terrain.cause if flight.terrain.cause!="" else "落点过窄或落差过大"
            _blocked=.76
            return
        if not checked and not flight.terrain.active and not clip.has_meta("obstacle_profile") and flight.drop==0. and flight.entry==0. and not flight.stride:
            flight=null
    if not checked and not _route.can_play(clip,_facing,flight,move==&"wall_rebound"):
        if flight and surfaces.grip.try_jump(self,_facing*signf(flight._along.z),flight.terrain.hurdle):return
        if flight and flight.terrain.cause!="":_obstruction=flight.terrain.cause
        elif not flight and (intent=="sideflip" or move in RefMoves.GROUND or move in ROLLS):_obstruction=_route.obstruction(clip)
        _blocked = 0.76
        return
    # A refused V must leave the current landing segment untouched.
    if not assembled:assembly.clear()
    _blocked = 0.0
    _reach_buffer = 0.0
    _links.cancel()
    air_link.clear()
    _action = move
    _action_running=running
    _action_rate=float(clip.get_meta("play_rate",1.))
    if choices.chained and move in [&"ref_021",&"ref_022"]:
        _action_rate=clip.length/.32
    if move in [&"ref_032",&"ref_033"]:
        _action_rate=clip.length/(.66 if move==&"ref_032" else .67)
    if flight and not flight.terrain.glance_heading.is_zero_approx():
        _facing=flight.terrain.glance_heading
    _flight=flight
    ref_links.begin(self,move)
    _start = global_position
    _axis = _facing
    _elapsed = 0.0
    _landing = 0.0
    _approach = 0.0
    velocity = Vector3.ZERO
    _duration = _anim.get_animation(move).length
    roll_link.begin(move,clip,flight!=null and flight.open_end)
    _grip_time = float(_anim.get_animation(move).get_meta("brace_frame",-1.0))/60.
    # 一次动作使用同一条轨迹。空中换体型不会造成根节点跳变。
    _path = _anim.get_animation(move).get_meta("trajectory",PackedVector3Array())
    if move in ROLLS:
        _set_height(1.05)
    hint = ""


func _finish_action() -> void:
    if _action in ROLLS:
        var target:=DUCK if _action==&"ref_065" else HEIGHT
        _set_height(target if _fits(target) else (DUCK if _fits(DUCK) else PRONE))
    ref_links.finish()
    _action_rate=1.
    _action_running=false
    _action = &""
    _flight=null
    roll_link.clear()
    _exit_pace=0.
    _braced=false
    _grip_time=-1.0
    _goal = 0.0
    _rise_jump = false
    _approach_run = false
    _backward = false
    _path = PackedVector3Array()
    _approach = 0.0
    velocity = Vector3.ZERO


func _leave_flip(speed:Vector3,falling:bool,hit:KinematicCollision3D=null) -> void:
    recent.flip_exit(self,falling,hit)
    # Contact and the animation clock can disagree (a disappearing floor,
    # or a moving prop). Use only velocity here; this tick already moved.
    _launch_plane=_start.y
    _air_peak=maxf(_launch_plane,position.y)
    _finish_action()
    _jump=JUMP
    _selected_jump=choices.selected.jump=="company"
    _carry_fall=falling
    _next_window=0.
    _air_time=.11
    _bridge.capture(_anim,.135,false)
    _play(JUMP[1],"腾空下落" if falling else "遇阻收势",.0)
    _clip_tick=0.
    # move_and_collide does not refresh is_on_floor(). Do not let a
    # snap back onto the old ledge erase the velocity at this handoff.
    motor.slide(0.)
    velocity=speed
    velocity.y=minf(velocity.y,-.45)

func _advance_action(dt: float,grip := false) -> void:
    if _approach > 0.0:
        if _action==&"wall_rebound" and _approach<.075:
            # Keep the current stride for a correction of a few centimetres.
            pass
        elif _backward and _pose == HEIGHT:
            if _approach > 0.075 or _anim.current_animation == &"backstep":
                _play(&"backstep","后退调整",0.055)
        else:
            var step := &"run" if _approach_run else &"walk"
            _play(&"crouch_walk" if _pose == DUCK else step, "调整站位", 0.06)
        var advance := (_start - global_position) * minf(dt / _approach, 1.0)
        _approach = maxf(0.0, _approach - dt)
        if _goal==PRONE:
            # Make room for the forearms by stepping along the ground.
            # A walkable hill is support, not an obstruction behind us.
            var stride:=advance.slide(Vector3.UP)
            var support:Dictionary=perception.ground(global_position+stride,.11,.13,cos(floor_max_angle))
            if not support.is_empty():
                stride.y=preload("res://library/links/grade.gd")._seat(support,RADIUS*fit.ratio)-global_position.y
                if not motor.advance(stride):
                    if _approach<=0.:
                        motor.settle()
                        _start=global_position
                    return
            _finish_action()
            _obstruction="后方没有安全的匍匐准备空间"
            _blocked=.76
        elif motor.move(advance):
            _finish_action()
        return
    if _braced:
        if grip:
            hint="松开 F  落地     空格  撑回台面"
            return
        _braced=false
        _bridge.capture(_anim,.085)
        _play(_action,_anim.get_animation(_action).get_meta("title"),0.)
        _anim.seek(_elapsed,false)
    if _elapsed == 0.0:
        var title: String = RefMoves.label(_action,_anim.get_animation(_action).get_meta("title", _action))
        var blend := 0.10 if _action.begins_with("run_") else 0.075
        # Keeping a flight plan for contact checks must not freeze the
        # outgoing running pose. Let an intact local take crossfade from
        # the live gait. A cut-in or a reference link has its own clock.
        if (_flight and _flight.entry>0.) or _action==&"wall_rebound" or _action.begins_with("ref_"):
            _bridge.capture(_anim,ref_links._blend,false)
            if _flight and not _flight.grounded:ref_links.plant.begin_load(self)
            blend=0.
        elif _flight and _flight.backwards() and not _action.begins_with("run_"):
            # Speed can drop to zero before the arms stop swinging.
            # Cross the reversal in skeleton space, finishing before push.
            _bridge.capture_limbs(_anim,minf(.18,_flight.push/maxf(.01,_action_rate)))
            blend=0.
        elif _flight and _action.begins_with("run_"):
            # Start the path on this tick and finish the gait blend before push-off.
            blend=minf(.20,_flight.push/maxf(.01,_action_rate))
        if _action==&"landing_roll":
            if choices.chained and _anim.current_animation in Choices.FRONT:
                _bridge.capture(_anim,.125,false)
                blend=0.
            else:blend=.027
        if _action==&"ledge_recover":
            _bridge.capture(_anim,.075)
            blend=0.
        if _goal > 0.0 and _pose == PRONE:
            blend = 0.165
        if _flight and _flight.terrain.active and _flight.terrain.title!="":
            title+=" · "+_flight.terrain.title
        _play(_action, ("高台"+title) if _flight and _flight.drop>0. else title, blend)
        if _flight and _flight.entry>0.:
            _elapsed=_flight.entry
            _anim.seek(_elapsed,false)
    var prev := _elapsed / _duration
    var catch_edge:=grip and _elapsed<_grip_time and _elapsed+dt>=_grip_time
    var next:=_flight.advance(_elapsed,dt*_action_rate) if _flight else _elapsed+dt*_action_rate
    _clip_tick=next-_elapsed
    _elapsed = minf(next, _duration)
    if catch_edge:
        _elapsed=_grip_time
    if _duration - _elapsed < 0.00001:
        _elapsed = _duration
    var t := _elapsed / _duration
    # 使用相邻帧位移，遇墙损失的路程不在后续帧补回。
    var active:=_anim.get_animation(_action)
    var mobile:=_goal>0.0 and active.has_meta("outgoing")
    if mobile:
        if _held != Vector3.ZERO:
            _facing = footwork.facing
        var first := footwork.target_speed(_anim,active.get_meta("incoming"))
        var last := footwork.target_speed(_anim,active.get_meta("outgoing"))
        var mix := smoothstep(0.0, 1.0, t)
        var pace := lerpf(first,last,mix)
        velocity = _route.guard(_held * pace,dt,_reach.ground) + Vector3.DOWN * GRAVITY * dt
        motor.slide()
    var motion := _trajectory(t) - _trajectory(prev)
    var horizontal := _axis * motion.z + Vector3.UP.cross(_axis) * motion.x
    var interruptible:=(active.has_meta("obstacle_profile") and (_action.contains("flip") or _action in RefMoves.FLIPS)
        or (_flight!=null and (_flight.adapted_side() or _flight.terrain.grade.active)))
    var delta:=horizontal+Vector3.UP*motion.y
    if _flight and _flight.braked:
        if not perception.has_floor(global_position):
            _leave_flip(Vector3.ZERO,true)
            return
        delta=Vector3.ZERO
    var hit:=motor.advance(delta)
    if interruptible and hit:
        # Near touchdown, let the remaining vertical sweep reach the
        # floor even when a wall has taken the last horizontal step.
        # At 30 Hz the final sample can still be a full tick from contact.
        # Only keep the landing when the vertical sweep finds support.
        var landing_window:=maxf(.025,_clip_tick+.00001)
        var settling:bool=_flight and not _flight.grounded and _elapsed>=_flight.touch-landing_window and absf(hit.get_normal().y)<.2
        if settling and delta.y<0.:motor.move(Vector3.UP*delta.y)
        if settling and perception.has_floor(global_position):
            _flight.braked=true
            recent.flip_exit(self,false,hit)
            motor.settle()
        else:
            _leave_flip((delta/dt).slide(hit.get_normal()),false,hit)
            return
    if interruptible and _flight and not _flight.grounded and prev*_duration<_flight.touch and _elapsed>=_flight.touch:
        if not perception.has_floor(global_position):
            var v:Vector3=_flight.exit_velocity()*_action_rate
            _leave_flip(Basis(Vector3.UP,atan2(_axis.x,_axis.z))*v,true)
            return
    if catch_edge:
        _braced=true
        _play(&"ledge_brace","扶边停留",0.0)
        hint="松开 F  落地     空格  撑回台面"
        return
    if ref_links.resume(self,dt):
        return
    if t < 1.0 and not ref_links.ready(self,t):
        return
    var completed := _action
    var handoff:=ref_links._active
    ref_links.handoff(self)
    var keep_run:=_action_running and (completed in Choices.FRONT or completed==&"ref_045")
    var carry := velocity
    if _goal > 0.0:
        _set_height(_goal)
        if _rise_jump:
            _jump_buffer = 0.15
    # Keep the corrected pose on the very last tick. A gait transition can
    # then blend out from the actual wrist position instead of the raw take.
    if _flight and _flight.terrain.sides.adjusted() and not _bridge.starting():
        _bridge.capture(_anim,.11,false)
    _finish_action()
    _jump = JUMP
    _air_time = 0.0
    motor.settle()
    if mobile:
        velocity = carry
        if _held != Vector3.ZERO:
            var after:=StringName(active.get_meta("outgoing"))
            # A recorded exit phase is meaningful only in its source loop.
            # Match the incoming legs *before* changing the live player.
            var phase:float=active.get_meta("gait_phase")
            var loop:StringName=choices.loops.get(after,after)
            if loop!=after and after==&"crouch_walk":
                phase=FacingGait.support_phase(_anim,loop,true)
                _bridge.capture(_anim,.18,false,true)
            _play(after,_anim.get_animation(after).get_meta("title"),0.0)
            _anim.seek(phase*_anim.current_animation_length,false)
    elif completed.ends_with("_down") or completed==&"ledge_recover" or completed.ends_with("roundoff_backflip") or completed.ends_with("moon_twist"):
        # The last pose already faces back. Move its half-turn from the
        # skeleton to the model without blending through a second half-turn.
        var previous:=(_anim.get_parent() as Skeleton3D).global_transform
        _facing = -_axis
        _model.rotation.y = atan2(_facing.x, _facing.z)
        if completed.ends_with("roundoff_backflip") or completed.ends_with("moon_twist"):
            _bridge.capture_rebased(_anim,previous)
        _play(&"idle", "站立", 0.0)
    elif completed.ends_with("_drop"):
        _landing = _anim.get_animation(&"jump_land").length
    elif completed in [&"ref_slide",&"ref_065"] and _held.dot(_axis)>.75:
        velocity = _held * minf(1.4,footwork.target_speed(_anim,&"crouch_walk" if _pose==DUCK else &"walk"))
    elif (keep_run or completed in [&"run_vault",&"run_roll",&"run_frontflip",&"landing_roll"]) and _held.dot(_axis) > 0.75:
        # Carry the last running step into the gait without moving twice.
        var speed: float = _anim.get_animation(&"run" if _sprint else &"walk").get_meta("speed_mps")
        velocity = _held * speed
    if handoff and _pose==HEIGHT and not mobile and not _held.is_zero_approx() and is_on_floor():
        var kind:=ref_links.family(completed)
        if kind in [&"Vault",&"Mantle",&"Slide",&"Roll",&"FrontFlip",&"BackFlip",&"Cartwheel",&"Aerial",&"Dodge"]:
            var speed:float=_anim.get_animation(&"run" if _sprint else &"walk").get_meta("speed_mps")
            velocity=_held*(speed*ref_links.pace(kind) if _sprint else speed)
    _exit_pace=Vector2(velocity.x,velocity.z).length()


func _trajectory(t: float) -> Vector3:
    if _flight:
        return _flight.sample(t*_duration)
    return MotionPath.sample(_path,t)


func _process(delta: float) -> void:
    if not _model or inspecting:
        return
    _camera.follow(self,delta)


func camera_height() -> float:
    return _camera.height_for(self)


func _cache_panels() -> void:
    # 场地使用静态箱体。缓存包围盒后，渲染帧只需做线段相交检测。
    for group in [&"wall", &"vault", &"tunnel", &"ref_climb", &"ref_run", &"ref_step", &"office_panel"]:
        for body: Node3D in get_tree().get_nodes_in_group(group):
            for child in body.get_children():
                if child is CollisionShape3D and child.shape is BoxShape3D:
                    var size: Vector3 = child.shape.size
                    _panels[body] = child.global_transform * AABB(-size * 0.5, size)


func _fade_panels(dt: float) -> void:
    _camera.fade_panels(self,dt)


func _restore_panels() -> void:
    _camera.restore_panels()
