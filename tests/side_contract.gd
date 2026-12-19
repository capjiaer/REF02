extends SceneTree
## Stable public IDs and independent expected motion, not just a count of X clips.
const Side=preload("res://library/side_flip.gd")
const Plan=preload("res://library/links/side_plan.gd")
const Cells=preload("res://library/std_cells.gd")
const Choices=preload("res://library/motion_choices.gd")
const Links=preload("res://library/ref_links.gd")
const Routes=preload("terrain_actions.gd")
const PAIRS:=[
    [Side.COMPANY,"R058","R059","90_08",26,48],
    [Side.STAND,"A074","A076","side-flip-144",22,65],
    [Side.RUN,"A075","A077","side-flip-144",56,101]
]
var checked:=0
var errors:=0

func check(ok:bool,note:String):
    checked+=1
    if ok:return
    errors+=1
    push_error(note)

func _sources():
    var names:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://../skeleton/motion_names.json"))
    var clips:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Cells.CATALOG))
    var cells:=Cells.new()
    var action:Dictionary=cells.actions.sideflip
    check(action.preview==Side.MENU[0] and action.takes.size()==Side.TAKES.size(),"标准单元未覆盖侧翻选项")
    check(Choices.COMPANY.side=="company" and Side.KEY==KEY_X and Links.TARGET[KEY_X]==&"Aerial","默认或按键改变")
    for spec in PAIRS:
        var pair:Array=spec[0]
        for i in 2:
            var take:String=pair[i]
            check(names[take].code==spec[1+i] and spec[3] in clips[take].source,"动作编号或片源变更 "+take)
            check(cells.binding(Side.INTENT,[take]) and Links.family(take)==&"Aerial","未接入同一动作族 "+take)
            var arc:=cells.turn_span(take)
            check(arc.cell=="turn_side" and arc.first==spec[4] and arc.limit==spec[5],"起跳或落地边界变更 "+take)
            check(Side.direction(take)==2*i-1 and Side.index(Side.direction(take))==i,"选边错误 "+take)
            check(Side.plant_foot(take)==(i if spec[3]=="90_08" else -1),"缩短起跳时支撑侧错误 "+take)
    for id in ["woman","man","dragonkin"]:
        var path:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://library/motions/"+id+".paths.json"))
        for spec in PAIRS:
            var left:Array=path[spec[0][0]]
            var right:Array=path[spec[0][1]]
            check(left.size()==right.size() and left.size()==clips[spec[0][0]].frames,"缺少镜像帧 "+id)
            # The character faces local +Z. Camera left has positive model X.
            check(left[-1][0]>0. and right[-1][0]<0.,"左右移动方向错误 "+id)
            for i in mini(left.size(),right.size()):
                var p:=Vector3(left[i][0],left[i][1],left[i][2])
                var q:=Vector3(-right[i][0],right[i][1],right[i][2])
                check(p.distance_to(q)<.00001,"%s %s 镜像错误，第 %d 帧"%[id,spec[1],i])

func _inputs():
    check(Side.PREVIEWS.size()==Side.EXAMPLES.size(),"F4 侧翻标题和输入不一致")
    for key in ["left","right","sprint_xl","sprint_x"]:
        var row:Array=Routes.COMMANDS[key]
        var left:bool=key in ["left","sprint_xl"]
        check(key in Side.EXAMPLES and key in Side.INPUTS and key in Routes.SETTINGS.side,"侧翻缺少预览或复测 "+key)
        check(row[1]==KEY_X and row[2]==(-1 if left else 1) and row[3]==("run" if key.begins_with("sprint") else "turn"),"按键错误 "+key)
        check(row[4].ends_with("A X" if left else "D X"),"查询表方向不符 "+key)
        var mesh:=false
        for moves in Routes.CAPTURES.values():
            if key in moves:mesh=true
        check(mesh,"未复核可见蒙皮 "+key)
    for key in Routes.COMMANDS:
        check((Routes.COMMANDS[key][1]==KEY_X)==(key in Side.INPUTS),"侧翻试验未按键归类 "+key)

func _plan():
    for slot in [-1,0,1]:
        for version in ["company","auto","local"]:
            for running in [false,true]:
                for keep in [false,true]:
                    for available in [false,true]:
                        var company:bool=version=="company" or (version=="auto" and keep and not running and available)
                        var pair:Array=["ref_058","ref_059"] if company else (["run_sideflip_left","run_sideflip"] if running else ["sideflip_left","sideflip"])
                        var take:=Plan.take(slot,version,running,keep,available)
                        check(take==pair[0 if slot<0 else 1],"选片分歧 "+take)
                        check(Plan.lead(take,false,6.)==0,"慢速设置仍缩短准备")
                        check(Plan.lead(take,true,.6)==(11 if company else 0) and Plan.lead(take,true,.601)==(9 if company else 0),"起跳支撑边界")
    for reference in [false,true]:
        for precise in [false,true]:
            var order:=["extended","source"] if reference else ["source"]
            if precise:order.append_array(["hold_extended","hold_source"] if reference else ["hold_source"])
            # A rejection can occur at any stage, including after a shortened
            # attempt. Also exercise rejecting every route with a real reason.
            for success in order.size()+1:
                var plan:=Plan.new(reference,precise)
                for i in order.size():
                    check(plan.pending() and plan.current().arc==order[i],"候选顺序")
                    var entry:=.70 if not reference and i==1 else 0.
                    check(is_equal_approx(plan.retry_entry(56./60.,60.),entry),"原地跑酷保留支撑帧")
                    plan.observe("clear" if i==success else "","遮挡"+str(i))
                    if i==success:break
                check(not plan.pending() and plan.rejected.size()==success,"选中后还在尝试其他轨迹")
                if success:
                    check(plan.rejected[0].reason=="遮挡0","首个受阻原因丢失")
                if success==order.size():
                    check(plan.selected.is_empty() and plan.reason=="遮挡"+str(success-1),"真实受阻")
                else:
                    check(plan.selected.arc==order[success] and plan.reason=="","短翻或原地没有清除受阻提示")
    var cancelled:=Plan.new(false,false)
    cancelled.observe("","")
    check(not cancelled.reason.is_empty() and not cancelled.rejected[0].reason.is_empty(),"无净空拒绝缺少说明")

func _initialize():
    _plan()
    _sources()
    _inputs()
    print("SIDE_CONTRACT checks=",checked," errors=",errors)
    quit(int(errors>0))
