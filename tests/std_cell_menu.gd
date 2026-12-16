extends "preview.gd"
## Drive the actual F4 menu with an isolated preference file. Console and
## graphical runs use the same controller; the latter also checks mouse areas.

func visualize():
    if DisplayServer.get_name()=="headless":return
    await process_frame
    await RenderingServer.frame_post_draw
    click(Vector2(564.,100.))
    await process_frame
    await RenderingServer.frame_post_draw
    expect(menu.page==menu.CELL_PAGE and menu.points.size()>=50,"单元页鼠标入口")
    var live=menu.cell_panel.book
    click(Vector2(526.,252.))
    expect(not live.enabled("takeoff","frontflip"),"点击关闭单项")
    click(Vector2(526.,252.))
    expect(live.enabled("takeoff","frontflip"),"点击恢复单项")
    click(Vector2(308.,252.))
    expect(not live.available("takeoff","run") and live.disabled.is_empty() and pr.family=="run","不适用的格子只选中")
    click(Vector2(530.,158.))
    expect(pr.family=="front" and live.disabled.is_empty(),"只预览不能改开关")
    for i in 36:pr.advance(dt)
    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    if "--picture" in OS.get_cmdline_user_args():
        var file:=ProjectSettings.globalize_path("res://../build/validation/std-cells.png").simplify_path()
        DirAccess.make_dir_recursive_absolute(file.get_base_dir())
        expect(root.get_texture().get_image().save_png(file)==OK,"预览截图失败")
    click(Vector2(190.,252.))
    expect(not live.enabled("takeoff") and not live.enabled("takeoff","jump"),"点击总开关")
    click(Vector2(190.,252.))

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
    a._drive(dt,0,0,false)
    var pos:Vector3=a.global_position
    key(KEY_F4)
    key(KEY_4)
    expect(menu.page==menu.CELL_PAGE and pr.family=="front","第四页默认预览前翻")
    var cfg=menu.cell_panel.book
    key(KEY_E)
    expect(not cfg.enabled("takeoff","frontflip") and a.choices.cells.enabled("takeoff","frontflip"),"草稿污染现场")
    for i in 15:pr.advance(dt)
    expect(pr.runner._action==&"" and "未启用" in pr.runner._obstruction,"预览没应用开关")
    key(KEY_LEFT)
    expect(pr.family=="jump" and cfg.enabled("takeoff","jump"),"用途相互污染")
    key(KEY_LEFT)
    key(KEY_E)
    expect(not cfg.available("takeoff","run") and cfg.disabled.size()==1,"不能打开禁止的用途")
    key(KEY_RIGHT)
    key(KEY_RIGHT)
    key(KEY_G)
    expect(not cfg.enabled("takeoff") and not cfg.enabled("takeoff","jump"),"总开关")
    key(KEY_G)
    expect(cfg.enabled("takeoff","jump") and not cfg.enabled("takeoff","frontflip"),"恢复时应保留单个用途开关")
    key(KEY_ESCAPE)
    expect(a.choices.cells.disabled.is_empty() and not FileAccess.file_exists(path),"取消污染配置")
    key(KEY_F4)
    key(KEY_4)
    await visualize()
    key(KEY_E)
    key(KEY_2)
    expect(pr.family=="front" and not pr.runner.choices.cells.enabled("takeoff","frontflip"),"切页丢失开关")
    key(KEY_ENTER)
    var disk:=Choices.new()
    disk.read_local(path)
    expect(not disk.cells.enabled("takeoff","frontflip") and disk.cells.enabled("takeoff","jump") and disk.cells.disabled==a.choices.cells.disabled,"没有保存单元选择")
    key(KEY_F4)
    key(KEY_4)
    menu._click(["reset"])
    key(KEY_ENTER)
    disk.read_local(path)
    expect(disk.cells.disabled.is_empty() and a.choices.cells.disabled.is_empty(),"公司全套应恢复开关")
    var file:=FileAccess.open(path,FileAccess.WRITE)
    file.store_string(JSON.stringify({"version":2,"choices":{"run":"parkour"}}))
    file.close()
    disk.read_local(path)
    expect(disk.selected.run=="parkour" and disk.cells.disabled.is_empty(),"旧版搭配迁移")
    expect(pos==a.global_position and not paused and not pr.live,"预览改动了场内角色")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    print("CELL_MENU checks=%d errors=%d"%[cases,bad])
    quit(1 if bad else 0)
