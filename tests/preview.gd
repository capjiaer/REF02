extends SceneTree
## Replay every selector and each sub-mode using the production SubViewport.
## A detached path prevents this test from touching a player's own choices.
const Choices=preload("res://library/motion_choices.gd")
const CORE:={
    "links":["ref_043_flow","ref_043_flow","ref_043_flow"],"response":["walk","walk"],"direction":["walk","strafe_right"],
    "run":["parkour_run","run","ref_010"],"starts":["run_start","ref_011"],
    "jog":["ref_060","ref_060_old"],"walk":["walk","ref_002"],
    "strafe":["strafe_left","ref_003"],"idle":["idle","ref_001"],
    "front":["frontflip","ref_043","ref_061"],"back":["backflip","ref_044"],
    "side":["sideflip","sideflip","ref_059"],"roll":["roll","ref_045"],
    "dodge":["step_right","ref_054"],"jump":["jump_air","ref_018"],
    "air":["ref_061","ref_043"],"duck":["crouch_exit","ref_022"],
    "sneak":["crouch_walk","ref_023"],"prone":["crawl_exit","ref_033"],
    "crawl":["crawl","ref_028"],"turn":["walk_turn","ref_013"]
}
# These are the independently required sub-modes, including both sprint
# directions. Check the actual selector IDs, not a historical grand total.
const REQUIRED_MODES:={"links":5,"response":2,"direction":2,"strafe":3,"front":2,
    "back":2,"side":5,"roll":2,"dodge":2,"air":2,"sneak":4,"crawl":2,"turn":2}
var scene
var a
var menu
var pr
var bad:=0
var cases:=0
var runs:=0
var dt:=1./60.
var path:="user://motion_preview_test_%s.json"%OS.get_process_id()

func _initialize():
    Engine.physics_ticks_per_second=60
    run.call_deferred()

func expect(ok:bool,label:String):
    cases+=1
    if ok:return
    if bad<12:push_error(label)
    bad+=1

func key(code:int):
    for down in [true,false]:
        var e:=InputEventKey.new()
        e.keycode=code
        e.physical_keycode=code
        e.pressed=down
        root.push_input(e,true)

func click(at:Vector2,button:=MOUSE_BUTTON_LEFT):
    var pos:Vector2=menu._offset+at*menu._scale
    for down in [true,false]:
        var e:=InputEventMouseButton.new()
        e.button_index=button
        e.position=pos
        e.pressed=down
        root.push_input(e,true)

func rendered_ui():
    # Also run the same test with a display to cover mouse hit areas.
    if DisplayServer.get_name()=="headless":return
    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    expect(menu.points.size()>12,"缺少点击区域")
    click(Vector2(83,100))
    await process_frame
    await RenderingServer.frame_post_draw
    click(Vector2(580,298))
    expect(pr.family=="run" and menu.draft.run=="regular","点击常规奔跑")
    click(Vector2(1045,236),MOUSE_BUTTON_WHEEL_UP)
    expect(pr.zoom>1.,"缩放")
    click(Vector2(1254,712))
    expect(pr.zoom==1.,"重置视角")
    click(Vector2(910,714))
    expect(pr.paused,"鼠标暂停")
    click(Vector2(1029,714))
    expect(not pr.paused,"鼠标重播")
    click(Vector2(161,350))
    expect(pr.family=="starts" and menu.draft.starts=="company","点击动作名称")

