extends SceneTree
## Real GPU readback via the same keys as the player. Never touch feedback/.
class LocalCapture extends "res://library/feedback.gd":
    var path: String
    func _folder() -> String:
        return path

var world
var actor
var errors:=0

func _initialize() -> void:
    _run.call_deferred()

func check(condition: bool,reason: String) -> void:
    if not condition:
        errors+=1
        push_error(reason)

func key(code: int) -> void:
    var e:=InputEventKey.new()
    e.pressed=true
    e.physical_keycode=code
    actor._unhandled_input(e)
    world._unhandled_input(e)

func _check_views(dest: String,full: bool) -> void:
    var metadata: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(dest.path_join("reference.json")))
    check(metadata.profile=="dragonkin" and metadata.extensions==full,"V 未切换导出的部件")
    check(metadata.pose=="rest" and metadata.tail_pose==("idle:0" if full and "--tail" in OS.get_cmdline_user_args() else ""),"量体姿势不一致")
    check(metadata.views.side.yaw_degrees==-90 and metadata.pixels_per_metre==480,"侧视方向或比例不一致")
    var sizes: Array=[]
    for file in ["front.png","side.png","back.png","sheet.png"]:
        var shot:=Image.load_from_file(dest.path_join(file))
        if file=="sheet.png":
            check(shot.get_size()==Vector2i(2400,1440),"量体图尺寸不对")
        else:
            var bounds:=shot.get_used_rect()
            check(shot.get_size()==Vector2i(960,960) and shot.get_pixel(0,0).a<.01,"正交图尺寸或透明背景不对")
            check(bounds.size.y>800 and bounds.size.y<950,"图像空白或裁切")
            sizes.append(bounds.size.y)
    check(sizes.max()-sizes.min()<=4,"三视图人物高度不一致")

func _run() -> void:
    var dest:=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    var folder:=dest.path_join("export-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec()))
    if DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_recursive_absolute(folder)!=OK:
        push_error("无法新建独立的验证目录")
        quit(1)
        return
    var sink:=LocalCapture.new()
    sink.path=folder
    world=load("res://main.tscn").instantiate()
    world.feedback=sink
    root.add_child(world)
    actor=world.get_node("Runner")
    actor.set_physics_process(false)
    actor.release_mouse_look()
    await physics_frame
    for i in 126:
        actor._physics_process(1./60.)
    key(KEY_P)
    key(KEY_LEFT)
    await process_frame
    key(KEY_K)
    key(KEY_K)
    while sink.pending:
        await process_frame
    var files:=DirAccess.get_files_at(folder)
    check(files.size()==2,"每次保存需要一个画面和一份记录")
    for file in files:
        if file.ends_with(".json"):
            var note: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file)))
            check(note.view=="实机回看" and note.profile=="dragonkin","K 没有保存回看时的姿势")
            var detailed: bool="--detailed" in OS.get_cmdline_user_args()
            check(note.expression.blink>.98 if detailed else is_zero_approx(note.expression.blink),"K 的表情与当前外观不符")
            check(note.seconds_before_pause>.2 and note.image in files,"K 的回看时间、图像名称错误")
            var shot:=Image.load_from_file(folder.path_join(note.image))
            check(shot.get_used_rect().size==Vector2i(root.get_texture().get_size()),"K 保存的画面为空或尺寸错误")
    key(KEY_P)
    key(KEY_O)
    check(not sink.rendering_sheet,"训练场不应触发三视图")
    key(KEY_M)
    key(KEY_Y)
    key(KEY_2)
    var studio=world.get_node("Studio")
    var camera: Transform3D=studio.camera.global_transform
    var selection: String=studio.selected
    var fresh:=PackedStringArray()
    for full in [true,false]:
        if not full:
            key(KEY_V)
        key(KEY_O)
        key(KEY_O)
        check(sink.rendering_sheet,"O 导出未开始")
        while sink.rendering_sheet:
            await process_frame
        var folders:=DirAccess.get_directories_at(folder)
        check(folders.size()==fresh.size()+1,"单次导出数量不对")
        for name in folders:
            if not name in fresh:
                _check_views(folder.path_join(name),full)
                fresh.append(name)
        check(studio.measuring and studio.selected==selection and studio.camera.global_transform.is_equal_approx(camera),
              "导出影响了当前镜头或动作")
    key(KEY_M)
    if not errors:
        for file in files:
            DirAccess.remove_absolute(folder.path_join(file))
        for name in fresh:
            var sub:=folder.path_join(name)
            for file in ["front.png","side.png","back.png","sheet.png","reference.json"]:
                DirAccess.remove_absolute(sub.path_join(file))
            DirAccess.remove_absolute(sub)
        DirAccess.remove_absolute(folder)
        print("EXPORTS_OK")
    quit(1 if errors else 0)
