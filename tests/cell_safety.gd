extends "terrain_sweep.gd"
## Opt-in assembly must respect the same entry rules, body and motor as a
## stock take. Rejected replacements fall back without inventing movement.
const Book=preload("res://library/std_cells.gd")
const Parts=preload("res://library/cells/part_library.gd")

func _flat():
    a.choices.company()
    start(1,"assemble",false)
    hold(.2)
    expect(a.choices.cells.set_source("frontflip","turn_front","scissor"),"剪式替换")

func _contracts():
    var c:=Book.new()
    expect(c.library.parts.size()==81,"片源区间数")
    var cfg:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Book.SOURCE))
    var catalog:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Book.CATALOG))
    var bad:=cfg.duplicate(true)
    bad.composition.groups.frontflip.matches[0].scissor="ref_061_r"
    bad.composition.groups.frontflip.matches[1].scissor="ref_061"
    expect(Book.compile_catalog(bad,catalog).has("error"),"换错镜像")
    bad=cfg.duplicate(true)
    bad.composition.groups.jump.matches[1].company="ref_043"
    expect(Book.compile_catalog(bad,catalog).has("error"),"错误用途")
    bad=cfg.duplicate(true)
    bad.composition.interfaces.land.requires=[]
    expect(Book.compile_catalog(bad,catalog).has("error"),"缺少接触条件")
    var wrong:=catalog.duplicate(true)
    wrong.ref_061.markers[0][1]+=1
    expect(Book.compile_catalog(cfg,wrong).has("error"),"不适合直接对齐的分段")
    expect(not c.set_source("jump","stride","company") and not c.set_source("frontflip","takeoff","unknown"),"来源越权")
    c.restore_sources({"jump/land":"local","bad/key":[42],"jump/fake":"company","frontflip/turn_front":"scissor"})
    expect(c.sources.size()==2 and a.choices.cells.sources.is_empty(),"来源泄漏")
    expect(Parts.abut(c,"R043/takeoff","R061/turn_front")=="candidate","源区间应可初筛")
    expect(Parts.abut(c,"R018/flight","R058/turn_side")=="unlisted","两端同为空中也要校验登记")
    expect(Parts.abut(c,"R061/turn_front","R043/takeoff")=="incompatible","反向不能起跳")
    expect(Parts.abut(c,"R061/turn_front","R999/land")=="unknown","未知来源")
    var plan:=Parts.compose(c,"frontflip",["ref_043_r"])
    expect(plan.queue[1].part.id=="R061B/turn_front" and plan.queue[0].part.id=="R043B/takeoff","保留换脚版本")
    c.set_enabled("turn_front","frontflip",false)
    expect(Parts.abut(c,"R043/takeoff","R061/turn_front")=="disabled","关闭后仍然可接")
    expect(Parts.compose(c,"frontflip",["ref_043"]).has("error"),"组合绕过用途开关")

func _obstruction(late:bool):
    _flat()
    var origin:Vector3=a.global_position
    if late:
        tick(KEY_Q)
        hold(.34)
        expect(not a.assembly.queue.is_empty(),"起跳后没有进入替换动作")
    # The original capsule route is free. The additional lateral volume
    # needed by the replacement is occupied. Repeat with a late arrival.
    shape(a.position+Vector3(.98,1.,-.12),Vector3(.08,3.,1.))
    tick(0 if late else KEY_Q)
    expect(a.assembly.decision.has("fallback") and a.assembly.queue.is_empty(),"附加动作净空不足未回退")
    expect(a._action in a.Choices.FRONT and a._blocked<=0.,"原动作被替换检测拦住")
    hold(1.75)
    expect(a.is_on_floor() and a._action==&"" and (a.position-origin).length()>2.,"动作未正常收势")
    clear_shapes()

func _switch():
    _flat()
    tick(KEY_Q)
    a.recent.record(a,dt)
    expect(a.choices.cells.set_source("frontflip","turn_front","tuck"),"修改下一次选择")
    hold(.42)
    a.recent.record(a,dt)
    var first:Dictionary=scene.feedback.describe(scene)
    expect(first.movement.get("assembly",{}).get("playing",{}).get("id","")=="R061/turn_front","在途组合被更改或 K 缺少实播片段")
    expect(first.last_flip.get("assembly",{}).get("requested",{}).get("turn_front")=="scissor","K 未保留起跳时的装配")
    hold(1.4)
    start(1,"stock",false)
    hold(.2)
    tick(KEY_Q)
    expect(a.assembly.queue.is_empty() and a.assembly.decision.requested.turn_front=="tuck","新动作没读到新设置")
    a.recent.record(a,dt)
    expect(not a.recent.movement().assembly.has("playing"),"重置后还在用上一次的换片")

func _blocked_roll():
    _flat()
    var c=a.choices.cells
    c.set_source("frontflip","turn_front","")
    c.set_source("frontflip","land","scissor")
    var origin:Vector3=a.global_position
    shape(origin+Vector3(0.,1.,-5.),Vector3(5.,3.,.1))
    tick(KEY_Q)
    hold(.65)
    tick(KEY_V)
    var denied:=false
    for step in hz:
        tick()
        if a._blocked>0. and a._action in a.Choices.FRONT:
            denied=true
            expect(a.assembly.current.get("id","").begins_with("R061"),"滚翻受阻丢失已选落地段")
            break
    expect(denied,"未复现接滚受阻")
    hold(.85)
    expect(a.is_on_floor() and a._action==&"" and not seen.has("landing_roll"),"拒绝后未能收势")
    clear_shapes()

func real_course():
    a.choices.company()
    if id=="dragonkin":_contracts()
    _obstruction(false)
    _obstruction(true)
    _switch()
    _blocked_roll()
    _flat()
    a.choices.cells.set_enabled("turn_front","frontflip",false)
    tick(KEY_Q)
    expect(a._action==&"" and a._blocked>0. and a.assembly.queue.is_empty(),"停用后仍执行")
    _flat()
    a.choices.set_one("front","local")
    tick(KEY_Q)
    expect(a.assembly.decision.has("fallback") and a._action==&"frontflip","异长来源应保留跑酷原片")
    _flat()
    hold(.50,-1,true)
    tick(KEY_Q,-1,true)
    for n in ceili(hz*.25):
        if not a.ref_links.waiting:break
        tick(0,-1,true)
    expect(a.assembly.decision.has("fallback") and a._action in a.Choices.FRONT,"冲刺不改用站定组合")
    a.choices.company()
    if id=="man":print("PART_SAFETY hz=",hz," checks=",checks," errors=",errors)
