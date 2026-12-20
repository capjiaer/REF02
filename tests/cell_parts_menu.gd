extends "preview.gd"
## Real F4 input and preview, isolated preferences. Never store test data
## in the user's actual choices or write a gameplay feedback capture.
var visited:={}

func picture(tag:String):
    if DisplayServer.get_name()=="headless":return
    menu.screen.queue_redraw()
    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    if "--picture" not in OS.get_cmdline_user_args():return
    var dir:=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    DirAccess.make_dir_recursive_absolute(dir)
    expect(root.get_texture().get_image().save_png(dir+"/parts-"+tag+".png")==OK,"预览图保存失败")

func inspect():
    key(KEY_B)
    key(KEY_B)
    expect(menu.parts.browse(),"没有进入子动作片库")
    var book=menu.cell_panel.book
    for kind in book.units.size():
        menu._click(["part_type",kind])
        var ids:Array=menu.parts.items()
        for j in ids.size():
            menu._click(["part_browse",j])
            var item:Dictionary=book.library.parts[ids[j]]
            var keyframe:float=item.first/60.
            expect(pr.isolated==item and pr.runner._anim.current_animation==item.clip,"预览单元错位 "+item.id)
            expect(absf(pr.runner._anim.current_animation_position-keyframe)<.0001,"片段起点错误 "+item.id)
            var active:=0
            for f in ceili((pr.duration+.08)*60.):
                pr.advance(dt)
                var frame:float=60.*pr.runner._anim.current_animation_position
                expect(frame>=item.first-.001 and frame<item.limit-.999,"源帧越界 "+item.id)
                if frame>item.first+.05:active+=1
            expect(active>0,"未实际播放单元 "+item.id)
            visited[item.id]=true
    expect(visited.size()==book.library.parts.size(),"子动作浏览不完整")
    menu._click(["part_type",book.units.keys().find("turn_front")])
    menu._click(["part_browse",4])
    key(KEY_P)
    for i in 34:pr.advance(dt)
    await picture("source")
    if DisplayServer.get_name()!="headless":
        click(Vector2(478,150))
        expect(menu.parts.browse(),"片库鼠标选择")
        click(Vector2(89,158))
        expect(not menu.parts.browse() and menu.parts.action()=="frontflip","回到前翻")
    else:key(KEY_B)

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    menu=scene.motion_menu
    menu.set_physics_process(false)
    pr=menu.preview
    a.choices.read_local(path)
    await physics_frame
    await physics_frame
    var original:Vector3=a.position
    key(KEY_F4)
    key(KEY_5)
    expect(menu.page==menu.PART_PAGE and pr.family=="front","第五页入口")
    key(KEY_RIGHT)
    key(KEY_RIGHT)
    var draft=menu.cell_panel.book
    var which:="frontflip/turn_front"
    expect(draft.sources.get(which)=="scissor" and a.choices.cells.sources.is_empty(),"草稿串入角色")
    for i in 36:pr.advance(dt)
    var current:Dictionary=pr.runner.assembly.current
    expect(current.get("id","").begins_with("R061") and current.get("cell")=="turn_front","剪式中段没有实播 "+str(current))
    for j in 3:
        var role:String=menu.parts.roles()[j]
        var part:Dictionary=menu.parts.for_role(menu.draft,role)
        expect(part.id==pr.runner.assembly.decision.parts[j],"站定预览编号与实播不一致 "+part.id)
    await picture("mix")
    key(KEY_V)
    expect(pr.isolated.get("id")=="R061/turn_front","只看选段")
    key(KEY_V)
    expect(pr.isolated.is_empty() and pr.family=="front","返回连播")
    key(KEY_ESCAPE)
    expect(not FileAccess.file_exists(path) and a.choices.cells.sources.is_empty(),"取消污染设置")
    key(KEY_F4)
    key(KEY_5)
    menu._click(["part_source",1,"scissor"])
    await inspect()
    key(KEY_ENTER)
    var saved:=Choices.new()
    saved.read_local(path)
    expect(saved.cells.sources.get(which)=="scissor" and a.choices.cells.sources==saved.cells.sources,"没有保存或重读组合")
    expect(a.position==original,"片库预览移动了场地角色")
    key(KEY_F4)
    key(KEY_5)
    menu._click(["reset"])
    key(KEY_ENTER)
    saved.read_local(path)
    expect(saved.cells.sources.is_empty(),"公司搭配残留装配")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    print("PART_MENU count=",visited.size()," checks=",cases," errors=",bad)
    quit(int(bad>0))
