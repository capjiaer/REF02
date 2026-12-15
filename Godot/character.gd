extends CharacterBody3D

# Godot uses metres. REF02 faces local +Z. The pivot and the body collider do not
# inherit any of the animated transforms, including the somersaults.
const GRAVITY := 18.0
const JUMP_SPEED := 6.45
const DEFAULT_DISTANCE := 3.85
const DEFAULT_PITCH := -0.17
const MAX_RADIUS := 20.4
const STAND := 0
const CROUCH := 1
const PRONE := 2
const POSTURE_HEIGHT := [1.68, 1.085, 0.54]
const Motion = preload("res://library/movement.gd")
const Course = preload("res://library/traversal.gd")
const STATIONS := [
    Vector3(0,0.015,6.5),
    Vector3(-9.2,0.015,1.7),
    Vector3(-6.0,0.015,-5.55),
    Vector3(5.0,0.015,8.0),
    Vector3(9.5,0.015,8.0),
    Vector3(7.0,0.015,0.7),
    Vector3(-10.46,0.015,11.55),
    Vector3(-12.54,0.015,11.55),
    Vector3(-6.0,3.689,-8.91),
    Vector3(16.55,.015,-8.50),
    Vector3(7.0,.015,-11.64),
    Vector3(12.,.015,-5.36),
    Vector3(15.40,.015,-8.50),
    Vector3(-16.56,.615,-10.0),
    Vector3(-11.84,.015,-7.80),
    Vector3(2.52,.015,4.5),
    Vector3(11.98,.015,4.5)
]
const BINDINGS := {
    &"left": [KEY_A, KEY_LEFT], &"right": [KEY_D, KEY_RIGHT],
    &"forward": [KEY_W, KEY_UP], &"back": [KEY_S, KEY_DOWN],
    &"sprint": [KEY_SHIFT], &"jump": [KEY_SPACE], &"vault": [KEY_E],
    &"crouch": [KEY_C], &"prone": [KEY_Z], &"turn": [KEY_Q],
    &"flip_forward": [KEY_F], &"flip_back": [KEY_G],
    &"roll": [KEY_X], &"slide": [KEY_CTRL], &"dance": [KEY_T],
    &"free_orbit": [KEY_ALT]
}
# Character is the humanoid controller. It receives a profile, never an imported
# GLB node path. Only the local instance is allowed to read the input devices.
@export var profile: Resource = preload("res://library/profiles/humanoid.tres")
@export var local_player := false
@export var preset_name := "player"
var WALK: float
var RUN: float
var model: Node3D
var animator: AnimationPlayer
var skeleton: Skeleton3D
var compare_jog := false
@onready var orbit: Node3D = $Orbit
@onready var boom: SpringArm3D = $Orbit/Boom
@onready var camera: Camera3D = $Orbit/Boom/Camera
@onready var collider: CollisionShape3D = $Collider

@export_range(0.0005, 0.009, 0.0001) var sensitivity := 0.0032
var show_bones := false
var show_volumes := false
var show_help := true
var show_timing := false
var speed := 0.0
var clip: StringName = &"Idle"
var stance := STAND
var action: StringName = &""
var hint := ""
var bodies: Array[Node3D] = []
var _notice := ""
var _notice_time := 0.0
var _distance := DEFAULT_DISTANCE
var _jump_buffer := 0.0
var _coyote := 0.0
var _clock := 0.0
var _duration := 0.0
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _direction := Vector3.ZERO
var _wall_normal := Vector3.ZERO
var _wall_center := Vector3.ZERO
var _wall_width := 0.0
var _wall_top := 0.0
var _base_yaw := 0.0
var _arrival_stance := CROUCH
var _turn_timer := 0.0
var _previous_run := Vector3.ZERO
var _reverse_cooldown := 0.0
var _fallback_idle := 0.0
var _stride_timer := 0.0
var _stance_timer := 0.0
var _wall_low := 0.0
var _wall: StaticBody3D
var _wall_right := false
var _wall_delay := 0.0
var _pending_land := 0.0
var _last_safe := Vector3.ZERO
var _turn_sign := 1.0
const BODY = preload("res://library/fit/body_fit.gd")
const AIR = preload("res://library/links/air_path.gd")
const LINKS = preload("res://library/links/humanoid.tres")
const TUNING = preload("res://library/base/humanoid.tres")
const LABELS = preload("res://library/base/names_zh.gd")
var links = LINKS
var tuning = TUNING.duplicate(true)
var fit = BODY.new()
var flight = AIR.new()
var jump_flip=preload("res://library/links/jump_flip.gd").new()
var terrain=preload("res://library/links/terrain.gd").new()
var chooser=preload("res://traversal_choice.gd").new()
var queued_surface:Dictionary={}
var decision_options:=""
var decision_reason:=""
var stairs=preload("res://library/links/stairs.gd").new()
var step_roll=preload("res://library/links/step_roll.gd").new()
var sneak_roll=preload("res://library/links/sneak_roll.gd").new()
var _height_index := 3
var _arm_index := 1
var _air_grab := 0.0
var _jump_floor:=0.
var _jump_origin:=Vector3.ZERO
var _jump_vault_tapped:=false
var _ledge_miss:=""
var _jump_can_vault:=false
var _just_landed_above:=0.
var _air_choice_latched:=false
var _air_peak := 0.0
var _grab_from_air := false
var _queue: StringName = &""
var _fire: StringName = &""
var _mirror := false
var _entry := 1
var _next_pair := {}
var _flip_pending: StringName = &""
var _flip_timer := 0.0
var _waiting_for_foot := false
var use_matching := true
var use_momentum := true
var last_exit := ""
var _landing_plant:=false
var _plant_start:=Vector3.ZERO
var _plant_elapsed:=0.
var _plant_span:=.5
var last_pair := {}
var last_link := ""
var plant=preload("res://library/fit/plant.gd").new()
var foot_anchor := Vector3.ZERO
var foot_side := -1
var foot_weight := 0.0
var _locked_clock := 0.0
var _locked_time := 0.0
var _spiral_target := Vector3.ZERO
var _orbit_ref := Basis.IDENTITY
var _was_free := false
var jog_enabled := false
var menu_open := false
var _air_kind: StringName = &""
var _drop_speed := 0.0
var _marked_place := 0
var _pending_auto_roll := false
var _is_test := false

func _ready() -> void:
    WALK = profile.walk_speed
    RUN = profile.run_speed
    model = profile.new_model()
    add_child(model)
    animator = model.get_node("AnimationPlayer")
    skeleton = model.get_node("Skeleton3D")
    animator.add_animation_library(&"compare",preload("res://library/motions/compare.res"))
    _is_test = DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--test")
    tuning.transient = _is_test
    var size:Vector2=tuning.saved_body(preset_name,profile.height)
    tuning.select_preset(preset_name,size.x,size.y)
    set_process_input(local_player)
    set_physics_process(local_player)
    if local_player:
        chooser.attach(self)
        if not _is_test:get_window().title="CODEX-001 · REF02 跑酷试跑场 · 空中前后翻"
        camera.make_current()
        call_deferred("_capture_mouse")
    boom.add_excluded_object(get_rid())
    for key in BINDINGS:
        if InputMap.has_action(key):
            continue
        InputMap.add_action(key)
        for code in BINDINGS[key]:
            var event := InputEventKey.new()
            event.physical_keycode = code
            InputMap.action_add_event(key, event)
    collider.shape = collider.shape.duplicate()
    for item in skeleton.get_node("Skin").get_children():
        if item is MeshInstance3D:
            var mat := StandardMaterial3D.new()
            mat.albedo_color = Color("b2bdd3") if item.name == &"Body" else Color("374556")
            mat.roughness = 0.82
            mat.metallic = 0.025
            item.material_override = mat
    var close_launch:=preload("res://library/fit/short_takeoff.gd").new()
    close_launch.name="ShortTakeoff"
    close_launch.bind(self)
    fit.name="BodyFit"
    fit.bind(self)
    plant.name="FootPlant"
    plant.bind(self)
    bodies = preload("res://garment_contact.gd").bind_to(skeleton)
    _apply_dimensions(size.x,size.y)
    animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
    animator.play(profile.resolve(clip))
    animator.advance(0.0)
    if local_player: reset_player()

