extends SceneTree
## Drive the real views. The inspector may seek an unrelated clip, but must
## return the original free-action clock and preserve the active capsule.
const DT:=1./60.
var world
var actor
var studio
var errors:=0
var detailed: bool="--detailed" in OS.get_cmdline_user_args()

func _initialize() -> void:
    create_timer(45.).timeout.connect(func(): quit(1))
    _run.call_deferred()

func check(ok: bool, why: String) -> void:
    if not ok:
        if errors<12:
            push_error(why)
        errors+=1

func press(code: int) -> void:
    var e:=InputEventKey.new()
    e.pressed=true
    e.physical_keycode=code
    actor._unhandled_input(e)
    world._unhandled_input(e)

const Envelope=preload("res://library/movement/motion_envelope.gd")

# Whole-body clearance is the fast path. It must never discard an arm or
# leg that the detailed query could hit, including at a new body scale.
func _bounds(clip:Animation,id:String) -> void:
    var n:=ceili((int(clip.get_meta("frames"))-1)/3.)
    var details:Array=clip.get_meta("clearance_detail",[])
    if id in ["ref_053","ref_054","ref_058","ref_059","step_left","step_right"]:
        var local:Array=clip.get_meta("clearance_frames",[])
        check(local.size()==int(clip.get_meta("frames"))*Envelope.REGIONS.size(),"逐帧身体分区不完整 "+id)
    if details.size()!=n*Envelope.REGIONS.size():
        check(false,"身体分区数量错误 "+id)
        return
    for ratio:float in [.70,1.,1.1]:
        var volumes:=Envelope.volumes(clip,ratio,null)
        check(volumes.size()==n,"身体范围未覆盖完整动作 "+id)
        for i in volumes.size():
            var parts:=Envelope.parts(i,clip,ratio,null)
            var merged:AABB=parts.front()
            for part in parts:merged=merged.merge(part)
            var close:=merged.position.distance_to(volumes[i].position)<.00001 and merged.end.distance_to(volumes[i].end)<.00001
            check(merged.has_volume() and close,"身体分区与整体范围不符 %s 区间%d 倍率%.2f"%[id,i,ratio])

func _catalog() -> void:
    var player: AnimationPlayer=studio.player
    var names: Array=studio.names
    check(names.size()==player.get_animation_list().size(),"动作索引数量错误")
    for id in names:
        var clip:=player.get_animation(id)
        check(clip!=null,"没有动作 "+id)
        if not clip:
            continue
        studio.select_clip(id)
        check(not clip.get_meta("source","").is_empty(),"缺少出处 "+id)
        check(clip.get_meta("group")==studio.records[id].group,"分组不一致 "+id)
        var trail: PackedVector3Array=clip.get_meta("trajectory",PackedVector3Array())
        check(studio.records[id].requires_path==(not trail.is_empty()),"根位移标记失效 "+id)
        check(studio.records[id].check_space==clip.has_meta("clearance"),"空间检查标记失效 "+id)
        if clip.has_meta("clearance"):_bounds(clip,id)
        for row in studio.marks:
            check(row[1]>0 and row[1]<studio.duration*60.,"标记越界 "+id)
        for t in [0.,.21,.50,.88,1.]:
            studio.seek_to(studio.duration*t)
            check(studio.model.global_transform.is_finite() and studio.camera.global_transform.is_finite(),"检视坐标错误 "+id)
            check(player.current_animation==studio.current,"检视跳到了错误片段 "+id)
            if not trail.is_empty() and t==1.:
                check((studio.model.position-Vector3.UP*studio._offset).distance_to(trail[-1])<.001,"检视根位移错误 "+id)
    for jump in ["jump_","walk_jump_","walk_jump_r_","run_jump_","run_jump_r_"]:
        studio.select_clip(jump+"start")
        studio.seek_to(player.get_animation(jump+"start").length+.16)
        check(studio.current==jump+"air" and studio.model.position.y>.1,"起跳段未连到腾空 "+jump)
        studio.seek_to(studio.duration-.05)
        check(studio.current==jump+"land","腾空段未接落地 "+jump)

