extends "course_driver.gd"
## One exercise at a time. The driver owns timing and runs the same input
## and observation pipeline in filtered, full and captured trials.
const Command=preload("terrain_input.gd")
const Observation=preload("terrain_observation.gd")
const Verdict=preload("terrain_verdict.gd")
const Row=preload("terrain_row.gd")
const Version=preload("terrain_version.gd")
const RECOVERY_SECONDS:=3.
var version:Dictionary
const Routes=preload("terrain_actions.gd")
const CM:=[0,120,135,150,165,180]
var hills
var selected:={}
var report:FileAccess
var group:="core"
var height:=0
var count:=0
var counts:={}
var pelvis:int
var head:int
var toes:PackedInt32Array
var hands:PackedInt32Array
var lanes:=[]
var commands:=[]
var start_ms:=0
var variant:="company"
var approach_wall:={}

func _exercise(cmd:Command) -> Observation:
    var o:=Observation.new(cmd,cmd.prepare(self))
    o.begin(self)
    seen.clear()
    if save and group=="skin":capture(label)
    if recorder.stream:
        recorder.info.suite_id=version.id
        recorder.info.loaded={"push":[],"land":[],"step":[]}
    for i in cmd.window:
        var code:=cmd.step(self,i)
        o.sample(self,i,code)
        if not cmd.staying and o.discrete_finished():break
    # Never extend a held input to get a better outcome. If the command
    # expires in flight, release it and wait for evidence of a real exit.
    if cmd.staying and not o.done and not o.hanging:
        o.release()
        for j in ceili(hz*RECOVERY_SECONDS):
            tick()
            o.sample(self,cmd.window+j,0,false)
            if o.hanging or o.finish_time>.20:break
    stop()
    o.finish(self)
    return o

func _probe(lane:int,name:String,edition:="mountain") -> Dictionary:
    label="%s_%d_%d_%s"%[edition,height,lane,name]
    start(lane,label,false)
    hold(.42 if lane==hills.edge_station else .13)
    expect(a.is_on_floor(),"起点不稳")
    var cmd:=Command.new(name,hz,int(selected.get("runup",Command.DEFAULT_RUNUP_MS)))
    var observed:=_exercise(cmd)
    var row:=Row.make(self,lane,observed,Verdict.decide(observed))
    count+=1
    counts[row.result]=counts.get(row.result,0)+1
    report.store_line(JSON.stringify(row))
    if selected.has("move"):print(Row.describe(row))
    var standard:=not selected.has("seed") and not selected.has("runup")
    Verdict.check(observed,row,standard,hills.edge_station,expect)
    return row

func _choice(preset:Array,edition:String):
    a.choices.company()
    a.choices.set_one(preset[0],preset[1])
    variant=preset[0]+"="+preset[1]
    var row:=_probe(preset[2],preset[3],edition)
    expect(row.clip in preset[5] and row.result==preset[4],"换片后触发或支撑不符 "+str(row))
    a.choices.company()
    variant="company"

func _one_mix(lane:int,name:String,mask:int):
    var cells=a.choices.cells
    var spec:Array=Routes.COMPOSITIONS[name]
    expect(mask in spec[2],"未登记装配掩码")
    a.choices.company()
    for i in 3:
        if mask&(1<<i):
            var role:String=cells.actions[spec[0]].chain[i]
            expect(cells.set_source(spec[0],role,spec[1]),"阶段替换未生效")
    variant="cells=%s"%mask
    var row:=_probe(lane,name,"mix%d"%mask)
    if lane==10 and not selected.has("seed"):
        expect(row.mix.status=="played","空地未实播所选来源 "+str(row.mix))
    a.choices.company()
    variant="company"

func _compositions(lane:int):
    for name in Routes.COMPOSITIONS:
        if name not in commands:continue
        var spec:Array=Routes.COMPOSITIONS[name]
        for mask in spec[2]:
            if selected.has("mask") and int(selected.mask)!=mask:continue
            _one_mix(lane,name,mask)