func _input(event: InputEvent) -> void:
    if menu_open: return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            _capture_mouse()
        elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
            _distance = maxf(1.55, _distance - 0.36)
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            _distance = minf(7.5, _distance + 0.36)
    elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        _look(event.screen_relative)
    elif event is InputEventKey and event.pressed and not event.echo:
        var key: int = event.physical_keycode
        if key >= KEY_1 and key <= KEY_9:
            reset_player(key - KEY_1)
            return
        match key:
            KEY_F4: reset_player(15)
            KEY_F5: reset_player(16)
            KEY_F6: reset_player(9)
            KEY_F7: reset_player(10)
            KEY_F8: reset_player(11)
            KEY_F9: reset_player(12)
            KEY_F10: reset_player(13)
            KEY_F11: reset_player(14)
            KEY_I: show_timing=not show_timing
            KEY_Y: cycle_height()
            KEY_U: cycle_reach()
            KEY_N:
                use_momentum=not use_momentum
                _say("助跑前翻 · 保留来速" if use_momentum else "对照模式 · 固定前翻距离")
            KEY_M:
                use_matching=not use_matching
                _say("自动选帧 · 匹配支撑脚" if use_matching else "对照模式 · 从第一帧直接混合")
            KEY_J:
                jog_enabled=not jog_enabled
                _say("向前移动 · 自然跑" if jog_enabled else "向前移动 · 步行")
            KEY_K:
                if action==&"":
                    tuning.choice=1-tuning.choice
                    _say(LABELS.text(tuning.variant(&"FrontFlip")))
                    tuning.save_settings()
            KEY_0: reset_player(_marked_place)
            KEY_P:
                compare_jog = not compare_jog
                if clip == &"Run": _play(&"Run",1.0,.12,true)
                _say("对比   旧版慢跑" if compare_jog else "010   跑酷冲刺")
            KEY_B: show_bones = not show_bones
            KEY_V:
                show_volumes = not show_volumes
                for col in bodies: col.visible = show_volumes
            KEY_R: reset_player()
            KEY_H: show_help = not show_help
            KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
            KEY_MINUS, KEY_EQUAL:
                sensitivity = clampf(sensitivity * (1.15 if key == KEY_EQUAL else 1.0 / 1.15), 0.0005, 0.009)
                _say("鼠标灵敏度   %d%%" % roundi(100 * sensitivity / 0.0032))

func _look(delta: Vector2) -> void:
    orbit.rotation.y = wrapf(orbit.rotation.y - delta.x * sensitivity, -PI, PI)
    boom.rotation.x = clampf(boom.rotation.x - delta.y * sensitivity, -1.24, 0.40)

func _capture_mouse() -> void:
    if not _is_test and get_window().has_focus():
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and local_player:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        if not _is_test:Engine.max_fps=12
    if what == NOTIFICATION_WM_WINDOW_FOCUS_IN and local_player and not _is_test:
        Engine.max_fps=60

func cycle_height() -> void:
    set_dimensions(fit.sizing.heights[(_height_index+1)%5],fit.reach_ratio)

func cycle_reach() -> void:
    set_dimensions(fit.height,fit.sizing.reach_ratios[(_arm_index+1)%3])

func set_dimensions(height_m: float, arm_ratio: float) -> bool:
    if stance!=STAND or action!=&"" or not is_on_floor():
        _say("请先站稳再调整体型")
        return false
    height_m=clampf(height_m,1.20,1.80)
    arm_ratio=clampf(arm_ratio,.90,1.10)
    if not _room(position,STAND,model.rotation.y,0,null,height_m/fit.sizing.reference_height):
        _say("这里空间不足，换个位置再调整")
        return false
    _apply_dimensions(height_m,arm_ratio)
    tuning.select_preset(preset_name,fit.height,fit.reach_ratio)
    _set_stance(stance)
    _distance=DEFAULT_DISTANCE*fit.factor
    _say("身高  %.2f 米     单臂  %.1f 厘米    站立抓沿  %.2f 米" % [fit.height,fit.arm_span()*100,fit.span])
    if local_player and tuning.save_settings()!=OK: _say("暂时无法保存体型",2.0)
    return true

func _apply_dimensions(height_m:float,arm_ratio:float) -> void:
    fit.configure(height_m,arm_ratio)
    _height_index=clampi(roundi((height_m-1.20)/.15),0,4)
    _arm_index=clampi(roundi((arm_ratio-.9)*10),0,2)

func reset_player(station := 0) -> void:
    _marked_place=station
    _queue=&""
    _fire=&""
    _air_grab=0
    _jump_can_vault=false
    _air_choice_latched=false
    _jump_floor=0.
    _just_landed_above=0.
    _jump_vault_tapped=false
    _flip_pending=&""
    _next_pair={}
    _mirror=false
    foot_side=-1
    foot_weight=0
    last_pair={}
    last_link=""
    last_exit=""
    _landing_plant=false
    jump_flip.clear()
    flight.stride.clear()
    flight.hurdle.clear()
    flight.grade.clear()
    terrain.clear()
    queued_surface={}
    decision_options=""
    decision_reason=""
    stairs.reset(self)
    step_roll.clear()
    _air_kind=&""
    _air_peak=STATIONS[station].y
    _drop_speed=0
    _pending_auto_roll=false
    _grab_from_air=false
    _was_free=false
    flight.active=false
    action = &""
    position = STATIONS[station]
    velocity = Vector3.ZERO
    model.rotation.y = PI
    orbit.rotation.y = PI if station in [8,10] else (PI*.5 if station==9 else 0.)
    if station in [12,13,15]:orbit.rotation.y=-PI*.5
    if station==16:orbit.rotation.y=PI*.5
    if station==15:_say("潜行台外侧    空格后点 E 翻上 1.42 米顶板",1.5)
    if station==16:_say("匍匐台外侧    空格后点 E 翻上 0.87 米顶板",1.5)
    if station==12:_say("背对楼梯    G 后翻上阶    S 后退",1.25)
    if station==13:_say("高阶    F 前翻    空格后按 E 接登台",1.25)
    if station==14:_say("楼梯侧面    跳到空中点 E 抓沿",1.4)
    if station==9:_say("楼梯    W 连续上阶    F 前翻上阶",1.25)
    if station==10:_say("普通平台    E 跃起登顶",1.25)
    if station==11:_say("普通台阶    E 跨上或扶沿登台",1.25)
    model.rotation.y = orbit.rotation.y+PI
    orbit.position.y = 1.04*fit.factor
    boom.rotation.x = -.36 if station==8 else DEFAULT_PITCH
    _distance = DEFAULT_DISTANCE*fit.factor
    boom.spring_length = _distance
    _jump_buffer = 0.0
    _coyote = 0.0
    _turn_timer = 0.0
    _fallback_idle = 0.0
    _previous_run = Vector3.ZERO
    _reverse_cooldown = 0.0
    if station<9:_notice_time = 0.0
    _clock = 0.0
    _wall = null
    _stride_timer = 0
    _stance_timer = 0
    _pending_land = 0
    _wall_delay = 0
    speed = 0.0
    _set_stance(STAND)
    _play(&"Idle", 1.0, 0.0, true)
    reset_physics_interpolation()

func _say(s: String, seconds := 1.4) -> void:
    _notice = s
    _notice_time = seconds

func _play(next: StringName, rate := 1.0, blend := 0.14, force := false) -> void:
    if next != clip or force:
        var gait := Motion.same_gait(next,clip)
        var phase := 0.0
        if gait and animator.is_playing():
            phase = animator.current_animation_position / maxf(animator.current_animation_length, 0.01)
        clip = next
        animator.speed_scale = 1.0
        var custom: float=tuning.get_value(next,"blend",-1.0)
        if custom>=0 and blend>0: blend=custom
        animator.play(_motion(next),blend)
        if gait:
            animator.seek(phase * animator.get_animation(_motion(next)).length, true)
    animator.speed_scale = rate*tuning.get_value(next,"rate",1.0)

func _motion(intent: StringName) -> StringName:
    if intent == &"Run" and compare_jog: return &"compare/Jog"
    var selected: StringName=fit.sizing.selection(fit.build,intent)
    var native: StringName = profile.resolve(selected if profile.supports(selected) else intent)
    var baseline: StringName=tuning.base_asset(selected,native)
    if profile.motions.has_animation(baseline):native=baseline
    if _mirror and intent in [&"FrontFlip",&"BackFlip",&"FrontFlipB"] and profile.motions.has_animation(str(native)+"_R"):
        native=StringName(str(native)+"_R")
    # A scissor over a fence needs the upright recovery even at walking
    # speed, so the back of the head does not fall onto the far edge.
    var use_flow:bool=flight.stride.active or (flight.hurdle.active and flight.hurdle.split) or (jump_flip.active and intent==&"FrontFlipB")
    if action==&"FrontFlip" and use_flow and profile.flow and profile.flow.has_animation(native):
        return StringName("flow/"+str(native))
    return native

func _set_stance(target: int) -> void:
    stance = target
    var shape := collider.shape as CapsuleShape3D
    if stance == PRONE:
        shape.height = 1.81*fit.factor
        shape.radius = 0.27*fit.factor
        collider.position.y = 0.27*fit.factor
        collider.rotation = Vector3(PI / 2.0, model.rotation.y, 0)
    else:
        shape.radius = 0.255*fit.factor
        shape.height = POSTURE_HEIGHT[stance]*fit.factor
        collider.rotation = Vector3.ZERO
        collider.position.y = shape.height / 2.0

