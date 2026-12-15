extends SceneTree
## Use the real viewport and LineEdit, including input focus, key release
## and escape, so a search for a number cannot teleport the live character.
var lab
var s
var runner
var errors:=0

func _initialize() -> void:
    _run.call_deferred()

func expect(ok:bool,why:String) -> void:
    if ok:
        return
    if errors<12:
        push_error(why)
    errors+=1

func key(code:int,ctrl:=false) -> void:
    for down in [true,false]:
        var event:=InputEventKey.new()
        event.keycode=code
        event.physical_keycode=code
        event.pressed=down
        event.ctrl_pressed=ctrl
        root.push_input(event,true)

func type_query(query:String) -> void:
    var field:LineEdit=s.finder.field
    field.text=""
    field.insert_text_at_caret(query)
    field.text_changed.emit(field.text)

func _run() -> void:
    lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    s=lab.get_node("Studio")
    runner=lab.get_node("Runner")
    runner.set_physics_process(false)
    await physics_frame
    await physics_frame
    runner.reset_player(2)
    var origin:Vector3=runner.position
    key(KEY_F3)
    expect(s.active and s.company_only,"F3 未进入公司动作")
    if not s.active:
        quit(1)
        return
    expect(s.company_list.size()==75 and s.names.size()==168,"数量不符")
    var code_set:={}
    var preferred:=0
    for clip in s.names:
        var data:Dictionary=s.records[clip]
        expect(not code_set.has(data.code),"编号重复 "+data.code)
        code_set[data.code]=true
        if data.get("preferred",false):
            preferred+=1
        var matches:Array=s.finder.find(s.records,data.code)
        expect(matches.size()>0 and matches[0]==clip,"编号无法精确选中 "+data.code)
        if data.has("compare"):
            expect(data.compare in s.names and data.compare!=clip,"对照缺失 "+clip)
    expect(preferred==124,"首选动作数不符")
    for n in range(1,66):
        var id:="%03d"%n
        expect(s.finder.find(s.records,id)==["ref_"+id],"公司编号重定向错误 "+id)
    for model in 3:
        if model:
            key(KEY_T)
        expect(lab.profile==model,"T 键未切换")
        var visited:={}
        for i in 75:
            visited[s.selected]=true
            expect(s.selected in s.company_list and s.player.has_animation(s.selected),"缺失 "+s.selected)
            var meta:Dictionary=s.records[s.selected]
            expect(meta.ref_frames>1 and not meta.ref_take.is_empty(),"缺少来源 "+s.selected)
            s.seek_to(.43*s.duration)
            expect(s.skeleton.get_bone_global_pose(s.skeleton.find_bone("head")).is_finite(),"头部轨道无效")
            key(KEY_DOWN)
        expect(visited.size()==75,"公司列表未遍历所有动作")
    var original:String=s.selected
    s.seek_to(.31*s.duration)
    var clock:float=s.at
    key(KEY_SLASH)
    expect(s.finder.opened and s.finder.field.has_focus(),"搜索没有焦点")
    type_query("踏墙跑")
    expect(s.finder.results.size()==2,"中文筛选匹配错误 "+str(s.finder.results))
    key(KEY_DOWN)
    expect(s.selected=="ref_050","搜索内方向键失效 "+s.selected)
    key(KEY_ESCAPE)
    expect(not s.finder.opened and s.active and s.selected==original and absf(s.at-clock)<.0001,"取消搜索未恢复原帧")
    key(KEY_F,true)
    type_query("043")
    expect(s.finder.results==["ref_043"],"043 未选中公司原曲线")
    key(KEY_ENTER)
    expect(not s.finder.opened and s.selected=="ref_043","回车误触发对照")
    s.seek_to(s.duration*.46)
    key(KEY_ENTER)
    expect(s.selected=="frontflip" and absf(s.at/s.duration-.46)<.0005,"同相位切换到本地版失败")
    key(KEY_ENTER)
    expect(s.selected=="ref_043" and absf(s.at/s.duration-.46)<.0005,"返回公司版失败")
    key(KEY_SLASH)
    type_query("A070")
    expect(s.selected=="frontflip","本地检索失败")
    type_query("不存在的动作编号")
    key(KEY_ENTER)
    expect(s.finder.opened and s.finder.results.is_empty(),"空结果误选")
    key(KEY_ESCAPE)
    key(KEY_M)
    expect(not s.active and not runner.inspecting and runner.position==origin,"错误改变场地角色")
    if not errors:
        print("COMPANY_OK 65 IDs, 75 donor clips x 3 profiles, 168 titles, keyboard, IME field, A/B")
    quit(1 if errors else 0)