func test_episode(line:Array,n:int,variant:int) -> void:
    var family:String=line[0]
    var data:Dictionary=a.choices.selected.duplicate()
    data[family]=line[n][0]
    pr.select(family,data,variant)
    var seen:={}
    var label:="%s / %.2f / %s / %s / %d"%[pr.profile,a.fit.height,family,line[n][0],variant]
    var grounded:=false
    var visible_pose:=true
    for tick in roundi(pr.duration/dt):
        pr.advance(dt)
        seen[pr.runner._anim.current_animation]=true
        grounded=grounded or pr.runner.is_on_floor()
        if tick%3==0:
            var sk:Skeleton3D=pr._sk
            for i in sk.get_bone_count():
                if not pr.Avatar.with_tail and sk.get_bone_name(i).begins_with("tail"):continue
                var p:Vector2=pr.camera.unproject_position(sk.to_global(sk.get_bone_global_pose(i).origin))
                if p.x<0. or p.x>pr.size.x or p.y<0. or p.y>pr.size.y:
                    visible_pose=false
    runs+=1
    expect(grounded and pr.runner.position.y>-.04,label+" 无地面")
    expect(visible_pose,label+" 骨架越出预览窗口")
    expect(pr.runner.choices.selected[family]==line[n][0],label+" 选择未传入预览")
    if variant==0:
        var expected:String=CORE[family][n-3]
        if family in ["direction","response"]:
            if expected=="walk" and data.walk=="company":expected="ref_002"
            if expected=="strafe_right" and data.strafe=="company":expected="ref_004"
        expect(expected in seen or (expected+"_r") in seen or (expected=="ref_013" and "ref_014" in seen),
            label+" 缺 "+expected+" "+str(seen.keys()))
    elif family=="side":
        var company:=n==5 or (n==3 and variant==3)
        var expected:String=["sideflip","sideflip_left","run_sideflip","sideflip","run_sideflip_left"][variant]
        if company:expected="ref_058" if variant in [1,4] else "ref_059"
        expect(expected in seen,label+" 方向不符 "+expected+" "+str(seen.keys()))
    elif family=="links" and variant==2:
        expect(("ref_045" in seen or "roll" in seen) and ("ref_043" in seen or "ref_043_r" in seen),label+" 没有从滚翻接前翻 "+str(seen.keys()))
    elif family=="links" and variant==3:
        expect("ref_045" in seen or "run_roll" in seen,label+" 没有从跳跃接滚翻 "+str(seen.keys()))
    elif family=="links" and variant==4:
        expect("ref_slide" in seen and ("jump_air" in seen or "ref_018" in seen or "walk_jump_air" in seen or "walk_jump_r_air" in seen or "run_jump_air" in seen or "run_jump_r_air" in seen),label+" 没有从滑铲接跳 "+str(seen.keys()))
    elif family=="front":
        var expected:String=["run_frontflip","ref_043_flow","ref_061_flow"][n-3]
        expect(expected in seen or (expected+"_r") in seen,label+" 未助跑")
    elif family=="air":
        expect(("backflip" if n==3 else "ref_044") in seen,label+" 未接后翻")
    elif family=="crawl":
        expect(("crawl_back" if n==3 else "ref_029") in seen,label+" 未后退")
    elif family=="turn":
        expect(("pivot_left" if n==3 else "ref_015") in seen,label+" 未原地转身")
    pr.advance(dt)

func required_episodes() -> int:
    var expected:=0
    for family in CORE:expected+=CORE[family].size()*REQUIRED_MODES.get(family,1)
    return expected

func all_options():
    var visited:={}
    var families:={}
    for page in Choices.PAGES:
        for line in page:
            var family:String=line[0]
            var modes:=maxi(1,pr.OPTIONS.get(family,[]).size())
            expect(not families.has(family) and CORE.has(family),"重复或未知预览组 "+family)
            families[family]=true
            expect(line.size()-3==CORE.get(family,[]).size() and modes==REQUIRED_MODES.get(family,1),"选项或模式缺失 "+family)
            for n in range(3,line.size()):
                for mode in modes:
                    test_episode(line,n,mode)
                    var entry:=[pr.family,pr.runner.choices.selected[family],pr.mode]
                    expect(entry==[family,line[n][0],mode] and not visited.has(entry),"预览重复或错位 "+str(entry))
                    visited[entry]=true
    expect(families.size()==CORE.size() and visited.size()==required_episodes(),"预览没有覆盖全部选项")

