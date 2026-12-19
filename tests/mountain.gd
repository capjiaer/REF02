extends "office.gd"
## Feed normal controller inputs. No target locations or forced clip seeks
## are used during the actions. Each row describes one real attempt.
const Routes=preload("terrain_actions.gd")
const CM:=[0,120,135,150,165,180]
const RUN_UP:=["run","brake","turn_back","run_link"]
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

func active() -> bool:
    return a._action!=&"" or a._takeoff>0. or not a.is_on_floor() or a._carry_fall or a.air_link.active or a.surfaces.grip.pending()

func _hand_pose(bone:int) -> Quaternion:
    return (sk.global_basis*sk.get_bone_global_pose(bone).basis).get_rotation_quaternion().normalized()

func _probe(lane:int,name:String,edition:="mountain") -> Dictionary:
    var test:Array=Routes.COMMANDS[name]
    var keycode:int=test[1]
    var x:int=test[2]
    var mode:String=test[3]
    label="%s_%d_%d_%s"%[edition,height,lane,name]
    start(lane,label,false)
    hold(.42 if lane==hills.edge_station else .13)
    expect(a.is_on_floor(),"起点不稳")
    var sprint:=mode in ["run","sprint","run_link","turn_back"]
    var running_entry:=mode in RUN_UP
    var lead:=roundi(.001*int(selected.get("runup","500"))*hz) if running_entry else 0
    for frame in lead:tick(0,-1,true)
    if mode in ["low","prone"]:
        tick(KEY_C if mode=="low" else KEY_Z)
        hold(.78 if mode=="low" else 1.4)
        # Alternate mocap clips have different lengths. Wait for the real
        # posture change before testing the reverse transition.
        for j in hz:
            if a._action==&"":break
            tick()
    var ready:bool=mode!="low" or a._pose==a.DUCK
    if mode=="prone":ready=a._pose==a.PRONE
    var speed_before:float=a.speed_mps
    var had_run:bool=running_entry and a._is_running() and speed_before>.1
    var moving_jump:=false
    var staying:bool=name in Routes.FEET
    var inverted:=false
    var airborne:=false
    var shortened:=false
    var brake_trim:=0.
    var fixed:=false
    var catch_edge:=false
    var seeking:=false
    var chain:=false
    var promised:=Vector3.INF
    var rolling:=false
    var grip_hint:=""
    var roll_sent:=false
    var max_shift:=0.
    var skin_contact:=INF
    var feet_frames:=0
    var rejected:=""
    var linked:=""
    var contact:=""
    var entry:=""
    var home:Vector3=a.global_position
    var tilt:=rad_to_deg(acos(clampf(a.get_floor_normal().y,-1.,1.)))
    var upright:Quaternion=(sk.global_basis*sk.get_bone_global_pose(pelvis).basis).get_rotation_quaternion().normalized()
    var gap:float=INF
    var standing:=0.
    var planted:=0.
    var overhead:=0.
    var turn:=0.
    var slip:=0.
    var last_toe:=[Vector3.ZERO,Vector3.ZERO]
    var last_contact:=[false,false]
    var contact_tick:=-2
    var count_feet:=0
    var launch:=0.
    var recovery:=0.
    var launch_ticks:=0
    var recovery_ticks:=0
    var wrist_turn:=0.
    var last_hand:Array[Quaternion]=[]
    if keycode==KEY_E:
        for bone in hands:last_hand.append(_hand_pose(bone))
    var stamp:=0.
    var worst_time:=-1.
    var finish_time:=0.
    var moved:=false
    var open:=lane in Routes.OPEN and not approach_wall.has(lane)
    var intent:bool=Routes.uses_hands(name)
    var keep:=1.4 if staying else 5.6
    if name=="idle":keep=.68
    if name=="brake":keep=.82
    var link_frame:=roundi(.14*hz)
    seen.clear()
    if save and group=="skin":capture(label)
    if out:info.loaded={"push":[],"land":[],"step":[]}
    for i in ceili(hz*keep):
        stamp=i*dt
        var code:=keycode if i==0 else 0
        if mode in ["link","run_link"] and i==link_frame:code=KEY_Q if name.ends_with("_q") else KEY_E
        if mode=="roll_link" and not roll_sent and a._roll_window.y>0. and a._elapsed>=a._roll_window.x:
            code=KEY_V
            roll_sent=true
        if mode=="grab_jump" and i==roundi(.28*hz):code=KEY_F
        var walk:=mode in ["walk","jog","sprint"] or (mode in ["run","run_link"] and (i==0 or (keycode==KEY_SPACE and stamp<.80)))
        var dir_z:=1 if mode in ["reverse","turn_back"] else (-1 if walk else 0)
        var dir_x:=x if staying or i==0 else 0
        tick(code,dir_z,(sprint and dir_z!=0) or mode=="shift",dir_x,mode=="grab_jump" and stamp>=.28,mode=="jog")
        if keycode==KEY_SPACE and a.air_link.armed and a._jump!=a.JUMP:moving_jump=true
        rolling=rolling or a._action==&"landing_roll"
        if intent and not a.surfaces.terrain.reason.is_empty():grip_hint=a.surfaces.terrain.reason
        max_shift=maxf(max_shift,a.practice._retreat.length())
        if not a.recent._pending.is_empty() or a.recent._exit!="":
            a.recent.record(a,dt)
            var note:Dictionary=a.recent.last_flip()
            brake_trim=note.get("brake_trim_m",brake_trim)
            contact=note.get("exit",contact)
            fixed=note.get("in_place",fixed)
            if note.has("matched_turn"):shortened=not note.matched_turn
        airborne=airborne or not a.is_on_floor()
        moved=moved or active()
        if entry.is_empty() and a._action!=&"":entry=a._action
        # The motor can come to a stop against a panel a tick before E.
        # Check the wrist in world space across the actual handoff.
        if stamp<.24 and not last_hand.is_empty() and entry in ["backflip","run_backflip"]:
            for hand in 2:
                var rot:=_hand_pose(hands[hand])
                wrist_turn=maxf(wrist_turn,rad_to_deg(rot.angle_to(last_hand[hand])))
                last_hand[hand]=rot
        if a._blocked>0.:rejected=a._obstruction if not a._obstruction.is_empty() else "动作空间不足"
        catch_edge=catch_edge or a.practice.active or a.surfaces.active
        seeking=seeking or a.surfaces.grip.pending()
        if name=="air_e" and a.air_link.active and not chain:promised=a.air_link.landing
        chain=chain or a.air_link.active
        if a.air_link.reason!="":linked=a.air_link.reason
        overhead=maxf(overhead,a.position.y-home.y)
        var hip:=sk.get_bone_global_pose(pelvis)
        inverted=inverted or sk.get_bone_global_pose(head).origin.y<hip.origin.y-.09*a.fit.ratio
        var now:Quaternion=(sk.global_basis*hip.basis).get_rotation_quaternion().normalized()
        turn=maxf(turn,rad_to_deg(upright.angle_to(now)))
        upright=now
        var below:Vector2=a.footing.gap
        if is_finite(below.x):
            feet_frames+=1
            skin_contact=minf(skin_contact,a.footing.body_gap)
            gap=minf(gap,minf(below.x,below.y))
            if stamp>.18 and name=="idle":standing=maxf(standing,maxf(below.x,below.y))
            # Use the recorded contact markers, leaving the immediate
            # toe-off and first touch to the capture. Never pin a swing.
            if name in Routes.PLANTED and a._flight and not a._flight.grounded:
                var low:=minf(below.x,below.y)
                if a._elapsed<=a._flight.push-.025 and not running_entry:
                    launch=maxf(launch,low)
                    launch_ticks+=1
                    if out:info.loaded.push.append(info.frames-1)
                elif a._elapsed>=a._flight.touch+.025:
                    recovery=maxf(recovery,low)
                    recovery_ticks+=1
                    if out:info.loaded.land.append(info.frames-1)
            if name in Routes.STEPS and stamp>.20 and a.is_on_floor() and a.speed_mps>.15:
                var low:=minf(below.x,below.y)
                if low>planted:
                    planted=low
                    worst_time=stamp
                count_feet+=1
                if out:info.loaded.step.append(info.frames-1)
                for leg in 2:
                    var pressed:bool=a.footing.contact[leg]>.92 and below[leg]<.016
                    var toe:=sk.to_global(sk.get_bone_global_pose(toes[leg]).origin)
                    if pressed and last_contact[leg] and contact_tick==i-1:
                        var prior:Vector3=last_toe[leg]
                        slip=maxf(slip,(toe-prior).slide(Vector3.UP).length()*hz)
                    last_contact[leg]=pressed
                    last_toe[leg]=toe
                contact_tick=i
        if staying:continue
        if a.surfaces.grip.holding or (a.practice.active and a._action==a.practice.CLING):break
        if active():finish_time=0.
        else:finish_time+=dt
        if finish_time>.20 and (moved or rejected!=""):break
        if not moved and stamp>.6:break
    stop()
    var travel:Vector3=a.global_position-home
    var dist:=travel.slide(Vector3.UP).length()
    var outcome:="done"
    var reason:=rejected
    var done:bool=not active()
    var hanging:bool=a.surfaces.grip.holding or a.practice.active
    if not ready:
        outcome="missed"
        reason="预备姿态没有完成"
    elif catch_edge:
        outcome="grip" if hanging else ("mount" if done and travel.y>.12 else "unfinished")
    elif seeking:
        outcome="seek"
    elif contact!="" and contact!="落地收步":
        outcome="fall" if contact=="转入自由下落" else "impact"
        reason=contact
    elif not rejected.is_empty():
        outcome="blocked"
    elif intent:
        outcome="no_target" if grip_hint.is_empty() else "unreachable"
        reason=grip_hint
    elif not done:
        outcome="unfinished"
    elif mode=="roll_link" and not rolling:
        outcome="link_missed"
        reason="未接入落地滚翻"
    elif mode in ["link","run_link"] and not chain:
        outcome="link_missed"
        reason=linked
    elif name in ["leap","jump"] and not airborne:
        outcome="missed"
    elif name in Routes.CROUCH+Routes.PRONE and a._pose!=(a.DUCK if name in Routes.CROUCH else a.PRONE):
        outcome="missed"
    elif name in ["rise_duck","rise_crawl"] and a._pose!=a.HEIGHT:
        outcome="missed"
    elif name=="dance" and not seen.has("ref_055"):
        outcome="missed"
    elif name=="brake" and a.speed_mps>.04:
        outcome="unfinished"
    elif staying and name not in ["idle","brake"] and (dist<.20 or a.speed_mps<.04):
        outcome="stopped"
    elif not staying and not moved:
        outcome="missed"
    elif (keycode in [KEY_Q,KEY_E,KEY_X,KEY_Y,KEY_I,KEY_U] or chain) and not inverted:
        outcome="no_turn"
    elif contact=="落地收步":outcome="braked"
    elif fixed:outcome="stationary"
    elif shortened:outcome="short"
    count+=1
    counts[outcome]=counts.get(outcome,0)+1
    var row:={"body":id,"hz":hz,"variant":variant,"slope_deg":snappedf(tilt,.1),"title":test[0],"land":hills.names[lane-1],"open":open,
        "brake_trim_m":snappedf(brake_trim,.001),"entry_mps":snappedf(speed_before,.01),"pre_run":running_entry,"run_entry":had_run,"runup_ticks":lead,
        "jump_from_run":moving_jump if keycode==KEY_SPACE else null,"peak_offset_mm":snappedf(max_shift*1000.,.1),
        "foot_frames":feet_frames,"sample_mm":snappedf(skin_contact*1000.,.1) if is_finite(skin_contact) else null,"cm":height,"station":lane,"move":name,"result":outcome,"reason":reason,
        "clip":entry,"seen":seen.keys(),"horizontal_m":snappedf(dist,.001),"rise_m":snappedf(travel.y,.001),
        "peak_m":snappedf(overhead,.001),"time":snappedf(stamp,.001),"inverted":inverted,"settled":done,
        "min_mm":snappedf(gap*1000.,.1) if is_finite(gap) else null,"standing_mm":snappedf(standing*1000.,.1),
        "push_mm":snappedf(launch*1000.,.1),"push_ticks":launch_ticks,
        "land_mm":snappedf(recovery*1000.,.1),"land_ticks":recovery_ticks,
        "support_mm":snappedf(planted*1000.,.1),"support_frames":count_feet,"worst_s":snappedf(worst_time,.001),
        "toe_max_mps":snappedf(slip,.01),"joint_deg":snappedf(turn,.1)}
    if entry in ["backflip","run_backflip"]:
        row.wrist_deg=snappedf(wrist_turn,.01)
        expect(wrist_turn<maxf(50.,3000./hz),"后翻切入时手腕突转 "+str(row))
    if selected.has("seed"):
        var spawn:Vector3=hills.starts[lane-1]
        row.station_seed=int(selected.seed)
        if approach_wall.has(lane):row.wall_ahead_m=snappedf(approach_wall[lane],.001)
        row.start_xz_yaw=[spawn.x,spawn.z,rad_to_deg(spawn.y)]
    report.store_line(JSON.stringify(row))
    if selected.has("move"):
        var profile:="原身高" if not height else "%d cm"%height
        var choice:="" if variant=="company" else "  "+variant
        var note:="刹步缩短 %.2f m"%brake_trim if brake_trim>0. and not reason else reason
        if running_entry:
            var pace:="助跑" if had_run else "未到冲刺速度"
            note="%s · %d 帧 · %.2f m/s  %s"%[pace,lead,speed_before,note]
        print("TRIAL %s %s  %02d %s  %s%s  %s  %.2f m  %s"%[id,profile,lane,row.land,test[0],choice,
            Routes.RESULT_NAMES.get(outcome,outcome),dist,note])
    expect(outcome in Routes.RESULT_NAMES,"异常结束 "+str(row))
    if open and not intent:
        expect(outcome in ["done","short"],"开阔区域未完成 "+str(row))
        if running_entry:expect(had_run,"开阔区域没有助跑 "+str(row))
        if running_entry and keycode==KEY_SPACE:expect(moving_jump,"开阔区域跑跳退回原地 "+str(row))
    if fixed:expect(dist<.035 and inverted,"原地翻漂移")
    if lane in Routes.LEDGES and (name=="jump_f" or lane==16):expect(outcome in ["mount","grip"],"可达台沿未响应")
    if name=="idle":expect(standing<.015 and is_finite(gap),"静止脚底离地")
    expect(gap>-.003,"脚底穿模")
    if name in Routes.PLANTED and outcome in ["done","short","stationary","braked"]:
        if launch_ticks:expect(launch<.024,"起跳支撑脚离地 "+str(row))
        if recovery_ticks:expect(recovery<.024,"落地支撑脚离地 "+str(row))
    if name in Routes.STEPS:
        if open:expect(count_feet>0,"支撑脚没有采样")
        if count_feet:expect(planted<.024,"支撑脚浮空 "+str(row))
    if name=="air_e" and outcome=="done":
        var drift:float=(promised-a.global_position).slide(Vector3.UP).length()
        expect(drift<.003,"垂直跳接后翻的落脚预测偏差 %.1f 毫米"%[drift*1000.])
    # The measured launch sites leave room to invert. Arbitrary nearby
    # poses and custom run-ups can encounter a genuinely different obstacle.
    if name=="slide" and not selected.has("seed"):
        if lane==28:expect(outcome=="done" and dist>3.4,"背向内角未能滑出 "+str(row))
        if lane in [12,27]:expect(outcome=="blocked" and dist<.05,"滑铲穿过正前方高墙 "+str(row))
    if name in Routes.AIR_AND_SIDE and lane!=hills.edge_station and not selected.has("seed") and not selected.has("runup"):
        if name in Routes.AIR_INPUTS:
            expect(outcome=="done" and inverted and done,"跳接失败 "+str(row))
        else:
            expect(outcome in ["done","short","stationary"] and inverted and done,"侧翻没有完成 "+str(row))
    expect(turn<maxf(50.,3000./hz),"收势瞬间扭转")
    return row