func _variants(lane:int):
    for page in a.choices.PAGES:
        for control in page:
            var k:String=control[0]
            if selected.has("setting") and selected.setting!=k:continue
            for i in range(3,control.size()):
                var value:String=control[i][0]
                # A paired turn control uses the same free-facing setting as
                # the alternative. Keep the existing publication grid intact.
                if value==a.choices.COMPANY[k] and not (k=="turn" and selected.get("setting")=="turn"):continue
                a.choices.company()
                if k=="turn":a.choices.set_one("direction","free")
                a.choices.set_one(k,value)
                a.footwork.enabled=a.choices.camera_walk
                variant=k+"="+value
                for move in Routes.SETTINGS[k]:
                    if move not in commands:continue
                    _probe(lane,move)
    a.choices.company()
    a.footwork.enabled=true
    variant="company"

# Use the same small change of position and heading for every profile.
# Never start a sample inside a wall. Do not move the two grip controls.
func _free_start(x:float,z:float) -> bool:
    for panel in a._panels:
        var box:AABB=a._panels[panel]
        var near:=Vector2(clampf(x,box.position.x,box.end.x),clampf(z,box.position.z,box.end.z))
        if near.distance_to(Vector2(x,z))<.42:return false
    return true

func _nearby(seed_id:int,sites:Array):
    var rng:=RandomNumberGenerator.new()
    for lane:int in sites:
        if lane in Routes.LEDGES:continue
        var pose:Vector3=hills.starts[lane-1]
        rng.seed=seed_id*16384+lane
        var moved:=false
        for attempt in 48:
            var offset:=Vector2.from_angle(rng.randf_range(-PI,PI))*rng.randf_range(.09,.38)
            if not _free_start(pose.x+offset.x,pose.z+offset.y):continue
            pose.x+=offset.x
            pose.z+=offset.y
            pose.y+=deg_to_rad(rng.randf_range(-24.,24.))
            hills.starts[lane-1]=pose
            moved=true
            break
        expect(moved,"附近无可用起点 "+str(lane))
        # A rotated approach may now go through a wall. Keep that attempt
        # as a confined route, including any change back to a standing jump.
        if lane in Routes.OPEN:
            var line:=Vector3.FORWARD.rotated(Vector3.UP,pose.y)*8.
            for box:AABB in a._panels.values():
                var point:=Vector3(pose.x,box.get_center().y,pose.z)
                var hit=box.grow(.42).intersects_segment(point,point+line)
                if hit!=null:approach_wall[lane]=minf(approach_wall.get(lane,INF),point.distance_to(hit))
        var note:="" if not approach_wall.has(lane) else " 路径受限 %.2f m"%approach_wall[lane]
        print("NEARBY seed=%d station=%d x=%.5f z=%.5f yaw=%.3f%s"%[seed_id,lane,pose.x,pose.z,rad_to_deg(pose.y),note])

func _nearby_captures():
    for sample in Routes.NEARBY_CAPTURES:
        var site:int=sample[1]
        var original:Vector3=hills.starts[site-1]
        selected.seed=str(sample[0])
        _nearby(sample[0],[site])
        for move in sample[2]:
            var actual:=_probe(site,move,"near"+selected.seed)
            var accepted:=["done"] if move in Routes.AIR_INPUTS else ["done","short","stationary"]
            expect(actual.result in accepted,"附近复测未接入 "+str(actual))
        hills.starts[site-1]=original
        selected.erase("seed")