func compare_heights(saved:Dictionary):
    menu.set_physics_process(false)
    for i in 3:
        if i:key(KEY_T)
        expect(scene.profile==i,"T 没有切换模型")
        for size in a.fit.sizing.heights:
            a.reset_player(1)
            for t in 18:a._drive(dt,0,0,false)
            if size==a.fit.sizing.heights[0]:key(KEY_HOME)
            key(KEY_PAGEUP)
            expect(is_equal_approx(a.fit.height,size),"场内身高设置失败")
            var before_pos:Vector3=a.global_position
            key(KEY_F4)
            expect(menu.visible and pr.live and paused,"F4 没有开启预览")
            expect(pr.profile==a._model.get_meta("profile"),"预览体型不匹配")
            expect(is_equal_approx(pr.runner.fit.height,size),"预览尺寸未跟随角色")
            all_options()
            key(KEY_ESCAPE)
            expect(not paused and not pr.live and a.choices.selected==saved and not FileAccess.file_exists(path),"取消预览改写了设置")
            expect(before_pos.is_equal_approx(a.global_position) and is_equal_approx(size,a.fit.height),"场内位置或身高变化")
            print("PREVIEW_SIZE ",pr.profile," ",roundi(size*100.)," total=",runs," errors=",bad)
    var each:=required_episodes()
    expect(runs==each*3*a.fit.sizing.heights.size(),"预览组合不完整")
    if not bad:print("PREVIEW_SIZES_OK episodes=",runs," per_profile=",each," checks=",cases)
    quit(int(bad>0))

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    menu=scene.motion_menu
    pr=menu.preview
    a.choices.read_local(path)
    expect(a.choices.selected==Choices.COMPANY,"新配置没有采用公司全套")
    var saved:Dictionary=a.choices.selected.duplicate()
    await physics_frame
    await physics_frame
    if 'sizes' in OS.get_cmdline_user_args():
        compare_heights(saved)
        return
    key(KEY_F4)
    await physics_frame
    await physics_frame
    expect(paused and pr.live and pr.at>0.,"训练暂停时预览没有运行")
    expect(pr.runner.get_world_3d()!=a.get_world_3d(),"共用物理空间")
    await rendered_ui()
    key(KEY_ESCAPE)
    expect(not paused and not pr.live and a.choices.selected==saved and not FileAccess.file_exists(path),"取消写入草稿")
    Engine.time_scale=.35
    key(KEY_F4)
    key(KEY_2)
    key(KEY_RIGHT)
    key(KEY_V)
    expect(pr.mode==1 and pr.family=="front","助跑切换")
    key(KEY_SPACE)
    var before:float=pr.at
    pr.advance(dt)
    expect(pr.at==before,"暂停未生效")
    key(KEY_P)
    key(KEY_R)
    for i in 12:pr.advance(dt)
    expect(absf(pr.at-.10)<.001,"半速或重播未生效")
    key(KEY_P)
    key(KEY_ENTER)
    var disk:=Choices.new()
    disk.read_local(path)
    expect(is_equal_approx(Engine.time_scale,.35) and disk.selected.front=="scissor" and disk.selected==a.choices.selected,"未恢复慢放或本机保存失败")
    Engine.time_scale=1.
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    a.choices.mixed()
    saved=a.choices.selected.duplicate()
    menu.set_physics_process(false)
    for i in 3:
        if i:scene.choose(i)
        var before_pos:Vector3=a.global_position
        var before_clip:String=a._anim.current_animation
        var before_time:float=a._anim.current_animation_position
        key(KEY_F4)
        expect(pr.profile==a._model.get_meta("profile"),"预览体型不匹配")
        all_options()
        a.choices.company()
        var line=Choices.PAGES[1][-1]
        for mode in pr.OPTIONS.links.size():
            test_episode(line,4,mode)
        a.choices.apply(saved)
        key(KEY_ESCAPE)
        expect(before_pos==a.global_position and a._anim.current_animation==before_clip and a._anim.current_animation_position==before_time and a.choices.selected==saved,"预览改变了训练角色")
    if not bad:print("PREVIEW_OK episodes=",runs," checks=",cases)
    quit(int(bad>0))