func _appearance(hidden_parts:=false) -> void:
    var skin: MeshInstance3D=studio.model.find_child("Mannequin",true,false)
    var eyes: MeshInstance3D=studio.model.find_child("Eyes",true,false)
    check(skin.visible and eyes.visible,"人体或眼窝填充缺失")
    var clay:=skin.get_active_material(0) as ShaderMaterial
    for i in eyes.mesh.get_surface_count():
        var eye:=eyes.get_active_material(i) as ShaderMaterial
        if detailed:
            check(eye.shader==preload("res://library/iris.gdshader"),"原外观未恢复眼部材质")
        else:
            check(eye==clay and clay.shader==preload("res://library/clay.gdshader") and not clay.next_pass,
                "纯灰模的眼部着色或描边未关闭")
    for mesh in studio.model.find_children("*","MeshInstance3D",true,false):
        if mesh.name in [&"Hair",&"Brows",&"Lashes"]:
            check(mesh.visible==(detailed and (mesh.name!=&"Hair" or not hidden_parts)),"检视时头发或眉睫显隐错误 "+mesh.name)
        elif mesh.name==&"Tail":
            check(mesh.visible==(studio.Avatar.with_tail and not hidden_parts),"尾巴显隐错误")
        elif mesh.name in [&"Wings",&"Horns"]:
            check(mesh.visible!=hidden_parts,"检视时龙形部件显隐错误 "+mesh.name)

func _face() -> void:
    _appearance()
    var skin: MeshInstance3D=studio.model.find_child("Mannequin",true,false)
    var lash: MeshInstance3D=studio.model.find_child("Lashes",true,false)
    var brow: MeshInstance3D=studio.model.find_child("Brows",true,false)
    var expression: RefCounted=studio.model.get_meta("expression")
    for clip in expression.cues:
        check(studio.player.has_animation(clip),"表情引用了缺失片段 "+clip)
        for time in expression.cues[clip].get("blink_s",[]):
            check(time>.08 and time+.15<studio.player.get_animation(clip).length,"眨眼超出片段 "+clip)
    for pair in [["idle",1.85,"eyeBlink",.99,lash],["wave",.88,"mouthSmile",.29,null],["wall",.80,"browDown",.25,brow]]:
        studio.select_clip(pair[0],pair[1])
        for mesh in [skin,pair[4]]:
            if not mesh:
                continue
            for side in ["Left","Right"]:
                var idx: int=mesh.find_blend_shape_by_name(pair[2]+side)
                check(idx>=0,"缺少形变 "+pair[2]+side)
                if idx>=0:
                    var weight: float=mesh.get_blend_shape_value(idx)
                    check(weight>=pair[3] if detailed else is_zero_approx(weight),"表情权重错误 "+pair[2]+side)
    studio.select_clip("look",1.38)
    var head:=int(studio.skeleton.find_bone(&"head"))
    var delta: Basis=studio.skeleton.get_bone_global_pose(head).basis*studio.skeleton.get_bone_global_rest(head).basis.inverse()
    check(absf((delta*Vector3.BACK).x)>.48,"环顾丢失头部转向")
    studio.select_clip("idle",1.85)
    press(KEY_Y)
    check(expression.values==Vector3.ZERO,"量体时表情未归零")
    press(KEY_Y)
    check(expression.values.x>.99 if detailed else expression.values==Vector3.ZERO,"离开量体时表情时间不一致")