func _choice(preset:Array,edition:String):
    a.choices.company()
    a.choices.set_one(preset[0],preset[1])
    variant=preset[0]+"="+preset[1]
    var row:=_probe(preset[2],preset[3],edition)
    expect(row.clip in preset[5] and row.result==preset[4],"换片后触发或支撑不符 "+str(row))
    a.choices.company()
    variant="company"

func _variants(lane:int):
    for page in a.choices.PAGES:
        for control in page:
            var k:String=control[0]
            if selected.has("setting") and selected.setting!=k:continue
            for i in range(3,control.size()):
                var value:String=control[i][0]
                if value==a.choices.COMPANY[k]:continue
                a.choices.company()
                if k=="turn":a.choices.set_one("direction","free")
                a.choices.set_one(k,value)
                a.footwork.enabled=a.choices.camera_walk
                variant=k+"="+value
                for move in Routes.SETTINGS[k]:
                    if selected.has("move") and selected.move!=move:continue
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
    for move in Routes.COMMANDS:expect(covered.has(move),"新动作缺少蒙皮用例 "+move)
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
    for move in Routes.COMMANDS:moves[move]=Routes.COMMANDS[move][0]
    var suite:={"cm":CM,"commands":moves,"options":options,"names":hills.names,"keys":shortcuts,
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
    if group not in ["all","smoke","core","daily","ledges","skin","variants","angles"]:
        push_error("未知的地形测试组 "+group)
        quit(1)
        return
    if selected.has("runup"):
        var move:String=selected.get("move","")
        if not move in Routes.COMMANDS or Routes.COMMANDS[move][3] not in RUN_UP or int(selected.runup)<0:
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
        "all":lanes=Routes.OPEN+Routes.CONFINED+Routes.LEDGES
        "angles":lanes=hills.shifted.values()
        "variants":lanes=Routes.OPEN+Routes.CONFINED+hills.shifted.values()
        "ledges":lanes=Routes.LEDGES
        "skin":lanes=Routes.CAPTURES.keys()
        _:lanes=Routes.CORE+Routes.LEDGES
    # A developer checking a single new move gets all the wall angles
    # as well, with no second command and without rewriting the full runs.
    if selected.has("move") and group=="all":lanes.append_array(hills.shifted.values())
    if selected.has("lane") and group not in ["skin","ledges"]:lanes=[int(selected.lane)]
    commands=Routes.COMMANDS.keys()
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
                if group=="variants":
                    if lane not in Routes.LEDGES:_variants(lane)
                    report.flush()
                    continue
                for name in commands:
                    if selected.has("move") and selected.move!=name:continue
                    if lane in Routes.LEDGES and not Routes.uses_hands(name):continue
                    if group=="smoke" and lane not in Routes.LEDGES and name not in Routes.SMOKE:continue
                    if group=="daily" and lane not in Routes.LEDGES and height!=0 and name not in Routes.SMOKE:continue
                    if group=="skin" and (height!=0 or name not in Routes.CAPTURES.get(lane,[])):continue
                    _probe(lane,name)
                report.flush()
            var complete:=not selected.has("lane") and not selected.has("move")
            if group=="daily" and complete and not selected.has("seed"):
                _choice(Routes.DIAGONAL_ENTRY,"diagonal")
            if group=="skin" and complete:
                for idx in Routes.CHOICE_CAPTURES.size():
                    _choice(Routes.CHOICE_CAPTURES[idx],"option%d"%idx)
                _nearby_captures()
                report.flush()
            print("MOUNTAIN_PROFILE ",id," ",cm," total=",count," t=",snappedf(.001*(Time.get_ticks_msec()-start_ms),.1)," errors=",errors)
        a.fit.apply(a,0.)
    report.close()
    expect(count>0,"地形组合为空")
    if group=="skin" and not selected.has("lane") and not selected.has("move"):
        var per_body:=Routes.CHOICE_CAPTURES.size()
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
