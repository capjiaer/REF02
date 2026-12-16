extends SceneTree
## Run from the repository root: godot --headless --path godot --script ../tests/smoke.gd
## Test the shipped scene, not a mock character. No simulated OS/input events.

const CLIPS := [
	"moon_twist", "run_moon_twist", "wall_rebound",
	"idle", "walk", "run", "parkour_run", "crouch_idle", "crouch_walk", "crawl", "jump_start",
	"jump_air", "jump_land", "frontflip", "backflip", "sideflip", "sideflip_left",
	"roundoff_backflip", "run_roundoff_backflip",
	"run_frontflip", "run_backflip", "run_sideflip", "run_sideflip_left",
	"run_jump_start", "run_jump_air", "run_jump_land", "run_jump_r_start", "run_jump_r_air", "run_jump_r_land",
	"crouch_enter", "crouch_exit", "crawl_enter", "crawl_exit", "crouch_to_prone", "prone_to_crouch",
	"walk_jump_start", "walk_jump_air", "walk_jump_land", "walk_jump_r_start", "walk_jump_r_air", "walk_jump_r_land",
	"walk_crouch", "crouch_walk_rise", "backstep",
	"walk_start", "walk_stop", "walk_stop_mirror", "run_start", "run_stop", "run_stop_mirror",
	"walk_left_turn","walk_right_turn","run_left_turn","run_right_turn",
	"walk_to_run","walk_to_run_mirror","run_to_walk","run_to_walk_mirror",
	"walk_crouch_mirror","crouch_walk_rise_mirror","run_crouch","run_crouch_mirror",
	"crouch_run_rise","crouch_run_rise_mirror","crawl_back",
	"walk_turn", "run_turn", "step_left", "step_right",
	"strafe_left", "strafe_right", "walk_back", "crouch_left", "crouch_right", "crouch_back",
	"pivot_left", "pivot_right",
	"vault", "run_vault", "wall", "wall_down", "wall_drop", "mantle", "mantle_down", "mantle_drop",
	"ledge_brace", "ledge_recover",
	"roll", "run_roll", "landing_roll", "wave", "look"
]
const REF_VARIANTS := ["ref_043_r","ref_044_r","ref_061_r","ref_043_flow","ref_043_flow_r",
    "ref_061_flow","ref_061_flow_r","ref_slide","ref_060_old","ref_043_root","ref_144"]
const DT := 1.0 / 60.0

static func expected_clips() -> Array:
	var result := CLIPS + REF_VARIANTS
	for n in range(1,66):
		result.append("ref_%03d" % n)
	return result

var runner
var player: AnimationPlayer
var failures := 0


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60
	create_timer(10.0).timeout.connect(func():
		printerr("SMOKE_FAILED  测试意外中断或超时")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	var packed := load("res://main.tscn") as PackedScene
	if not _check(packed != null, "main.tscn 加载失败"):
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)
	runner = scene.get_node_or_null("Runner")
	if not _check(runner is CharacterBody3D and scene.has_node("Arena"), "缺少 Runner 或 Arena"):
		quit(1)
		return
	runner.set_physics_process(false)
	# All manual steps below execute in a physics frame. move_and_slide uses its delta.
	await physics_frame
	await physics_frame
	_validate_assets()
	if failures == 0:
		_camera()
		_actions()
		_crawl_pause()
		_obstacles()
	if failures == 0:
		print("SMOKE_OK  meshes=8 bones=101 clips=",expected_clips().size()," lanes=3")
	else:
		printerr("SMOKE_FAILED  failures=", failures)
	quit(0 if failures == 0 else 1)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		push_error(message)
	return condition