func _room(at: Vector3, target: int, yaw: float, extra := 0.0, ignore: Node3D = null, ratio := 0.0, contacts:Array=[]) -> bool:
    if ratio==0: ratio=fit.factor
    var query := PhysicsShapeQueryParameters3D.new()
    var shape := CapsuleShape3D.new()
    var height: float = POSTURE_HEIGHT[target]*ratio + extra
    shape.radius = (.27 if target==PRONE else .254)*ratio
    shape.height = 1.81*ratio if target == PRONE else height
    query.shape = shape
    var rot := Basis.from_euler(Vector3(PI / 2, yaw, 0.0)) if target == PRONE else Basis.IDENTITY
    query.transform = Transform3D(rot, at + Vector3.UP * (height / 2.0 + 0.012))
    query.collision_mask = 1
    var omitted: Array[RID] = [get_rid()]
    if ignore is CollisionObject3D and contacts.is_empty():omitted.append(ignore.get_rid())
    query.exclude=omitted
    # Only the measured faces may overlap the standing capsule while the
    # character tucks and pulls up. A rail on the same body still blocks it.
    for hit in get_world_3d().direct_space_state.intersect_shape(query,contacts.size()+1):
        if not contacts.has({"rid":hit.rid,"shape":hit.shape}):return false
    return true

func _begin(kind: StringName, duration: float, motion: StringName, blend := 0.08) -> void:
    if _landing_plant:
        _landing_plant=false
        foot_side=-1
        foot_weight=0
    var from_key := clip
    if _next_pair.is_empty() and use_matching: _next_pair=_pair_for(motion)
    var pair := _next_pair
    _next_pair={}
    _mirror=bool(pair.get("mirror",false))
    _entry=int(pair.get("entry",1))
    if pair.has("entry"):
        blend=pair.blend
        last_pair=pair.duplicate()
        last_link="%s  %d → %s  %d   %s" % [LABELS.brief(from_key),pair.frame,LABELS.brief(motion),_entry,{"L":"左脚","R":"右脚","hands":"双手","air":"空中"}.get(pair.support,"")]
    action = kind
    if kind!=&"Pivot": duration=tuning.get_value(motion,"duration",duration)
    _duration = duration/tuning.get_value(motion,"rate")
    _clock = 0.0
    _start = position
    _base_yaw = model.rotation.y
    _jump_buffer = 0.0
    _coyote = 0.0
    _previous_run = Vector3.ZERO
    _turn_timer = 0.0
    _pending_land = 0
    _stride_timer = 0
    _stance_timer = 0
    _fallback_idle = 0
    var native := _motion(motion)
    var length := animator.get_animation(native).length
    _play(motion,length/duration,blend,true)
    if _entry>1:
        var p := minf((_entry-1)/links.fps,length-.001)
        _clock = _duration*p/length
        animator.seek(p,true)


func _safe_stand(target: int) -> bool:
    if _room(position,target,model.rotation.y):
        return true
    _say("上方或身后空间不足")
    return false

func _change_stance(target: int) -> void:
    if target == stance or not _safe_stand(target): return
    if stance == PRONE:
        if not _safe_stand(CROUCH): return
        _arrival_stance = target
        _set_stance(CROUCH)
        _begin(&"GetUp",.67,&"GetUp")
    elif target == PRONE:
        var from_crouch := stance == CROUCH
        _set_stance(CROUCH)
        _begin(&"GetDown",.66,&"GetDown")
        if from_crouch:
            _clock = _duration*(.18/.66)
            animator.seek(.18/_duration*animator.current_animation_length,true)
    else:
        _set_stance(target)
        var key := &"CrouchIn" if target==CROUCH else &"CrouchOut"
        _stance_timer = .29/tuning.get_value(key,"rate")
        _play(key,animator.get_animation(_motion(key)).length/.32,.075,true)

func _pair_for(motion: StringName) -> Dictionary:
    if not use_matching or not animator.is_playing(): return {}
    if compare_jog and clip==&"Run":return {}
    var anim := animator.get_animation(animator.current_animation)
    var loop := anim.loop_mode!=Animation.LOOP_NONE
    var count := roundi(anim.length*links.fps)+(0 if loop else 1)
    return links.window(clip,motion,animator.current_animation_position,count,loop)

func _pressed(key: StringName) -> bool:
    return _fire==key or Input.is_action_just_pressed(key)

func _buffer_next() -> void:
    var choices := {&"jump":&"Jump",&"flip_forward":&"FrontFlip",&"roll":&"Roll",&"slide":&"Slide"}
    var cutoff:=_duration
    if action==&"FrontFlip" and flight.stride.active and not flight.stride.braking:
        cutoff=minf(cutoff,flight.stride.landing_at)
    for btn in choices:
        if Input.is_action_just_pressed(btn) and links.can_chain(action,choices[btn],_clock/cutoff,cutoff-_clock):
            _queue=btn
            break

func _allowed(kind: StringName) -> bool:
    # Resolve actual motion instead of the new button intent. Reject jumping
    # backwards while still carrying momentum towards the camera target.
    if links.accept(clip,kind,speed):return true
    if _fire!=&"" and _fire==_queue and {&"jump":&"Jump",&"flip_forward":&"FrontFlip",&"roll":&"Roll",&"slide":&"Slide"}.get(_fire)==kind: return true
    if clip in [&"FrontFlip",&"FrontFlipB",&"BackFlip",&"Roll",&"Vault",&"Mantle",&"SlideOut",&"Turn",&"TurnRight"] and action==&"":
        return links.accept(&"Idle",kind,speed)
    return false

func _try_flip(stick: Vector2,front: Vector3,dt: float,chosen:Dictionary={}) -> bool:
    _waiting_for_foot=false
    var side := absf(stick.x)>.7 and absf(stick.y)<.25
    if _pressed(&"flip_forward") or _pressed(&"flip_back"):
        var back := _pressed(&"flip_back")
        _flip_pending=(&"Aerial" if back else &"Cartwheel") if side else (&"BackFlip" if back else &"FrontFlip")
        _flip_timer=links.input_expiry
    if _flip_pending==&"":return false
    var kind := _flip_pending
    if not _allowed(kind) or (kind==&"FrontFlip" and stick.y>.5) or (kind==&"BackFlip" and stick.y<-.5):
        _flip_pending=&""
        _say("先停稳或换向，再接这个动作",.72)
        return false
    var key: StringName=kind
    var dir := front
    var lateral := kind in [&"Cartwheel",&"Aerial"]
    if lateral:
        if not side:
            _flip_pending=&""
            return false
        dir=front.cross(Vector3.UP)*signf(stick.x)
        key=StringName(str(kind)+("Left" if stick.x<0 else "Right"))
    elif kind==&"BackFlip": dir=-front
    else: key=tuning.variant(&"FrontFlip")
    var pair:Dictionary=chosen.pair if not chosen.is_empty() else _pair_for(key)
    _flip_timer-=dt
    if not lateral and pair.get("wait",false) and flight.hurdle.needs_short_step(self,dir,key):
        pair={"gather":true}
    if pair.get("wait",false) and _flip_timer>0:
        _waiting_for_foot=true
        hint="准备蹬地"
        return false
    _flip_pending=&""
    if pair.get("wait",false):
        # Stay responsive on a slow walk: brake onto a legal standing pose.
        _say("正在收步",.45)
        _begin(&"Plant",.12,&"Idle",.105)
        _queue=&"flip_back" if kind==&"BackFlip" else &"flip_forward"
        return true
    if chosen.is_empty() and kind==&"FrontFlip" and use_momentum and clip in [&"Run",&"RunIn",&"Jog"]:
        var travel:=get_real_velocity().slide(Vector3.UP)
        if travel.length()>1.95 and travel.normalized().dot(front)>.50:dir=travel.normalized()
    if not flight.plan(self,key,dir,int(pair.get("entry",1))):
        var reason:String=flight.hurdle.reason if flight.hurdle.attempted else "空间不足，已取消翻转"
        if kind==&"Cartwheel":
            reason="手脚支撑不足，请换到平整宽台" if flight.support_missing else "侧手翻横移 %.2f 米，路径或落点受阻" % flight.planned
        _say(reason,1.05)
        return false
    _air_kind=kind
    _direction=dir
    _air_peak=position.y
    _next_pair=pair
    last_exit=""
    last_link=""
    _landing_plant=false
    foot_side=-1
    if not lateral and pair.has("entry") and not flight.hurdle.compact:
        foot_side=0 if pair.support=="L" else 1
        var idx:=skeleton.find_bone("ball_l" if foot_side==0 else "ball_r")
        foot_anchor=skeleton.to_global(skeleton.get_bone_global_pose(idx).origin)
        _locked_clock=flight.entry
        _locked_time=flight.start
        foot_weight=1
    if flight.stride.active:
        if foot_side>=0:
            var stride_limit:float=((foot_anchor-position).dot(dir)+.39*fit.factor)/maxf(.1,flight.stride.entry_speed)
            _locked_time=minf(_locked_time,flight.entry+maxf(.054,stride_limit))
        model.rotation.y=atan2(dir.x,dir.z)
    else:model.rotation.y=atan2(front.x,front.z)
    _begin(kind,flight.duration,key,.092)
    if flight.stride.active:
        flight.stride.landing_side=0 if _mirror else 1
        _tick_action(dt,stick)
    else:velocity=Vector3.ZERO
    var move_name:="后翻" if kind==&"BackFlip" else "前翻"
    if flight.hurdle.active:
        if flight.hurdle.raised:_say("%s登台   落点高 %.2f 米" % [move_name,flight.hurdle.lift],.85)
        else:_say("%s越障   墙高 %.2f 米" % [move_name,flight.hurdle.rise],.85)
    elif flight.grade.active:
        _say("沿坡%s    高差 %+.2f 米" % [move_name,flight.grade.rise],.85)
    elif flight.distance<flight.planned-.01:
        _say("避开障碍   前移 %.2f 米" % flight.distance,.75)
    return true

