extends Camera3D
## The follow lens owns its render clock, orbit, pointer and occlusion.
## The character remains the single owner of movement yaw and gameplay time.
const CAMERA_PITCH := 0.41
const CAMERA_RANGE := 4.12
var _pitch := CAMERA_PITCH
var zoom := CAMERA_RANGE
var _view_yaw := 0.0
var _view_pitch := CAMERA_PITCH
var _view_range := CAMERA_RANGE
var _view_height := 1.35
var _game_window := false
var _owns_mouse := false
var capture_frame := -1
var orbit:=Vector2.ZERO
var fades: Dictionary[Node3D, float] = {}
var _focus_joints:=PackedInt32Array()

func _init():
    name = "FollowCamera"
    top_level = true
    fov = 54.0
    near = 0.055

func bind_focus(sk:Skeleton3D):
    # The visible head and forearms can be over half a metre ahead of
    # the capsule during a crawl. Rebind on every creature swap.
    _focus_joints.clear()
    for name in [&"head",&"spine_03",&"pelvis",&"lowerarm_l",&"lowerarm_r",&"head_leaf",&"hand_l",&"hand_r"]:
        var index:=sk.find_bone(name)
        if index>=0:
            _focus_joints.append(index)

func start_mouse_look() -> void:
    # 只在正常启动的主场景中接管指针。自定义 SceneTree、后台测试和预览均跳过。
    if DisplayServer.get_name() == "headless" or Engine.is_editor_hint() or get_tree().get_script() != null:
        return
    var scene := get_tree().current_scene
    if scene != get_parent().get_parent() or scene.scene_file_path != "res://main.tscn":
        return
    _game_window = true
    get_window().focus_exited.connect(release_mouse_look)
    capture_mouse()


func capture_mouse() -> void:
    if not _game_window or not get_window().has_focus() or not get_window().visible:
        return
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    _owns_mouse = true
    # 舍弃系统把指针移到窗口中心时产生的移动量。
    capture_frame = Engine.get_process_frames()


func has_mouse_look() -> bool:
    return _owns_mouse and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func release_mouse_look() -> void:
    if has_mouse_look():
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    _owns_mouse = false

func _exit_tree() -> void:
    release_mouse_look()
    restore_panels()

func reset_view(a:CharacterBody3D) -> void:
    _pitch = CAMERA_PITCH
    zoom = CAMERA_RANGE
    _view_yaw = a._yaw
    _view_pitch = _pitch
    _view_range = zoom
    _view_height = height_for(a) if a.mountain else 1.35
    _place(a)
    # A station can put the camera behind both faces of an L. Fade
    # them on the teleport frame instead of flashing a solid wall.
    if a.mountain and a._anim:fade_panels(a,.1)

func start_orbit(yaw:float):
    orbit=Vector2(yaw,_pitch)

func drag(motion:Vector2,yaw:float,frozen:bool) -> float:
    if frozen:
        orbit.x=wrapf(orbit.x-motion.x*.0036,-PI,PI)
        orbit.y=clampf(orbit.y+motion.y*.003,-.17,1.19)
        return yaw
    _pitch=clampf(_pitch+motion.y*.003,-.17,1.19)
    return wrapf(yaw-motion.x*.0036,-PI,PI)

func wheel(button:int) -> void:
    if button==MOUSE_BUTTON_WHEEL_UP:zoom=maxf(2.45,zoom-.42)
    if button==MOUSE_BUTTON_WHEEL_DOWN:zoom=minf(7.8,zoom+.42)

func follow(a:CharacterBody3D,delta:float) -> void:
    # 镜头逐渲染帧更新，转向与物理帧率、慢动作倍率无关。
    var dt := delta / maxf(Engine.time_scale, 0.001)
    _view_yaw = orbit.x if a.frozen else a._yaw
    var target_height:=_paused_height(a) if a.frozen else height_for(a)
    _view_height = lerpf(_view_height, target_height, 1.0 - exp(-(14. if a.frozen else 7.5) * dt))
    _view_range = lerpf(_view_range, zoom, 1.0 - exp(-18.0 * dt))
    var floor_limit := asin(clampf((0.15 - _view_height) / _view_range, -1.0, 1.0))
    _view_pitch = maxf(orbit.y if a.frozen else _pitch, floor_limit)
    _place(a)
    fade_panels(a,dt)