func _tape() -> void:
    press(KEY_Y)
    _appearance()
    check(studio.measuring and not studio._feature.visible,"量体仍显示障碍")
    var data: Dictionary=studio.rig_data
    check(data.profile==world.body.get_meta("profile"),"量体切错体型")
    press(KEY_4)
    check(studio.portrait and studio.camera.size<.7 and studio.camera.global_transform.is_finite(),"头部检视异常")
    for i in 3:
        press(KEY_1+i)
        check(not studio.portrait and studio.camera.size>2.,"未回到量体全身视图")
        check(absf(studio.yaw-i*PI*.5)<.0001 and absf(studio.pitch)<.0001,"三视图机位错误")
        var metrics: Dictionary=data.sections[studio.SECTIONS[i]]
        var distance:=0.
        var ring: Array=metrics.hull_xz
        for n in ring.size():
            distance+=Vector2(ring[n][0],ring[n][1]).distance_to(Vector2(ring[n-1][0],ring[n-1][1]))
        check(absf(metrics.length_m-distance)<.001,"截面周长不一致")
    var sk: Skeleton3D=studio.skeleton
    for b in sk.get_bone_count():
        if not sk.get_bone_name(b).begins_with("tail_"):
            check(sk.get_bone_global_pose(b).is_equal_approx(sk.get_bone_global_rest(b)),"量体没有恢复初始骨架")
    if studio.Avatar.with_tail and sk.find_bone("tail_tip")>=0:
        var tip:=sk.get_bone_global_pose(sk.find_bone("tail_tip")).origin
        check(absf(tip.x)>.35 and tip.y>.08,"背面看不见待机尾")
    press(KEY_V)
    _appearance(true)
    for b in sk.get_bone_count():
        check(sk.get_bone_global_pose(b).is_equal_approx(sk.get_bone_global_rest(b)),"净体量体没有恢复全部初始骨架")
    for piece in studio._accessories:
        check(not piece.visible,"遮挡的部件仍显示")
    press(KEY_V)
    _appearance()
    press(KEY_Y)
    _appearance()
    check(not studio.measuring,"未退出量体")

func _run() -> void:
    world=load("res://main.tscn").instantiate()
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    studio=world.get_node("Studio")
    await physics_frame
    await physics_frame
    for i in 4:
        actor._drive(DT,0,0,false)
    press(KEY_Q)
    for i in 37:
        actor._drive(DT,0,0,false)
    press(KEY_P)
    var stamp: float=actor._elapsed
    var direction: float=actor._yaw
    actor._rotate_view(Vector2(240.,50.))
    actor._physics_process(DT)
    check(actor.frozen and actor._elapsed==stamp and actor._yaw==direction,"定格时发生位移或转向")
    press(KEY_N)
    actor._physics_process(DT)
    actor._physics_process(DT)
    check(actor.frozen and absf(actor._elapsed-stamp-DT)<.00001,"单帧步进没有只走一帧")
    var before: Vector3=actor.position
    stamp=actor._elapsed
    press(KEY_M)
    check(studio.active and not studio.playing and studio.selected=="frontflip","检视台未同步训练场定格帧")
    check(studio.camera.current and not actor.visible,"训练场仍显示在检视台")
    press(KEY_PERIOD)
    press(KEY_COMMA)
    check(absf(studio.at-stamp)<.0001,"来回逐帧不一致")
    var start: String=studio.selected
    press(KEY_RIGHT)
    check(studio.records[studio.selected].group!=studio.records[start].group,"换组没有生效")
    start=studio.selected
    press(KEY_DOWN)
    check(studio.selected!=start,"切动作没有生效")
    press(KEY_B)
    for i in 3:
        _catalog()
        _face()
        _tape()
        var seek: float=studio.at
        press(KEY_T)
        check(absf(studio.at-seek)<.00001 and world.get_node("HUD").skeleton==studio.skeleton,"切体型后检视重置")
    press(KEY_M)
    check(not studio.active and actor.visible and actor._camera.current,"未返回训练场")
    check(actor.position.distance_to(before)<.0001 and actor._elapsed==stamp and actor._action=="frontflip","检视改变了实机状态")
    press(KEY_P)
    for i in 155:
        actor._drive(DT,0,0,false)
    check(actor.is_on_floor() and not actor.frozen and actor._action==&"","恢复后未正常落地")
    print("STUDIO_OK" if errors==0 else "STUDIO_FAILED "+str(errors))
    quit(1 if errors else 0)