func _air_to_surface(front:Vector3,stick:Vector2,dt:float) -> bool:
    if not _jump_can_vault or stance!=STAND or clip not in [&"Jump",&"Fall"]:return false
    if _air_choice_latched:return false
    if not _jump_vault_tapped and _air_grab<=0. and not Input.is_action_pressed(&"vault"):
        hint="腾空中   F 前翻    G 后翻    E 抓沿" if velocity.y>0. else "腾空中    点按 E 抓沿或翻越"
        return false
    hint="寻找台沿    本次跳跃有效"
    var input:=(_orbit_ref*Vector3(stick.x,0.,stick.y)).normalized()
    var travel:=velocity.slide(Vector3.UP).normalized()
    var directions:Array[Vector3]=[]
    # A strafe or a diagonal jump can bring the ledge alongside the camera.
    for d in [input,travel,front]:
        if d.length_squared()<.5 or d.dot(front)<-.12:continue
        if directions.any(func(prev):return d.dot(prev)>.997):continue
        directions.append(d)
    for dir in directions:
        var hit:Dictionary=terrain.forward_hit(self,dir,true)
        if hit.is_empty() or velocity.dot(hit.normal)>.65:continue
        if not terrain.inspect(self,hit,true):
            var missing:float=terrain.above_hand(self,hit)
            if missing>.005:
                if velocity.y>0.:
                    hint="已收到 E    接近台沿时自动抓住"
                else:
                    if _ledge_miss=="":_ledge_miss="手已低于台沿约 %.0f 厘米    试试更早按 E" % (missing*100.)
                    hint=_ledge_miss
            continue
        if not _request_surface(dir,stick,dt):continue
        _air_choice_latched=true
        _jump_vault_tapped=false
        _air_grab=0.
        return true
    return false

func _air_to_wall(front: Vector3) -> bool:
    if _wall_delay>0 or stance!=STAND or not links.accept(clip,&"Grab",speed):return false
    if not _jump_vault_tapped and _air_grab<=0 and not Input.is_action_pressed(&"vault"):return false
    var level: float=minf(fit.span*.72,1.19*fit.factor)
    var from := position+Vector3.UP*level
    var hit:=_ray(from,from+front*(fit.arm_span()+.14*fit.factor))
    if not Course.face(hit,position,front) or not hit.collider.is_in_group("climb"): return false
    if velocity.dot(front)<-.6:return false
    var top: float=hit.collider.global_position.y+hit.collider.get_meta("bounds").y*.5
    if position.y>top-fit.span+.28*fit.factor:return false
    _grab_from_air=true
    _air_grab=0
    var accepted:=_take_surface(hit)
    _grab_from_air=false
    return accepted and action==&"Grab"

func _land(drop: float, moving: bool, front: Vector3) -> void:
    _air_peak=position.y
    _drop_speed=0
    if drop>=links.roll_drop and _room(position+front*.74,CROUCH,model.rotation.y):
        _direction=front
        model.rotation.y=atan2(front.x,front.z)
        _set_stance(CROUCH)
        step_roll.clear()
        _begin(&"Roll",.88,&"Roll",.1)
        _say("落差 %.1f 米   肩滚卸力" % drop,.75)
        return
    _pending_land=(.126 if moving else .37)/tuning.get_value(&"Land","rate")
    _play(&"Land",2.1,.055,true)

func _physics_process(dt: float) -> void:
    if menu_open:return
    RUN=tuning.get_value(&"Run","speed")
    WALK=tuning.get_value(&"Walk","speed")
    _air_grab=maxf(0,_air_grab-dt)
    if not Input.is_action_pressed(&"vault"):_air_choice_latched=false
    if Input.is_action_just_pressed(&"vault"):
        _air_grab=links.air_grab_buffer
        if _jump_can_vault and action==&"" and not is_on_floor():
            _jump_vault_tapped=true
            _notice_time=0.
    var stick := Input.get_vector(&"left", &"right", &"forward", &"back")
    var free := Input.is_action_pressed(&"free_orbit")
    if not free or not _was_free:_orbit_ref=orbit.transform.basis
    _was_free=free
    var direction := _orbit_ref * Vector3(stick.x,0,stick.y)
    var front := -_orbit_ref.z
    _notice_time = maxf(0, _notice_time-dt)
    _reverse_cooldown = maxf(0, _reverse_cooldown-dt)
    _turn_timer = maxf(0, _turn_timer-dt)
    _fallback_idle = maxf(0, _fallback_idle-dt)
    _stride_timer = maxf(0,_stride_timer-dt)
    _stance_timer = maxf(0,_stance_timer-dt)
    _wall_delay = maxf(0,_wall_delay-dt)
    _pending_land = maxf(0,_pending_land-dt)
    _just_landed_above=maxf(0.,_just_landed_above-dt)
    hint = ""
    _release_landing_foot(dt)
    stairs.smooth_body(self,dt)
    var prev := position
    if not queued_surface.is_empty():
        var selected:=queued_surface
        queued_surface={}
        _air_grab=0.
        _execute_surface(selected,stick,dt)
    elif action != &"":
        _buffer_next()
        _tick_action(dt,stick)
    else:
        _fire=_queue
        _drive(dt,stick,direction,front)
        if _fire!=&"":_queue=&""
        _fire=&""
        if _waiting_for_foot and animator.is_playing():
            animator.speed_scale=minf(animator.speed_scale*1.55,2.10)
    var planar := Vector2(position.x, position.z).limit_length(MAX_RADIUS)
    position.x = planar.x
    position.z = planar.y
    speed = Vector2(position.x-prev.x, position.z-prev.z).length()/dt
    if action == &"Wall":
        speed = (position-prev).length()/dt
    if position.y < -2.5: reset_player()
    if _notice_time>0: hint = _notice
    var aim := 1.04
    if stance == CROUCH: aim = .76
    if stance == PRONE: aim = .40
    if action == &"Slide" or action == &"Roll": aim = .66
    if action == &"Wall": aim = 1.15
    if action == &"WallRun": aim = .91
    orbit.position.y = lerpf(orbit.position.y,aim*fit.factor+stairs.visual*.85,1.0-exp(-9.0*dt))
    boom.spring_length = lerpf(boom.spring_length,_distance,1.0-exp(-15.0*dt))