func _stations():
    for code in a.mountain.KEYS:
        key(code)
        expect(a.station==hills.KEYS[code],"山地功能键")
    expect(hills.shifted.size()==hills.APPROACHES.size(),"角度按键重复")
    for code in hills.shifted:
        key(code,true)
        var lane:int=hills.shifted[code]
        expect(a.station==lane and a.position.distance_to(hills.spawn(lane))<.001,"山地斜向站位")
        expect(absf(a._yaw-hills.starts[lane-1].y)<.001,"山地角度")
        hold(.2)
        expect(a.is_on_floor(),"斜向站位悬空")
    for i in range(1,10):
        key(KEY_0+i)
        expect(a.station==i,"山地数字键")
        hold(.18)
        var hit:Dictionary=a.perception.ground(a.position,.1,.13,.72)
        expect(a.is_on_floor() and not hit.is_empty(),"练习点悬空")
        if not hit.is_empty():
            expect(absf(hit.position.y-hills.level(a.position.x,a.position.z))<.001,"表面和碰撞网格不一致")
        a.recent.record(a,dt)
        var frame:Dictionary=a.recent.movement()
        expect(frame.has("feet_mm") and frame.has("slope_deg") and frame.has("foot_ground_m"),"回看没有脚底数据")
        for point:Array in frame.get("foot_ground_m",[]):
            expect(absf(point[1]-hills.level(point[0],point[2]))<.0001,"回看标记不在脚下坡面")
        key(KEY_0)
        expect(a.station==i and a.position.distance_to(hills.spawn(i))<.001,"山地重试")
    # Check interior points on both halves of the mesh quads with real
    # physics rays, independently of the height interpolator and spawns.
    var checked:=0
    var rng:=RandomNumberGenerator.new()
    rng.seed=42013
    for j in 384:
        var here:=Vector3(rng.randf_range(-25.,25.),13.,rng.randf_range(-25.,25.))
        var ground:Dictionary=a.perception.ray(here,here-Vector3.UP*16.)
        expect(not ground.is_empty(),"山地网格有洞")
        if ground.is_empty() or ground.collider!=hills.ground:continue
        checked+=1
        expect(a.GroundPatch.continuous_grid(ground) and absf(ground.position.y-hills.level(here.x,here.z))<.001,"坡面与高度插值不一致")
    expect(checked>300,"未覆盖山地表面")
    for page in a.choices.PAGES:
        for control in page:
            expect(control[0] in Routes.SETTINGS and control[0] in a.choices.COMPANY,"动作组缺少地形测试 "+str(control[0]))
            for move in Routes.SETTINGS.get(control[0],[]):expect(move in Routes.COMMANDS,"未登记输入 "+move)
    # Every new input needs at least one independent, visible-mesh case.
    var covered:={}
    for lane in Routes.CAPTURES:
        for move in Routes.CAPTURES[lane]:
            expect(move in Routes.COMMANDS and lane in Routes.OPEN+Routes.CONFINED+Routes.LEDGES+hills.shifted.values(),"蒙皮用例没有对应的站位或输入")
            covered[move]=true
    for move in Routes.COMMANDS:
        expect(covered.has(move),"新动作缺少蒙皮用例 "+move)
        var trial:Array=Routes.COMMANDS[move]
        expect(trial.size()==5 and not trial[4].is_empty(),"操作缺少按键说明 "+move)
    for sample in Routes.NEARBY_CAPTURES:
        expect(sample[1] in Routes.CONFINED+hills.shifted.values(),"偏移采样需要墙边或角落")
        for move in sample[2]:expect(move in Routes.COMMANDS,"偏移采样未登记按键 "+move)
    for preset in Routes.CHOICE_CAPTURES:
        expect(preset[0] in Routes.SETTINGS and preset[3] in Routes.SETTINGS[preset[0]],"备选片段缺少地形按键")
        expect(preset[4] in Routes.RESULT_NAMES and not preset[5].is_empty(),"备选片段缺少验证标准")
    for trigger in a.ACTION_KEYS+[KEY_G]:
        if trigger==KEY_CTRL:continue # Z alias
        var wired:=false
        for spec:Array in Routes.COMMANDS.values():
            if spec[1]==trigger:wired=true
        expect(wired,"新按键未登记地形输入 "+OS.get_keycode_string(trigger))


