extends SceneTree
## Validate authoring data, contiguous coverage, and directed joins without
## constructing the physics world or changing a player's preferences.
const Spec=preload("res://library/std_cells.gd")
var errors:=0
var count:=0

func check(ok:bool,msg:String):
    count+=1
    if not ok:
        if errors<12:push_error(msg)
        errors+=1

func _initialize():
    var raw:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Spec.SOURCE))
    var library:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Spec.CATALOG))
    var book=Spec.new()
    if book.ranges.is_empty():
        quit(1)
        return
    var cuts:=0
    var bound:=0
    var slots:=0
    for clip:String in library:
        var frame:=0
        var spans:Array=book.ranges[clip]
        for span in spans:
            var incoming:=book.at(clip,span.first/60.)
            var outgoing:=book.at(clip,(span.limit-1)/60.)
            check(span.clip==clip and span.first==frame and span.limit>frame and incoming==span and outgoing==span,clip+" 片段重叠或遗漏")
            frame=span.limit
            slots+=1
        if spans[0].cell!="whole":bound+=1
        if spans.size()>1:cuts+=1
        check(frame==int(library[clip].frames),clip+" 帧数")
    for cmd in raw.actions:
        for take in raw.actions[cmd].takes:
            for clip in take:check(book.refusal(cmd,"",clip)=="",clip)
    check(not book.available("takeoff","run") and not book.set_enabled("takeoff","run",true),"起跳不能填奔跑")
    check(book.refusal("run","","jump_start")!="" and book.refusal("jump","","run")!="","跨用途绑定")
    check(not book.refusal("missing").is_empty(),"未知动作")
    check(book.abut("takeoff","turn_front")=="allowed" and book.abut("turn_front","takeoff")=="incompatible","方向")
    check(book.abut("flight","turn_side")=="unlisted" and book.abut("bad","turn_side")=="unknown","未登记不能放行")
    check(book.at("ref_043",13./60.).cell=="takeoff" and book.at("ref_043",14./60.).cell=="turn_front" and book.at("ref_043",52./60.).cell=="land","切片边界")
    check(book.set_enabled("takeoff","frontflip",false) and book.refusal("frontflip")!="" and book.refusal("jump")=="" and book.refusal("frontflip","flight")=="","跳接不需第二次起跳")
    check(book.set_enabled("takeoff","",false) and book.refusal("jump")!="" and book.refusal("backflip")!="" and book.refusal("run")=="","全局停用")
    check(Spec.new().refusal("jump")=="","不同玩家不能共用开关")
    book.restore({"bogus":true,"takeoff/run":true,"takeoff/":"x","stride":false})
    check(book.disabled.is_empty() and book.run_enabled,"无效覆盖")
    # Authoring policy stays in effect after loading or resetting a user preset.
    var policy:=raw.duplicate(true)
    policy.cells.stride.enable=false
    policy.cells.takeoff.uses.frontflip=false
    var limited:=Spec.compile_catalog(policy,library)
    check(not limited.has("error"),"工程允许按整行或单个用途禁用")
    if not limited.has("error"):
        var actor:=Spec.new()
        actor.units=limited.cells
        actor.restore({})
        check(not actor.run_enabled and not actor.set_enabled("stride","",true),"本机不能打开工程禁用的奔跑")
        check(not actor.set_enabled("takeoff","frontflip",true) and actor.refusal("frontflip")!="","本机不能打开工程禁用的用途")
        check(actor.refusal("jump")=="" and actor.refusal("frontflip","flight")=="","禁用前翻起跳不影响普通跳和空中接翻")
        check(book.run_enabled and book.enabled("takeoff","frontflip"),"策略不能污染其他角色")
    check(book.units.is_read_only() and book.units.takeoff.uses.is_read_only() and book.at("ref_043",0.).is_read_only(),"共享属性和帧区间应只读")
    for fault in ["unknown","duplicate","port","join","marker","order","extra","switch"]:
        var cfg:=raw.duplicate(true)
        var data:=library.duplicate(true)
        match fault:
            "unknown":cfg.actions.jump.takes[0][0]="missing"
            "duplicate":cfg.actions.run.takes.append(["ref_017"])
            "port":cfg.abut.turn_front.append("takeoff")
            "join":cfg.abut.takeoff.erase("turn_front")
            "marker":data.ref_043.markers[0][1]=-3
            "order":data.ref_043.markers.reverse()
            "extra":cfg.cells.takeoff.uses.run=true
            "switch":cfg.cells.takeoff.enable="yes"
        check(Spec.compile_catalog(cfg,data).has("error"),"无效配置 "+fault)
    print("STD_CELL clips=%d bound=%d split=%d ranges=%d checks=%d errors=%d"%[library.size(),bound,cuts,slots,count,errors])
    quit(1 if errors else 0)