func _drive(dt: float, stick: Vector2, direction: Vector3, front: Vector3) -> void:
    var grounded:bool=is_on_floor() or stairs.supported
    var moving := stick.length_squared()>.01
    var running := Input.is_action_pressed(&"sprint") and stance==STAND and moving
    var pivot := grounded and running and _reverse_cooldown<=0 and links.accept(clip,&"Pivot",speed) and _previous_run.dot(direction)<-.66
    var facing := direction if running else front
    var yaw := atan2(facing.x,facing.z)
    var error := angle_difference(model.rotation.y,yaw)
    var desired_yaw := lerp_angle(model.rotation.y,yaw,1.0-exp(-16.0*dt))
    var free := Input.is_action_pressed(&"free_orbit")
    if not free and not pivot:
        if stance != PRONE or _room(position,PRONE,desired_yaw):
            model.rotation.y = desired_yaw
            if stance == PRONE: collider.rotation.y = desired_yaw
    if not grounded:
        if _air_to_wall(front):
            _jump_can_vault=false
            return
        if _air_to_surface(front,stick,dt):return
        # A validated flip spends the same jump as an E transfer. Use just
        # pressed edges here so holding a key never starts a second turn.
        var flip_f:=Input.is_action_just_pressed(&"flip_forward")
        var flip_g:=Input.is_action_just_pressed(&"flip_back")
        if _jump_can_vault and (flip_f or flip_g):
            if jump_flip.plan(self,&"FrontFlip" if flip_f else &"BackFlip",dt):
                jump_flip.begin(self)
                _tick_action(dt,stick)
                return
            if jump_flip.reason!="":_say(jump_flip.reason,.85)
    if grounded:
        if _jump_can_vault and is_on_floor() and position.y>_jump_floor+.10:
            # A running jump can clear a low deck before E is processed.
            _just_landed_above=.24
            if _jump_vault_tapped:_say("已经落在台面上",.65)
        elif _jump_vault_tapped and _jump_can_vault:
            _say(_ledge_miss if _ledge_miss!="" else "已落地，本次未碰到能抓住的边沿",.95)
        _jump_can_vault=false
        _jump_vault_tapped=false
        _coyote = .092
        if Input.is_action_just_pressed(&"crouch"):
            _change_stance(STAND if stance==CROUCH else CROUCH)
        elif Input.is_action_just_pressed(&"prone"):
            _change_stance(STAND if stance==PRONE else PRONE)
        if action != &"": return
        if stance==CROUCH and _pressed(&"roll") and _allowed(&"SneakRoll"):
            var roll_dir:Vector3=(direction if moving else front).normalized()
            if sneak_roll.plan(self,roll_dir):
                _direction=roll_dir
                model.rotation.y=atan2(_direction.x,_direction.z)
                _begin(&"SneakRoll",.74,&"SneakRoll",.065)
                _say("潜行翻滚",.54)
                return
            _say(sneak_roll.error,.85)
        if stance == STAND:
            var ahead := _find_surface(front)
            if not ahead.is_empty():
                var climb:bool=ahead.collider.is_in_group("climb") and Course.face(ahead,position,front)
                var wants:=Input.is_action_just_pressed(&"vault") and not _pressed(&"jump")
                if climb:
                    hint="E   抓墙       空格起跳后按住 E   空中抓墙"
                    if wants and _allowed(&"Grab") and _take_surface(ahead):return
                else:
                    var valid:bool=terrain.inspect(self,ahead)
                    if valid:
                        var label:String=LABELS.brief(terrain.kind)
                        if terrain.kind==&"StepUp":label="跨过低栏" if terrain.across else "迈上台阶"
                        if not terrain.across and terrain.rise<=tuning.get_value(&"Walk","step_height"):
                            label="迈上台阶    ·    W 可直接走上"
                        hint="E   %s    %.0f 厘米" % [label,terrain.rise*100.]
                        if terrain.rise<=tuning.get_value(tuning.variant(&"FrontFlip"),"max_wall")+.001:
                            hint+="       F   前翻"
                        if wants and _request_surface(front,stick,dt):return
                    else:
                        var catch_hint:String=terrain.jump_hint(self,ahead)
                        if catch_hint!="":hint=catch_hint
                        if wants:_say(catch_hint if catch_hint!="" else terrain.reason)
            elif _wall_delay<=0 and _wallrun_available(front,running):
                if running and _allowed(&"WallRun") and stick.y<-.45 and (Input.is_action_just_pressed(&"jump") or Input.is_action_just_pressed(&"vault")):
                    _start_wallrun(front)
                    return
            elif Input.is_action_just_pressed(&"vault") and not _pressed(&"jump"):
                if _request_grade_flip(front,stick,dt):return
                if _just_landed_above>0.:_say("已经落在台面上，继续向前即可通过",.72)
                elif stairs.supported:_say("正在上阶，站稳后按 F 可翻上下一阶",.55)
                else:_say("前方没有可用边沿    F 前翻    背对时按 G",.78)
            if Input.is_action_just_pressed(&"turn") and _allowed(&"Turn"):
                _turn_sign = -1.0 if stick.x>0 else 1.0
                _begin(&"Turn",.425,&"Turn" if _turn_sign>0 else &"TurnRight")
                _base_yaw = orbit.rotation.y
                return
            if Input.is_action_just_pressed(&"dance") and _allowed(&"Dance"):
                _begin(&"Dance",1.0,&"Dance")
                return
            if _try_flip(stick,front,dt):return
            var low_kind := &"Slide" if _pressed(&"slide") else (&"Dodge" if absf(stick.x)>.75 else &"Roll")
            if (_pressed(&"roll") or _pressed(&"slide")) and _allowed(low_kind):
                _direction = (direction if moving else front).normalized()
                if absf(stick.x)>.75 and _pressed(&"roll"):
                    model.rotation.y = atan2(front.x,front.z)
                    _begin(&"Dodge",.62,&"DodgeLeft" if stick.x<0 else &"DodgeRight")
                else:
                    model.rotation.y = atan2(_direction.x,_direction.z)
                    if low_kind==&"Roll":
                        if step_roll.plan(self,_direction):
                            _begin_step_roll()
                            return
                        if step_roll.reason!="":
                            _say(step_roll.reason,.98)
                            return
                    _set_stance(CROUCH)
                    if _pressed(&"slide"):
                        _begin(&"Slide",.98,&"Slide",.07)
                        animator.speed_scale = animator.get_animation(_motion(&"Slide")).length*.98/(.40*_duration)
                    else: _begin(&"Roll",.88,&"Roll")
                return
            if pivot:
                _direction = direction
                _begin(&"Pivot",.31,&"Turn" if error>0 else &"TurnRight",.055)
                _reverse_cooldown = .40
                _say("折返",.42)
                return
            if not moving and absf(error)>.69 and _turn_timer<=0 and not free:
                _turn_timer = .33
                _play(&"TurnSmallL" if error>0 else &"TurnSmallR",2.95,.08,true)
    else:
        _coyote = maxf(_coyote-dt,0.0)
    _previous_run = direction if running else Vector3.ZERO
    if _pressed(&"jump"):
        if stance != STAND:
            _change_stance(STAND)
            if action != &"": return
        elif _room(position,STAND,model.rotation.y,.16) and (_allowed(&"Jump") or not grounded): _jump_buffer=.13
    else:
        _jump_buffer = maxf(_jump_buffer-dt,0.0)
    var gait := Motion.direction_clip(stick,stance)
    var jogging := jog_enabled and stance==STAND and stick.y<-.65 and absf(stick.x)<.4 and not running
    var limit: float=tuning.get_value(gait,"speed",WALK)
    if jogging:limit=tuning.get_value(&"Jog","speed")
    if running:limit=RUN
    var target := direction*limit
    var horiz := Vector3(velocity.x,0,velocity.z)
    var accel := 18.5 if running else 23.5
    if not grounded: accel = 10.4
    horiz = horiz.move_toward(target,accel*dt)
    velocity.x = horiz.x
    velocity.z = horiz.z
    if _jump_buffer > 0.0 and _coyote > 0.0 and stance == STAND:
        _air_peak=position.y
        # The stair solver lifts the capsule before the swinging foot
        # reaches the tread. Until contact, use the last real take-off floor.
        _jump_floor=stairs.lower_floor if stairs.supported else terrain.floor_level(self)
        _jump_origin=position
        _ledge_miss=""
        _jump_vault_tapped=Input.is_action_just_pressed(&"vault")
        _jump_can_vault=true
        _just_landed_above=0.
        _notice_time=0.
        _air_choice_latched=false
        velocity.y = JUMP_SPEED*sqrt(fit.factor)
        _flip_pending=&""
        _coyote = 0
        _jump_buffer = 0
        _turn_timer = 0.0
        _stride_timer = 0.0
        _stance_timer = 0.0
    elif not grounded:
        velocity.y -= GRAVITY*dt
    else:
        velocity.y = 0
    var before := position
    var falling := velocity.y
    if stance==STAND and grounded and velocity.y<=0.:
        stairs.walk(self,dt,&"Run" if running else (&"Jog" if jogging else &"Walk"))
    else:
        stairs.supported=false
        move_and_slide()
    var measured := Vector2(position.x-before.x,position.z-before.z).length()/dt
    if not is_on_floor() and not stairs.supported:
        _air_peak=maxf(_air_peak,position.y)
        _drop_speed=maxf(_drop_speed,-falling)
    if stance==STAND and not grounded and is_on_floor() and falling < -3.1:
        _land(_air_peak-position.y,moving,front)
        return
    if is_on_floor():_air_peak=position.y
    if not is_on_floor() and not stairs.supported and (_coyote<=0 or velocity.y>.1):
        if stance == STAND:
            if velocity.y>=-2.4: _play(&"Jump",1.62,.08)
            else: _play(&"Fall",.81,.078)
        return
    if _pending_land>0 or _stance_timer>0: return
    if jogging and measured>.12:
        _play(&"Jog",Motion.rate(&"Jog",measured/fit.factor),.13)
        return
    _ground_motion(stick,measured,running,moving)