func _write_course():
    var data:=FileAccess.open(folder+"/mountain.bin",FileAccess.WRITE)
    var heights:=PackedFloat32Array()
    for point in hills.ground.vertices:heights.append(point.y)
    data.store_buffer(heights.to_byte_array())
    data.close()
    # Store the actual rigid solids for the independent Blender skin check.
    var solids:=[]
    for panel in a._panels:
        var box:AABB=a._panels[panel]
        var low:=box.position
        var high:=box.end
        for child in panel.get_children():
            if child is CollisionShape3D:
                expect(child.shape is BoxShape3D and child.global_basis==Basis.IDENTITY,"训练墙不再是正交箱体，需同步网格测试")
        solids.append([[low.x,low.y,low.z],[high.x,high.y,high.z]])
    var episodes:=[]
    for trial in Routes.PART_CAPTURES:episodes.append("mix%d_0_%d_%s"%[trial[2],trial[0],trial[1]])
    for lane in Routes.CAPTURES:
        for key in Routes.CAPTURES[lane]:episodes.append("mountain_0_%d_%s"%[lane,key])
    for sample in Routes.NEARBY_CAPTURES:
        for key in sample[2]:episodes.append("near%d_0_%d_%s"%[sample[0],sample[1],key])
    for i in Routes.CHOICE_CAPTURES.size():
        var spec:Array=Routes.CHOICE_CAPTURES[i]
        episodes.append("option%d_0_%d_%s"%[i,spec[2],spec[3]])
    var desc:=FileAccess.open(folder+"/mountain.json",FileAccess.WRITE)
    # The report reads this catalogue, so an omitted station, input or
    # alternative cannot silently reduce the denominator.
    var options:={}
    for page in a.choices.PAGES:
        for control in page:
            var k:String=control[0]
            for i in range(3,control.size()):
                var choice:Array=control[i]
                if choice[0]!=a.choices.COMPANY[k]:
                    options[k+"="+choice[0]]=[control[1],choice[1],Routes.SETTINGS[k]]
    var shortcuts:={}
    for i in range(1,10):shortcuts[i]=str(i)
    for keycode in hills.KEYS:shortcuts[hills.KEYS[keycode]]=OS.get_keycode_string(keycode)
    for keycode in hills.shifted:shortcuts[hills.shifted[keycode]]="Shift + "+OS.get_keycode_string(keycode)
    shortcuts[hills.edge_station]="Shift + ]"
    var moves:={}
    var bindings:=[]
    for move in Routes.COMMANDS:
        moves[move]=Routes.COMMANDS[move][0]
        bindings.append([move,Routes.COMMANDS[move][4]])
    var suite:={"version":version,"compositions":Routes.COMPOSITIONS,"cm":CM,"bindings":bindings,"commands":moves,"options":options,"names":hills.names,"keys":shortcuts,
        "results":Routes.RESULT_NAMES,
        "open":Routes.OPEN,"confined":Routes.CONFINED,"angles":hills.shifted.values(),
        "ledges":Routes.LEDGES,"steps":Routes.STEPS}
    desc.store_string(JSON.stringify({"size":hills.N,"cell":hills.CELL,"walls":solids,"episodes":episodes,"suite":suite}))
    desc.close()