func _validate_assets() -> void:
	var meshes: Array = runner.find_children("*", "MeshInstance3D", true, false)
	var rigs: Array = runner.find_children("*", "Skeleton3D", true, false)
	var players: Array = runner.find_children("*", "AnimationPlayer", true, false)
	_check(meshes.size() == 8, "龙娘灰模的 8 个网格不完整，实际 %d" % meshes.size())
	if not _check(rigs.size() == 1 and players.size() == 1, "角色应有唯一骨架及动画播放器"):
		return
	var rig: Skeleton3D = rigs[0]
	_check(rig.get_bone_count() == 101 and rig.find_bone("wing_finger4b_l")>=0 and rig.find_bone("tail_tip")>=0,
		"龙娘应有 66 根主骨和 35 根扩展骨")
	for mesh in meshes:
		_check(mesh.mesh != null and mesh.skin != null and mesh.skin.get_bind_count() > 0
			and mesh.get_node_or_null(mesh.skeleton) == rig,
			"%s 未绑定主骨架" % mesh.name)
	player = players[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in expected_clips():
		if not _check(player.has_animation(clip), "缺少动画 " + clip):
			continue
		var anim := player.get_animation(clip)
		player.stop()
		player.play(clip, 0.0)
		player.seek(0.0, true)
		if clip in ["wall", "crawl", "frontflip", "backflip", "sideflip", "sideflip_left", "wave", "idle"]:
			var left := rig.find_bone("hand_l")
			var right := rig.find_bone("hand_r")
			var min_span := INF
			for t in [0.05, 0.18, 0.31, 0.5, 0.88]:
				player.seek(anim.length * t, true)
				var a := rig.get_bone_global_pose(left).origin
				var b := rig.get_bone_global_pose(right).origin
				min_span = minf(min_span, a.distance_to(b))
				if clip == "wall" and t == 0.18:
					_check(a.distance_to(b) < 0.66 and minf(a.y,b.y) > 1.0,
						"攀墙支撑时两手必须收至肩宽、位于墙沿")
			_check(min_span < 1.08, clip + " 双臂持续平举，检查 IK/FK 通道")
			player.seek(0.0, true)
		var initial: Array[Transform3D] = []
		for i in rig.get_bone_count():
			initial.append(rig.get_bone_pose(i))
		var animated := false
		for fraction in [0.19, 0.39, 0.63, 0.87]:
			player.seek(anim.length * fraction, true)
			for i in rig.get_bone_count():
				var pose := rig.get_bone_pose(i)
				_check(pose.is_finite(), "%s 骨骼 %d 变换无效" % [clip,i])
				if not pose.is_equal_approx(initial[i]):
					animated = true
		_check(animated, clip + " 无有效骨骼运动")
	player.stop()


func _step(key := 0, direction := Vector3.ZERO) -> void:
	runner._key = key
	runner._drive(DT, int(direction.x), int(direction.z), false)


func _spawn(lane := 2) -> void:
	runner.reset_player(lane)
	for i in 4:
		_step()
	_check(runner.is_on_floor() and runner.position.distance_to(Vector3((lane-2)*4,0,4)) < 0.02,
		"跑道 %d 初始站位异常" % lane)


func _camera() -> void:
	_spawn()
	var cam: Camera3D = runner.get_node("FollowCamera")
	var heading: Vector3 = runner._facing
	runner._rotate_view(Vector2(PI / (2 * 0.0036), 0))
	runner._process(DT)
	_check(-cam.global_basis.z.x > 0.8, "鼠标水平转向未更新相机")
	_check(runner._facing == heading, "静止环视不应旋转角色")
	runner._rotate_view(Vector2(0, 1800))
	runner._process(DT)
	_check(cam.global_position.y > runner.global_position.y and cam.global_transform.is_finite(),
		"俯仰视角异常")
	runner.reset_player()


func _motion(key: int, clip: String, end_z: float, min_peak: float, end_x := 0.0) -> void:
	var start: Vector3 = runner.position
	var rig: Skeleton3D = runner.find_children("*", "Skeleton3D", true, false)[0]
	var hips := rig.find_bone("pelvis")
	var max_drift := 0.0
	var peak := 0.0
	var seen := {}
	var path: PackedVector3Array = player.get_animation(clip).get_meta("trajectory",PackedVector3Array())
	if clip.contains("flip"):
		_check(path.size()>=90,clip+" 未导入原始位移轨迹")
	if clip == "sideflip_left":
		runner._key = KEY_X
		runner._check_interaction(-1)
	for i in 180:
		_step(key if i == 0 and clip!="sideflip_left" else 0)
		if not path.is_empty() and runner._action==clip and runner._elapsed>0.0:
			var tick := roundi((path.size()-1)*runner._elapsed/runner._duration)
			var raw := path[tick]
			var expected: Vector3 = runner._start + Vector3(-raw.x,raw.y,-raw.z)
			_check(runner.position.distance_to(expected)<0.006,clip+" 物理轨迹偏离动捕，帧 "+str(i))
		seen[player.current_animation] = true
		peak = maxf(peak, runner.position.y)
		var pos: Vector3 = rig.to_global(rig.get_bone_global_pose(hips).origin) - runner.global_position
		max_drift = maxf(max_drift, Vector2(pos.x, pos.z).length())
	var end: Vector3 = runner.position
	print(clip, "  start=", start, "  end=", end, "  peak=%.3f" % peak)
	_check(seen.has(clip) and peak >= min_peak, clip + " 未播放或高度不足")
	_check(max_drift < 0.65, clip + " 模型和碰撞体错位超过 65 厘米")
	_check(runner.is_on_floor() and runner._action == &"" and absf(end.y) < 0.03
		and absf(end.x-start.x-end_x) < 0.03 and absf(end.z - end_z) < 0.08,
		clip + " 结束位置或落地状态异常")
	_check(runner.get_collision_exceptions().is_empty(), clip + " 遗留碰撞例外")
	if key == KEY_SPACE:
		_check(seen.has("jump_air") and seen.has("jump_land"), "跳跃缺少空中或落地阶段")
		_check(peak < 0.51, "单次原地跳跃高度超出腾空时长对应的抛物线")


func _transition(key: int, clip: String) -> void:
	_step(key)
	_check(runner._action==clip, "切换姿势片段有误 "+clip)
	for i in 135:
		if runner._action==&"":
			break
		_step()
	_step()
	_check(runner._action==&"" and runner.is_on_floor(), "切换姿势未完成 "+clip)


func _actions() -> void:
	for test in [[KEY_Q,"frontflip",0.425,0.65], [KEY_E,"backflip",5.642,0.48],
			[KEY_V,"roll",0.101,0.0], [KEY_G,"wave",4.0,0.0], [KEY_SPACE,"jump_start",4.0,0.48]]:
		_spawn()
		_motion(test[0],test[1],test[2],test[3])
	_spawn()
	_motion(KEY_X,"sideflip",4.0,0.53,3.351)
	_spawn()
	_motion(KEY_X,"sideflip_left",4.0,0.53,-3.351)
	_spawn()
	for i in 45:
		runner._drive(DT, 0, -1, true)
	_check(player.current_animation=="parkour_run" and absf(runner.get_real_velocity().length()-4.90)<0.03,"冲刺速度与实录不匹配")
	_spawn()
	_transition(KEY_C,"crouch_enter")
	_check(player.current_animation == "crouch_idle", "下蹲失败")
	var target := float(player.get_animation("walk").get_meta("speed_mps"))*.80
	for i in 45:
		_step(0,Vector3.FORWARD)
	_check(player.current_animation == "crouch_walk" and absf(runner.speed_mps-target)<0.002 and
		absf(4.-runner.position.z-target*DT*45.)<.04, "潜行未达到步行速度的 80%")


func _crawl_pause() -> void:
	_spawn(1)
	var rig: Skeleton3D = runner.find_children("*", "Skeleton3D", true, false)[0]
	var head := rig.find_bone("head")
	if not _check(head >= 0, "未找到头部骨骼"):
		return
	_transition(KEY_Z,"crawl_enter")
	for i in 25:
		_step()
	var resting_head := rig.to_global(rig.get_bone_global_pose(head).origin)
	_check(resting_head.y < 0.75, "原地趴下时混合动画提前暂停，角色仍然直立")
	for cycle in 2:
		# Include the last braking step before checking the frozen pose.
		for i in 4:
			_step()
		_check(runner.speed_mps<.01, "匍匐松键后未及时停住")
		var paused := player.current_animation_position
		for i in 12:
			_step()
		_check(is_equal_approx(player.current_animation_position, paused), "静止时仍在播放匍匐")
		var start:float=runner.position.z
		for i in 24:
			_step(0, Vector3.FORWARD)
		var advanced := fposmod(player.current_animation_position-paused, player.current_animation_length)
		var distance:float=start-runner.position.z
		var clip_speed:=float(player.get_animation("crawl").get_meta("speed_mps"))
		_check(player.current_animation == "crawl" and distance>.42 and absf(advanced*clip_speed-distance)<.002,
			"恢复移动后匍匐动画与位移不符")
	_transition(KEY_Z,"crawl_exit")
	for i in 20:
		_step()
	_check(rig.to_global(rig.get_bone_global_pose(head).origin).y > 1.25, "离开匍匐后未恢复站姿")


func _obstacles() -> void:
	for lane in [2,3,1]:
		_spawn(lane)
		for i in 185:
			_step(0,Vector3.FORWARD)
		_check(player.current_animation == "walk" and absf(runner.position.z+1.0) < 0.15,
			"跑道 %d 未走到交互距离" % lane)
		if lane == 2:
			_motion(KEY_F, "vault", -3.882, 0.90)
		elif lane == 3:
			_step(KEY_F)
			for i in 180:
				_step(0,Vector3.FORWARD)
			_check(absf(runner.position.y-1.85)<.005 and runner.is_on_floor(), "攀上高墙后应能站稳")
			_check(runner._route.clip == &"wall_down", "缺少墙顶交互")
			_step(KEY_F)
			for i in 200:
				_step()
			_check(runner._action == &"" and runner.is_on_floor() and runner._facing.z > .99 and
				runner.position.z < -3.0 and absf(runner.position.y)<.004, "缓降未在墙背面向墙落地")
		else:
			for i in 40:
				_step(0, Vector3.FORWARD)
			_check(runner.position.z > -1.8, "站立状态穿过了通道顶板")
			_transition(KEY_Z,"crawl_enter")
			var ticks := ceili(6.7 / (DT * .70 * float(player.get_animation("walk").get_meta("speed_mps"))))
			for i in ticks:
				_step(KEY_Z if i == ticks/3 else 0,Vector3.FORWARD)
				if i == ticks/3:
					_check(runner._pose == runner.PRONE and player.current_animation == "crawl",
						"顶板下应阻止直接站起")
			_transition(KEY_Z,"crawl_exit")
			print("crawl  end=", runner.position)
			_check(runner.position.z < -6.5 and runner._pose == runner.HEIGHT
				and runner.is_on_floor(), "未能穿过通道并恢复站姿")