func _ground_motion(stick: Vector2, measured: float, running: bool, moving: bool) -> void:
    if stance != STAND:
        if measured<.075 or not moving:
            _play(&"Crouch" if stance==CROUCH else &"Prone")
        else:
            var low := Motion.direction_clip(stick,stance)
            _play(low,Motion.rate(low,measured/fit.factor))
        return
    if running and measured>.085:
        _fallback_idle = 0
        _turn_timer = 0
        if clip==&"RunIn" and _stride_timer>0: return
        if clip in [&"Idle",&"Walk",&"Back",&"StepLeft",&"StepRight",&"RunOut"] and measured<2.0:
            _stride_timer = .36/tuning.get_value(&"RunIn","rate")
            _play(&"RunIn",animator.get_animation(_motion(&"RunIn")).length/.36,.082,true)
        else:
            _play(&"Run",Motion.rate(&"Run",measured/fit.factor),.098)
        return
    if not moving and speed>3.2 and clip in [&"Run",&"RunIn"]:
        _fallback_idle=.47/tuning.get_value(&"RunOut","rate")
        _play(&"RunOut",animator.get_animation(_motion(&"RunOut")).length/.50,.088,true)
        return
    if moving and measured>.1:
        _fallback_idle = 0
        _turn_timer = 0
        var key := Motion.direction_clip(stick,STAND)
        _play(key,Motion.rate(key,measured/fit.factor))
    elif _turn_timer<=0 and _fallback_idle<=0: _play(&"Idle")

func _ray(a: Vector3,b: Vector3) -> Dictionary:
    var query := PhysicsRayQueryParameters3D.create(a,b,1,[get_rid()])
    return get_world_3d().direct_space_state.intersect_ray(query)

func _request_grade_flip(front:Vector3,stick:Vector2,dt:float) -> bool:
    if not _allowed(&"FrontFlip") or stick.y>.5:return false
    var key:StringName=tuning.variant(&"FrontFlip")
    var plan:=AIR.new()
    if not plan.plan(self,key,front) or not plan.grade.active:return false
    _fire=&"flip_forward"
    var ok:=_try_flip(Vector2(0.,minf(stick.y,0.)),front,dt,{"pair":{"gather":true}})
    _fire=&""
    return ok

func _find_surface(front: Vector3) -> Dictionary:
    return terrain.forward_hit(self,front)

func _on_surface(kind:StringName) -> bool:
    return kind in [&"Vault",&"StepUp",&"LedgeUp",&"ReachUp"]

func _surface_point(kind:StringName,origin:Vector3,t:float) -> Vector3:
    if kind==&"Vault" and terrain.entering_from_air:return terrain.air_vault(t)
    if kind in [&"StepUp",&"LedgeUp",&"ReachUp"]:return terrain.position_at(t)
    return Course.point(kind,origin,_end,_wall_top,t)

func _prepare_surface(route:Dictionary) -> bool:
    terrain.choose(route)
    _wall=terrain.surface
    _wall_center=terrain.top-terrain.normal*terrain.depth*.5
    _wall_normal=terrain.normal
    _wall_top=terrain.top.y
    _direction=-_wall_normal
    _last_safe=position
    _end=terrain.finish
    return _path_clear(terrain.kind)

func _begin_step_roll():
    _direction=step_roll.direction
    model.rotation.y=atan2(_direction.x,_direction.z)
    _set_stance(CROUCH)
    _begin(&"Roll",.88,&"Roll",.07)
    _say("跃滚上阶   高 %.0f 厘米" % (100.*step_roll.rise),.78)

func _surface_options(front:Vector3,stick:Vector2) -> Array:
    var safe:=[]
    for route in terrain.routes:
        if _allowed(route.kind) and _prepare_surface(route):
            safe.append(route.duplicate(true))
    # Probe F using an independent plan. Inspecting an option must never
    # consume an animation, a queued action or the actual launch state.
    if not terrain.entering_from_air and _allowed(&"FrontFlip") and stick.y<.5:
        var key:StringName=tuning.variant(&"FrontFlip")
        var approach:=front
        var travel:=get_real_velocity().slide(Vector3.UP)
        if use_momentum and clip in [&"Run",&"RunIn",&"Jog"] and travel.length()>1.95 and travel.normalized().dot(front)>.50:
            approach=travel.normalized()
        var pair:=_pair_for(key)
        if pair.get("wait",false):pair={"gather":true}
        var plan:=AIR.new()
        if plan.plan(self,key,approach,int(pair.get("entry",1))) and plan.hurdle.active:
            var label:="前空翻 A · 团身" if key==&"FrontFlip" else "前空翻 B · 剪式"
            safe.append({"kind":&"FrontFlip","name":label,"key":key,"pair":pair,"dir":approach,"where":"落在顶面" if plan.hurdle.raised else "落在另一侧","across":not plan.hurdle.raised,"end":position+approach*plan.distance})
    if not terrain.entering_from_air and safe.size()<3 and terrain.depth>=1.38*fit.factor and _allowed(&"Roll"):
        var roll=preload("res://library/links/step_roll.gd").new()
        if roll.plan(self,front):
            safe.append({"kind":&"Roll","name":"跃滚上阶","where":"落在顶面","dir":front,"end":roll.target,"across":false})
    return safe

func _request_surface(front:Vector3,stick:Vector2,dt:float) -> bool:
    var safe:=_surface_options(front,stick)
    if safe.is_empty():
        _say("没有足够的通过空间或安全落点")
        return false
    var why:="仅此动作有安全路径"
    if safe.size()>1:
        if safe[0].across:
            why="空中接续，优先越到另一侧" if terrain.entering_from_air else "保持前进，优先越到另一侧"
        elif safe[1].across and terrain.routes.size()>1:
            why="原地起步，优先落在顶面"
        else:why="优先落在有支撑的顶面"
    var names:=PackedStringArray()
    for item in safe:names.append(item.name)
    decision_options="可选    "+" / ".join(names)
    decision_reason="推荐 "+str(safe[0].name)+"    ·    "+why
    if safe.size()==1:return _execute_surface(safe[0],stick,dt)
    terrain.choose(safe[0])
    chooser.open(safe,why)
    return true

func _execute_surface(route:Dictionary,stick:Vector2,dt:float) -> bool:
    if route.has("cancel"):
        _jump_vault_tapped=false
        _say("已取消选择",.55)
        return false
    if not is_instance_valid(terrain.surface) or position.distance_to(terrain.origin)>.025:
        _say("位置已经改变，请重新选择")
        return false
    if route.kind==&"Roll":
        if not _allowed(&"Roll") or not step_roll.plan(self,route.dir):
            _say("前滚路径已改变")
            return false
        _begin_step_roll()
        return true
    if route.kind==&"FrontFlip":
        _fire=&"flip_forward"
        var ok:=_try_flip(Vector2(0.,minf(stick.y,0.)),route.dir,dt,route)
        _fire=&""
        return ok
    if not _allowed(route.kind) or not _prepare_surface(route) or not terrain.supported(self,_end,_direction):
        _say("路径或落点受阻")
        return false
    if terrain.entering_from_air:
        if not _jump_can_vault or is_on_floor():return false
        _jump_can_vault=false
        _jump_vault_tapped=false
        _air_grab=0.
        _air_peak=_end.y
        _drop_speed=0.
        var anim:=animator.get_animation(_motion(route.kind))
        var frames:=maxi(1,roundi(anim.length*links.fps))
        var skipped:=roundi(terrain.entry_phase*frames)
        terrain.entry_phase=float(skipped)/frames
        _next_pair={"entry":skipped+1,"frame":1+floori(animator.current_animation_position*links.fps),"blend":.075,"support":"hands"}
    _begin(route.kind,tuning.get_value(route.kind,"duration"),route.kind,.085)
    velocity=Vector3.ZERO
    model.rotation.y=atan2(_direction.x,_direction.z)
    _say("%s    %.0f 厘米" % [route.name,terrain.rise*100.],.72)
    return true

func _path_clear(kind: StringName) -> bool:
    # Preflight and playback share the same contact shapes. The final
    # standing capsule and foot placement have no exceptions.
    var count := maxi(30,ceili(position.distance_to(_end)/.085))
    for i in range(1,count+1):
        var at := _surface_point(kind,position,float(i)/count)
        if _on_surface(kind) and not terrain.has_headroom(self,at):return false
        if not _room(at,STAND,model.rotation.y,.05,_wall,0.,terrain.contacts if _on_surface(kind) else []):return false
    return _room(_end,STAND,model.rotation.y)

func _take_surface(hit: Dictionary) -> bool:
    _wall = hit.collider as StaticBody3D
    var bounds: Vector3 = _wall.get_meta("bounds")
    _wall_center = _wall.global_position
    _wall_normal = hit.normal
    _wall_width = bounds.x*.5-.39*fit.factor
    _wall_top = _wall_center.y+bounds.y*.5
    _wall_low = _wall_center.y-bounds.y*.5
    _direction = -_wall_normal
    var side := Vector3.UP.cross(_wall_normal)
    _end = _wall_center+side*clampf((position-_wall_center).dot(side),-_wall_width,_wall_width)
    _last_safe = position
    if _wall.is_in_group("climb"):
        _end += _wall_normal*(bounds.z*.5+fit.wall_distance())
        _end.y = clampf(position.y+(.015 if _grab_from_air else .09),_wall_low+.04,_wall_top-fit.span)
        if not _path_clear(&"Grab"):
            _say("没有安全的抓墙空间")
            return true
        _begin(&"Grab",.34,&"Grab",.085)
        _air_peak=position.y
        if _grab_from_air:
            _say("空中抓墙",.55)
            _duration=.24/tuning.get_value(&"Grab","rate")
            _clock=_duration*float(_entry-1)/44.0
            animator.speed_scale=animator.current_animation_length/_duration
    else:return false
    velocity = Vector3.ZERO
    model.rotation.y = atan2(_direction.x,_direction.z)
    return true