func run():
    start_ms=Time.get_ticks_msec()
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--") and "=" in arg:selected[arg.get_slice("=",0).trim_prefix("--")]=arg.get_slice("=",1)
    group=selected.get("group","core")
    if group not in ["all","smoke","core","daily","ledges","skin","variants","angles","rim","pilot","cells"]:
        push_error("未知的地形测试组 "+group)
        quit(1)
        return
    if selected.has("runup"):
        var move:String=selected.get("move","")
        if not move in Routes.COMMANDS or Routes.COMMANDS[move][3] not in Command.RUN_UP or int(selected.runup)<0:
            push_error("助跑时间需配合带助跑的操作，如 sprint_e")
            quit(1)
            return
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    hills=a.mountain
    if not hills:
        push_error("需要 --mountain")
        quit(1)
        return
    await physics_frame
    await physics_frame
    a.choices.company()
    a.footwork.enabled=true
    folder=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    DirAccess.make_dir_recursive_absolute(folder)
    version=Version.describe(a)
    if version.is_empty():
        quit(1)
        return
    print("TERRAIN_VERSION ",version.id)
    var suffix:String=selected.get("tag",group)
    if selected.has("seed"):
        if save or not String(selected.seed).is_valid_int():
            push_error("附近复测需要整数种子，不能覆盖固定蒙皮样本")
            quit(1)
            return
        suffix=selected.get("tag","replay_nearby")
    if selected.has("lane") and int(selected.lane) not in range(1,hills.names.size()+1):
        push_error("未知的山地测试点")
        quit(1)
        return
    if not suffix.is_valid_identifier():
        push_error("记录名称非法")
        quit(1)
        return
    report=FileAccess.open(folder+"/mountain-%s-%d.jsonl"%[suffix,hz],FileAccess.WRITE)
    if save:_write_course()
    match group:
        "cells":lanes=Routes.OPEN+Routes.CONFINED+hills.shifted.values()+[hills.edge_station]
        "pilot":lanes=Routes.PILOT.keys()
        "rim":lanes=[hills.edge_station]
        "all":lanes=Routes.OPEN+Routes.CONFINED+Routes.LEDGES
        "angles":lanes=hills.shifted.values()
        "variants":lanes=Routes.OPEN+Routes.CONFINED+hills.shifted.values()
        "ledges":lanes=Routes.LEDGES
        "skin":lanes=Routes.CAPTURES.keys()
        _:lanes=Routes.CORE+Routes.LEDGES
    # A developer checking a single new move gets all the wall angles
    # as well, with no second command and without rewriting the full runs.
    if (selected.has("move") or selected.has("side")) and group=="all":lanes.append_array(hills.shifted.values())
    if selected.has("lane") and group not in ["skin","ledges","rim"]:lanes=[int(selected.lane)]
    commands=Routes.SIDE_INPUTS if selected.has("side") else Routes.COMMANDS.keys()
    if selected.has("move"):commands=[selected.move] if selected.move in commands else []
    _stations()
    if selected.has("seed"):_nearby(int(selected.seed),lanes)
    for actor in 3:
        if actor:scene.choose(actor)
        id=scene.body.get_meta("profile")
        if selected.has("body") and selected.body!=id:continue
        sk=scene.skeleton
        head=sk.find_bone(&"head")
        pelvis=sk.find_bone(&"pelvis")
        toes=PackedInt32Array([sk.find_bone("ball_l"),sk.find_bone("ball_r")])
        hands=PackedInt32Array([sk.find_bone("hand_l"),sk.find_bone("hand_r")])
        bind_capture()
        for cm in CM:
            if selected.has("cm") and int(selected.cm)!=cm:continue
            if group=="skin" and cm!=0:continue
            # Manual IK evaluation also queues a thread-group notification.
            # Let the engine process it between independent profiles. Never
            # yield inside an input, a transition, or a capture.
            if count:await physics_frame
            expect(Engine.is_in_physics_frame(),"地形扫描必须在固定物理帧中运行")
            height=cm
            start(10,"fit",false)
            hold(.18)
            expect(a.fit.set_at_rest(a,cm*.01),"身高")
            for lane in lanes:
                if selected.has("lane") and lane!=int(selected.lane):continue
                if group=="cells":
                    _compositions(lane)
                    report.flush()
                    continue
                if group=="variants":
                    if lane not in Routes.LEDGES:_variants(lane)
                    report.flush()
                    continue
                for name in commands:
                    if group=="pilot" and name not in Routes.PILOT.get(lane,[]):continue
                    if lane in Routes.LEDGES and not Routes.uses_hands(name):continue
                    if group=="smoke" and lane not in Routes.LEDGES and name not in Routes.SMOKE:continue
                    if group=="daily" and lane not in Routes.LEDGES and height!=0 and name not in Routes.SMOKE:continue
                    if group=="skin" and (height!=0 or name not in Routes.CAPTURES.get(lane,[])):continue
                    _probe(lane,name)
                report.flush()
            var complete:=not selected.has("lane") and not selected.has("move") and not selected.has("side")
            if group=="pilot" and complete and not selected.has("seed"):
                _choice(Routes.DIAGONAL_ENTRY,"pilot")
            if group=="daily" and complete and not selected.has("seed"):
                _choice(Routes.DIAGONAL_ENTRY,"diagonal")
            if group=="skin" and complete:
                for idx in Routes.CHOICE_CAPTURES.size():
                    _choice(Routes.CHOICE_CAPTURES[idx],"option%d"%idx)
                _nearby_captures()
                for trial in Routes.PART_CAPTURES:_one_mix(trial[0],trial[1],trial[2])
                report.flush()
            print("MOUNTAIN_PROFILE ",id," ",cm," total=",count," t=",snappedf(.001*(Time.get_ticks_msec()-start_ms),.1)," errors=",errors)
        a.fit.apply(a,0.)
    report.close()
    expect(count>0,"地形组合为空")
    if group=="skin" and not selected.has("lane") and not selected.has("move"):
        var per_body:=Routes.CHOICE_CAPTURES.size()+Routes.PART_CAPTURES.size()
        for captures in Routes.CAPTURES.values():per_body+=captures.size()
        for sample in Routes.NEARBY_CAPTURES:per_body+=sample[2].size()
        expect(count==per_body*(1 if selected.has("body") else 3),"蒙皮用例有遗漏")
    for i in 2:
        key(KEY_F12)
        await process_frame
        await physics_frame
        expect(a.office and is_instance_valid(a.mountain)==(i==1),"F12 切换后训练场错误")
        hold(.22)
        expect(a.is_on_floor(),"换场后悬空")
    print("MOUNTAIN_MATRIX hz=",hz," group=",group," tested=",count," results=",counts," errors=",errors)
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