func height_for(a:CharacterBody3D) -> float:
    var height := 0.43 if a._pose == a.PRONE else (0.96 if a._pose == a.DUCK else 1.35)
    if a._goal > 0.0 and a._duration>0.:
        var goal := 0.43 if a._goal == a.PRONE else (0.96 if a._goal == a.DUCK else 1.35)
        height = lerpf(height, goal, smoothstep(0.0, 1.0, a._elapsed / a._duration))
    # Preserve a ground reference during the ballistic arc. Following every
    # centimetre of the jump with the camera hides the impulse and touchdown.
    var level:=a.global_position.y
    if a._action==&"" and a._air_time>0.:
        level=lerpf(level,a._launch_plane,.66)
    if (a._action.contains("flip") or a._action in a.RefMoves.FLIPS or a._action.ends_with("moon_twist") or a._action==&"wall_rebound") and a._approach<=0.:
        var phase:float=a._elapsed/a._duration
        var ease_in:=smoothstep(0.,.14,phase)*(1.-smoothstep(.84,1.,phase))
        var baseline:float=a._start.y
        if a._flight:
            var lift:float=a._flight.terrain.rise if a._flight.terrain.active else -a._flight.drop
            baseline+=lift*smoothstep(.30,1.0,a._flight.phase(a._elapsed))
        level=lerpf(level,baseline,.75)
        height-=.25*ease_in
    elif a._action in a.ROLLS:
        height-=.47*smoothstep(0.,.22,a._elapsed/a._duration)*(1.-smoothstep(.70,1.,a._elapsed/a._duration))
    return level+height*a.fit.ratio

func _paused_height(a:CharacterBody3D) -> float:
    var sk:=a._anim.get_parent() as Skeleton3D
    var low:=INF
    var high:=-INF
    for joint in range(1,sk.get_bone_count()):
        var value:=sk.to_global(sk.get_bone_global_pose(joint).origin).y
        low=minf(low,value)
        high=maxf(high,value)
    return maxf(.40,(low+high)*.5+.12)

func _place(a:CharacterBody3D) -> void:
    var origin: Vector3=a.recent.current().origin if a.recent.offset else a.global_position
    var pivot := Vector3(origin.x, _view_height, origin.z)
    var back := Vector3.BACK.rotated(Vector3.UP, _view_yaw)
    global_position = pivot + (back * cos(_view_pitch) + Vector3.UP * sin(_view_pitch)) * _view_range
    if a.mountain:
        # Keep the whole sight line above convex rises, including replays.
        var eye:=global_position
        var lift:=0.
        for i in range(1,10):
            var t:=i/9.
            var at:=pivot.lerp(eye,t)
            lift=maxf(lift,(a.mountain.level(at.x,at.z)+.18-at.y)/t)
        global_position.y+=lift
    look_at(pivot)

func fade_panels(a:CharacterBody3D,dt:float) -> void:
    var eye := global_position
    var sample:Dictionary=a.recent.current()
    var origin: Vector3=sample.get("origin",a.global_position)
    var height: float=sample.get("height",a._pose)
    var points:=PackedVector3Array([origin+Vector3.UP*height*.28,origin+Vector3.UP*height*.80])
    var sk:=a._anim.get_parent() as Skeleton3D
    for index in _focus_joints:
        points.append(sk.to_global(sk.get_bone_global_pose(index).origin))
    for body in a._panels:
        var fade := fades.get(body, 0.0) as float
        # 回显时多留一点边缘容差，避免贴着遮挡边界时闪烁。
        var box:AABB = a._panels[body].grow(0.12 if fade > 0.0 else 0.05)
        var blocked:=false
        for i in points.size():
            # Do not hide the support itself merely because the elbow
            # is close to it. Only consider an intervening section.
            var point:=points[i]
            if i>=2:
                point=point.move_toward(eye,.14)
            if box.intersects_segment(eye,point)!=null:
                blocked=true
                break
        # The upper edge of a solid wall is also a handhold. Keep it
        # legible through the fade when the camera is on the other side.
        var target := (0.77 if body.is_in_group(&"wall") else 0.91) if blocked else 0.0
        if fade != target:
            _set_fade(body, move_toward(fade, target, dt * (14.0 if blocked else 6.0)))


func _set_fade(body: Node3D, fade: float) -> void:
    fades[body] = fade
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        for child in body.get_children():
            if child is GeometryInstance3D:
                child.transparency = fade
    else:
        body.visible = fade < 0.45


func restore_panels() -> void:
    for body in fades:
        if is_instance_valid(body):
            _set_fade(body, 0.0)
    fades.clear()