func _follow_path(t: float) -> bool:
    if not is_instance_valid(_wall):
        action = &""
        return false
    var moved:=_on_surface(action)
    if moved and terrain.entering_from_air:
        t=clampf((t-terrain.entry_phase)/(1.-terrain.entry_phase),0.,1.)
    var at := _surface_point(action,_start,t)
    var valid:=not moved or (terrain.has_headroom(self,at) and terrain.supported(self,_end,_direction))
    if not valid or not _room(at,STAND,model.rotation.y,0,_wall,0.,terrain.contacts if moved else []):
        position = _last_safe
        action = &""
        velocity = Vector3.DOWN
        _say("路径被挡，已停止")
        return false
    position = at
    if _room(at,STAND,model.rotation.y): _last_safe=at
    return true

func _climb(dt: float, stick: Vector2) -> void:
    hint = "W S   上下攀爬     A D   横移     空格   蹬离     E   松手"
    if not is_instance_valid(_wall):
        action = &""
        return
    var highest: float = _wall_top-fit.span
    if Input.is_action_just_pressed(&"vault") or Input.is_action_just_pressed(&"crouch"):
        _begin(&"LetGo",.32,&"Release",.06)
        return
    if Input.is_action_just_pressed(&"jump") and position.y<highest-.04:
        velocity = _wall_normal*3.25+Vector3.UP*4.9
        action = &""
        _wall_delay = .24
        _play(&"Jump",1.35,.09,true)
        return
    var horizontal := Vector3.UP.cross(_wall_normal)
    var lateral := (position-_wall_center).dot(horizontal)
    var sideways: float=tuning.get_value(&"TraverseLeft" if stick.x<0 else &"TraverseRight","speed")
    var vertical: float=tuning.get_value(&"Climb" if stick.y<0 else &"Descend","speed")
    var goal := clampf(lateral+stick.x*dt*sideways,-_wall_width,_wall_width)
    var at := position+(goal-lateral)*horizontal
    at.y = clampf(at.y-stick.y*dt*vertical,_wall_low+.035,highest)
    var delta := at-position
    if _room(at,STAND,model.rotation.y,0,_wall):
        position=at
        _last_safe=at
    else: delta=Vector3.ZERO
    if stick.y>.4 and position.y<=_wall_low+.04:
        _begin(&"LetGo",.32,&"Release",.06)
        return
    if delta.length_squared()>.0000002:
        var key: StringName
        if absf(delta.dot(horizontal))>absf(delta.y):
            key = &"TraverseLeft" if stick.x<0 else &"TraverseRight"
        else: key = &"Descend" if stick.y>.1 else &"Climb"
        _play(key,Motion.rate(key,delta.length()/(dt*fit.factor)),.14)
    else: _play(&"Cling",1,.13)
    if position.y>=highest-.005 and (stick.y<-.25 or Input.is_action_just_pressed(&"jump")):
        _end = position+_direction*(1.04*fit.factor)
        _end.y = _wall_top+.006
        if _allowed(&"Mantle") and _path_clear(&"Mantle"): _begin(&"Mantle",.96,&"Mantle",.11)
        else: hint = "平台上方空间不足"

func _wallrun_available(front: Vector3,running: bool) -> bool:
    var start := position + Vector3.UP*.85
    var right := front.cross(Vector3.UP)
    for side in [-1.0,1.0]:
        var hit := _ray(start,start+right*side*1.12)
        if hit.is_empty() or not hit.collider.is_in_group("wall_run"): continue
        var normal: Vector3 = hit.normal
        if absf(front.dot(normal))>.35 or absf(normal.y)>.05: continue
        _wall = hit.collider
        _wall_normal = normal
        _wall_right = side>0
        hint = "空格   踏墙跑" if running else "沿墙按 Shift + W 奔跑，再按空格踏墙"
        return true
    return false

func _start_wallrun(front: Vector3) -> void:
    _direction = front.slide(_wall_normal).normalized()
    model.rotation.y = atan2(_direction.x,_direction.z)
    _begin(&"WallRun",1.22,&"WallRight" if _wall_right else &"WallLeft",.10)
    animator.speed_scale = tuning.get_value(clip,"rate")*tuning.get_value(clip,"speed")/(5.22*fit.factor)
    velocity = _direction*tuning.get_value(clip,"speed") + Vector3.UP*3.1

func _tick_wallrun(dt: float, stick: Vector2) -> void:
    hint = "空格   蹬墙跳出        E   下墙"
    var eye := position+Vector3.UP*.85
    var side := _ray(eye,eye-_wall_normal*1.18)
    if Input.is_action_just_pressed(&"jump"):
        velocity = _direction*3.9+_wall_normal*4.25+Vector3.UP*5.25
        _begin(&"WallLeap",.49,&"LeapRight" if _wall_right else &"LeapLeft",.055)
        _wall_delay = .40
        return
    if _clock>=_duration or side.is_empty() or side.collider!=_wall or stick.y>-.18 or Input.is_action_just_pressed(&"vault"):
        velocity += _wall_normal*.78
        action = &""
        _wall_delay = .33
        return
    var dist := eye.distance_to(side.position)
    velocity = _direction*tuning.get_value(clip,"speed")+_wall_normal*clampf((.835*fit.factor-dist)*11.0,-2.4,2.4)
    velocity.y = 3.1-4.70*_clock
    move_and_slide()
    if is_on_ceiling() or is_on_wall():
        action = &""
        _wall_delay = .32

# Transition into the landing leg of the chosen gait, bypassing the
# stationary recovery tail. The very next tick belongs to normal steering.
func _resume_stride(stick:Vector2) -> bool:
    var s=flight.stride
    if _queue!=&"" or stick.length_squared()<.1:return false
    var wanted:=_orbit_ref*Vector3(stick.x,0,stick.y)
    if _direction.dot(wanted.normalized())<.46:return false
    var sprint:=Input.is_action_pressed(&"sprint")
    var gait:=&"Run" if sprint else (&"Jog" if jog_enabled and stick.y<-.65 and absf(stick.x)<.4 else &"Walk")
    var entry:int=s.strike_frame(gait)
    var v:float=s.landing_speed
    if s.braking:v*=s.brake_factor(s.brake_clock/maxf(.01,_duration-flight.end))
    velocity=_direction*v
    _previous_run=_direction if sprint else Vector3.ZERO
    _coyote=.092
    _stride_timer=0
    _pending_land=0
    _fallback_idle=0
    var phase:=clampf(_clock/_duration,0.,1.)
    var before:=clip
    var support:int=s.landing_side
    foot_side=-1
    foot_weight=0
    # The strike is chosen from the actual mirrored recovery, independently
    # of which leg supported the run-up.
    if not s.braking and use_matching and not compare_jog:
        var idx:=skeleton.find_bone("ball_l" if support==0 else "ball_r")
        foot_anchor=skeleton.to_global(skeleton.get_bone_global_pose(idx).origin)
        # get_bone_global_pose still contains the previous physics key.
        # Forward recovery strikes on the right at 27. The airborne
        # split backflip plants the left foot further in at frame 29.
        var reach:=.206 if before==&"BackFlip" else .375
        foot_anchor+=_direction*(reach*fit.factor-(foot_anchor-position).dot(_direction))
        foot_side=support
        foot_weight=1.
        _plant_start=position
        _plant_elapsed=0.
        _plant_span=clampf((foot_anchor-position).dot(_direction)+.36*fit.factor,.17*fit.factor,.75*fit.factor)
        _landing_plant=true
    if compare_jog and gait==&"Run":entry=1
    if not use_matching:entry=1
    var fade:=.145 if before==&"FrontFlip" else .18
    _mirror=false
    _play(gait,Motion.rate(gait,v/fit.factor),fade,true)
    animator.seek((entry-1)/links.fps,true)
    last_exit="%s %02d → %s %02d    %.1f → %.1f 米/秒" % [LABELS.brief(before),1+roundi(36*phase),LABELS.brief(gait),entry,s.entry_speed,s.landing_speed]
    s.resumed=true
    s.braking=false
    flight.active=false
    action=&""
    _clock=0
    return true

func _release_landing_foot(dt:float):
    if not _landing_plant:return
    _plant_elapsed+=dt
    var moved:=position.distance_to(_plant_start)/_plant_span
    var fraction:=maxf(moved,_plant_elapsed/.18)
    foot_weight=1.0-smoothstep(.55,1.,fraction)
    if fraction>=1. or action!=&"" or not is_on_floor() or stance!=STAND:
        foot_side=-1
        foot_weight=0
        _landing_plant=false

func _brake_flip(dt:float,stick:Vector2):
    var s=flight.stride
    if _resume_stride(stick):return
    s.brake_clock+=dt
    var p:float=s.brake_clock/maxf(.01,_duration-flight.end)
    var v:float=s.landing_speed*s.brake_factor(p)
    var next:=position+_direction*v*dt
    if _ray(next+Vector3.UP*.08,next-Vector3.UP*.14).is_empty():v=0
    velocity=_direction*v+Vector3.DOWN
    move_and_slide()
    if is_on_wall():s.landing_speed=0
    if not is_on_floor():
        s.braking=false
        action=&"Drop"
        _queue=&""
        _play(&"Fall",.81,.078)

func _tick_action(dt: float, stick: Vector2) -> void:
    _clock += dt
    var t := clampf(_clock/_duration,0.0,1.0)
    var finished := t>=.9999
    var eased := smoothstep(0.0,1.0,t)
    match action:
        &"Plant":
            velocity=velocity.move_toward(Vector3.ZERO,dt*50.0)
            move_and_slide()
        &"Drop":
            var before := velocity.y
            velocity.y-=GRAVITY*dt
            move_and_slide()
            _air_peak=maxf(_air_peak,position.y)
            _play(&"Fall",.63,.10)
            if _air_to_wall(-_orbit_ref.z):return
            if is_on_floor() and before<0:
                var amount := _start.y-position.y
                action=&""
                _land(amount,stick.length_squared()>.01,_direction if _air_kind!=&"BackFlip" else -_direction)
            return
        &"Wall":
            _climb(dt,stick)
            return
        &"WallRun":
            _tick_wallrun(dt,stick)
            return
        &"WallLeap":
            velocity.y-=GRAVITY*dt
            move_and_slide()
            if finished or is_on_floor(): action=&""
            return
        &"LetGo":
            velocity = _wall_normal*.96
            velocity.y = maxf(-6.0,-GRAVITY*_clock)
            move_and_slide()
            if not is_on_floor() and finished:
                action = &""
                return
        &"Grab":
            if Input.is_action_just_pressed(&"vault") or Input.is_action_just_pressed(&"crouch"):
                _begin(&"LetGo",.32,&"Release",.06)
                return
            if not _follow_path(t): return
            if finished: action = &"Wall"
            return
        &"Mantle", &"Vault", &"StepUp", &"LedgeUp", &"ReachUp":
            if not _follow_path(t): return
            if action==&"Mantle": hint = "翻上平台"
        &"GetUp", &"GetDown":
            velocity = Vector3.ZERO
            if action==&"GetUp" and _arrival_stance==CROUCH and t>.45: finished=true
            if finished:
                if action == &"GetDown":
                    if _room(position,PRONE,model.rotation.y):
                        _set_stance(PRONE)
                        _play(&"Prone",1,.065)
                    else: _set_stance(CROUCH)
                elif _safe_stand(_arrival_stance):
                    _set_stance(_arrival_stance)
        &"Dance":
            if stick.length_squared()<.02 and not Input.is_action_just_pressed(&"dance") and not Input.is_action_just_pressed(&"jump"): return
            finished = true
        &"Turn":
            orbit.rotation.y = _base_yaw + PI*eased*_turn_sign
            model.rotation.y = orbit.rotation.y + PI
            velocity = Vector3.ZERO
        &"Pivot":
            model.rotation.y = lerp_angle(_base_yaw,atan2(_direction.x,_direction.z),eased)
            var wanted := _direction*RUN if stick.length_squared()>.1 else Vector3.ZERO
            velocity = velocity.move_toward(wanted,38.0*dt)
            move_and_slide()
        &"FrontFlip", &"BackFlip", &"Cartwheel", &"Aerial":
            if jump_flip.active:
                jump_flip.advance(self,dt,stick)
                return
            if foot_side>=0:
                foot_weight=1.0-smoothstep(lerpf(_locked_clock,_locked_time,.75),_locked_time,_clock)
            if flight.stride.braking:
                _brake_flip(dt,stick)
                if action!=&"FrontFlip":return
            var hit: bool=false if flight.stride.braking else flight.step(self,dt,_clock,_direction)
            _air_peak=maxf(_air_peak,position.y)
            if not flight.interrupted and _clock>=flight.end and flight.drop>.075 and not is_on_floor():
                var slope: float=4.0*flight.height/(flight.end-flight.start)
                velocity.y=-slope
                velocity.x=_direction.x*(flight.distance-flight.approach)/flight.total
                velocity.z=_direction.z*(flight.distance-flight.approach)/flight.total
                hit=true
            if hit:
                flight.active=false
                foot_side=-1
                foot_weight=0
                if is_on_floor():
                    action=&""
                    _land(_start.y-position.y,stick.length_squared()>.01,-_orbit_ref.z)
                else:
                    action=&"Drop"
                    _play(&"Fall",.65,.12)
                    _queue=&""
                    if flight.interrupted: _say("接触障碍，自然下落",.65)
                return
            if flight.stride.active and not flight.stride.braking and _clock>=flight.stride.landing_at-.001 and is_on_floor():
                flight.active=false
                foot_side=-1
                foot_weight=0
                if _queue!=&"":
                    action=&""
                    velocity=_direction*flight.stride.landing_speed
                    _coyote=.092
                    return
                if _resume_stride(stick):return
                flight.stride.braking=true
                last_exit="落地收步    %.1f 米/秒" % flight.stride.landing_speed
            if finished:
                foot_side=-1
                flight.active=false
        &"Dodge":
            velocity = _direction * (tuning.get_value(clip,"distance")*PI*.5/_duration*sin(PI*t))
            velocity.y = -1.0 if is_on_floor() else -4.0
            move_and_slide()
        &"SneakRoll":
            if sneak_roll.step(self,_direction,t,dt):finished=true
            if finished:
                action=&""
                _clock=0.
                _queue=&""
                velocity=Vector3.ZERO
                _coyote=.065 if is_on_floor() else 0.
                model.rotation.y=orbit.rotation.y+PI
                var gait:=Motion.direction_clip(stick,CROUCH) if stick.length_squared()>.01 else &"Crouch"
                if gait!=&"Crouch":
                    velocity=(_orbit_ref*Vector3(stick.x,0,stick.y)).normalized()*tuning.get_value(gait,"speed")
                _play(gait,1.,.10,true)
                if sneak_roll.interrupted:_say("受阻，保持潜行",.72)
                return
        &"Roll" when step_roll.active:
            var on_path:bool=step_roll.advance(self,t,dt)
            if not on_path or finished:
                step_roll.clear()
                _set_stance(STAND if _room(position,STAND,model.rotation.y) else CROUCH)
                if not on_path:
                    _say("前滚受阻，已停止",.6)
                    _queue=&""
                    velocity=Vector3.ZERO
                    action=&""
                    _play(&"Crouch" if stance==CROUCH else &"Idle",1.,.12)
                    return
        &"Roll", &"Slide":
            var v := 0.0
            var slide_time := t*.98
            if action == &"Slide":
                v = lerpf(5.1,1.15,smoothstep(.27,1.0,t))
                if slide_time>=.40 and slide_time<.68: _play(&"SlideHold",1,.05)
                elif slide_time>=.68:
                    if _room(position,STAND,model.rotation.y):
                        _play(&"SlideOut",1.67*.98/_duration,.055)
                    else: _play(&"Crouch",1,.21)
            else:
                v = 5.12*(1.0-smoothstep(.45,.93,t))
                if t>.64 and not _room(position,STAND,model.rotation.y):
                    _play(&"Crouch",1,.14)
            if action==&"Roll":v*=tuning.get_value(&"Roll","distance")/(5.12*.69*_duration)
            else:v*=tuning.get_value(&"Slide","distance")/(3.65825*_duration)
            velocity = _direction*v
            velocity.y = -1.0 if is_on_floor() else -4.0
            move_and_slide()
            if finished:
                var clear := _room(position,STAND,model.rotation.y)
                _set_stance(STAND if clear else CROUCH)
                if not clear: _play(&"Crouch",1,.09)
    if finished:
        var active := action
        if active != &"Pivot": velocity = Vector3.ZERO
        if _on_surface(active) or active==&"Mantle":
            position = _end
            velocity.y = -1.1
            move_and_slide()
            apply_floor_snap()
        if (_on_surface(active) or active in [&"Mantle",&"Slide",&"Roll",&"FrontFlip",&"BackFlip"]) and stick.length_squared()>.1:
            var dir := _orbit_ref * Vector3(stick.x,0,stick.y)
            var keep: float=RUN*links.carry(active)
            velocity = dir*(keep if Input.is_action_pressed(&"sprint") else WALK)
        action = &""
        _clock = 0.0
        _coyote = .065 if is_on_floor() else 0
        if stance==STAND and (stick.length_squared()<.01 or active==&"Plant" or _queue!=&""): _play(&"Idle",1,.115)
