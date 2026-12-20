extends "course_driver.gd"
## Play actual assembled poses on both courses. Base takes own all travel.
const Measure=preload("res://library/cells/rig_measure.gd")
const Stamp=preload("cell_stamp.gd")
var stamp:Dictionary
const HEIGHTS:=[0,120,135,150,165,180]
const OPTIONS:={"frontflip":["tuck","scissor"],"jump":["company","local"]}
# Independent expected sources. Inverting the base must invert every
# selection, even when the two full takes happen to have the same clock.
const CODES:={"frontflip":[["R043","R043","R043"],["R061","R061","R061"]],
    "jump":[["R017","R018","R019"],["A050","A051","A052"]]}
var data:FileAccess
var checked:=0
var cm:=0
var quick:=false
var mode:="company"

func _combo(action:String,owner:int,mask:int) -> Dictionary:
    var c=a.choices
    c.company()
    c.set_one("links",mode)
    expect(c.selected.links==mode,"未应用指定的衔接方式")
    var group:String=c.cells.actions[action].preview
    c.set_one(group,OPTIONS[action][owner])
    var expected:=[]
    var changes:=[]
    for i in 3:
        var option:=owner^((mask>>i)&1)
        var part:String=CODES[action][option][i]+"/"+c.cells.actions[action].chain[i]
        expected.append(part)
        if option!=(owner^(mask&1)):changes.append(part)
        if mask&(1<<i):
            expect(c.cells.set_source(action,c.cells.actions[action].chain[i],OPTIONS[action][1-owner]),"无法选择试验片源")
    var site:="office" if a.office else "local"
    var tag:="mix_%s_%s_%s_%d_%d_%d"%[site,mode,action,cm,owner,mask]
    start(1 if a.office else 2,tag,false)
    hold(.16)
    var origin:Vector3=a.global_position
    var probe:=Measure.new(sk,a._sole,hz)
    probe.observe(probe.read(sk.global_transform),true)
    var peak:=0.
    var high:={}
    var confirmed:={}
    var seams:=[]
    var bindings:={}
    var actual:=[]
    var previous_tick:=-1
    var intervals:=[]
    var loaded:={"push":[],"land":[]}
    var arrival_weight:=0.
    var gaps:={"push":0.,"land":0.}
    var planned:=[]
    var fallback:=""
    var turned:=false
    var first_air:=-1
    var settled:=0
    var target:=KEY_SPACE if action=="jump" else KEY_Q
    if save and a.office and owner==0:
        capture(tag)
        recorder.info.cell_stamp=stamp
    for j in ceili(hz*2.35):
        tick(target if j==0 else 0)
        var now:=probe.read(sk.global_transform)
        var source:String=a._anim.current_animation
        if source.is_empty() and not a._anim.assigned_animation.is_empty():
            var assigned:String=a._anim.assigned_animation
            if absf(a._anim.get_animation(assigned).length-a._anim.current_animation_position)<.00001:source=assigned
        var sample:Dictionary=a.choices.cells.at(source,a._anim.current_animation_position)
        var at_ground:bool=a.is_on_floor() and a.position.y-origin.y<.025 and sample.get("cell","")!="turn_front"
        var reading:=probe.observe(now,at_ground)
        # Contact comes from the motor and the take's push/touch clocks.
        # Never treat an entire airborne or preparation interval as loaded.
        var phase:=""
        if action=="jump" and a.is_on_floor():
            if a._takeoff>0.:phase="push"
            elif a._landing>0.:phase="land"
        elif action=="frontflip" and a._flight and not a._flight.grounded:
            if a._elapsed<=a._flight.push-.025:phase="push"
            elif a._elapsed>=a._flight.touch+.025:phase="land"
        if phase!="":
            loaded[phase].append(j)
            gaps[phase]=maxf(gaps[phase],1000.*minf(now.gap.x,now.gap.y))
        var q:Dictionary=a.assembly.current
        if not q.is_empty():
            if q.has("arrival"):
                expect(q.cell=="flight" and q.arrival==expected[2] and not a.is_on_floor(),"提前对齐了错误的落地片段")
                arrival_weight=maxf(arrival_weight,q.arrival_weight)
            var prior:float=high.get(q.id,0.)
            high[q.id]=maxf(prior,q.weight)
            # Verify the actual local forearm rotation of a substituted
            # pose. A matching key in a log is not playback evidence.
            if q.clip!=source and not confirmed.has(q.id):
                if not bindings.has(q.id):bindings[q.id]=false
                var target_clip:Animation=a._anim.get_animation(q.clip)
                var carrier:Animation=a._anim.get_animation(source)
                for bone in [&"lowerarm_l",&"lowerarm_r",&"upperarm_l",&"upperarm_r"]:
                    var track:=NodePath(".:"+String(bone))
                    var ix:=target_clip.find_track(track,Animation.TYPE_ROTATION_3D)
                    var original:=carrier.find_track(track,Animation.TYPE_ROTATION_3D)
                    if ix<0 or original<0:continue
                    var desired:=target_clip.rotation_track_interpolate(ix,q.source_frame/60.).normalized()
                    var raw:=carrier.rotation_track_interpolate(original,q.carrier_frame/60.).normalized()
                    var present:=sk.get_bone_pose_rotation(sk.find_bone(bone)).normalized()
                    if desired.angle_to(raw)>.035 and desired.angle_to(present)<.006:
                        confirmed[q.id]=true
                        break
        if not a.assembly.decision.is_empty():
            planned=a.assembly.decision.parts
            fallback=a.assembly.decision.get("fallback","")
        if not sample.is_empty() and sample.cell!="whole":
            var active_id:String=q.id if q.get("weight",0.)>=.5 else a.choices.cells.library.per_clip[source][sample.cell]
            if previous_tick>=0:expect(j==previous_tick+1,"两个来源区间之间有空帧")
            previous_tick=j
            if actual.is_empty() or actual.back()!=active_id:
                if not actual.is_empty():
                    reading.merge({"from":actual.back(),"to":active_id,"frame":j})
                    seams.append(reading)
                actual.append(active_id)
                intervals.append([j,j])
            intervals[-1][1]=j
        peak=maxf(peak,a.position.y-origin.y)
        if first_air<0 and a.position.y-origin.y>.025:first_air=j
        turned=turned or now.pos[2].y<now.pos[0].y-.09*a.fit.ratio
        if first_air>=0 and a.is_on_floor() and a._action==&"" and a._takeoff<=0. and a._landing<=0.:settled+=1
        else:settled=0
        if settled>roundi(.18*hz):break
    if recorder.stream:recorder.info.loaded=loaded
    stop()
    for phase in loaded:
        expect(loaded[phase].size()>0 and gaps[phase]<24.,"缺少支撑帧或双脚同时离地 "+phase+" "+str(gaps))
        gaps[phase]=snappedf(gaps[phase],.01)
    var row:=probe.summary()
    row.loaded=loaded
    row.gap_mm=gaps
    row.arrival_weight=arrival_weight
    expect((arrival_weight>0.)==(action=="jump" and not changes.is_empty()),"触地前未准备落地姿势 "+str(actual))
    row.merge({"stamp":stamp,"mode":mode,"spans":intervals,"seams":seams,"substituted":bindings.keys(),"confirmed":confirmed.keys(),"profile":id,"cm":cm,"hz":hz,"site":site,"action":action,"owner":owner,"mask":mask,
        "parts":planned,"actual":actual,"weights":high,"fallback":fallback,"inverted":turned,"first_air":first_air,
        "peak_m":peak,"end_m":(a.global_position-origin).slide(Vector3.UP).length(),"recovered":settled>0})
    expect(fallback=="" and (not mask or actual==planned) and actual.size()==3 and seams.size()==2,"装配序列错误 "+str(actual)+" "+fallback)
    expect(row.recovered and first_air>=0 and turned==(action=="frontflip"),"未离地、翻转或恢复")
    expect(probe.peak_deg<=maxf(50.,3000./hz) and probe.peak_mps<16. and probe.minimum>=-.003,
        "关节或骨盆突变、穿入地面 "+str(row))
    expect(actual==expected,"实播与选择不同 "+str([actual,expected]))
    expect(confirmed.size()==bindings.size() and bindings.keys()==changes,"未在骨架上确认换段 "+str([changes,bindings,confirmed]))
    data.store_line(JSON.stringify(row))
    checked+=1
    return row

func real_course():
    quick="fast" in OS.get_cmdline_user_args()
    if not data:
        for arg in OS.get_cmdline_user_args():
            if arg.begins_with("--links="):mode=arg.get_slice("=",1)
        if mode not in ["company","instant","direct"]:
            expect(false,"未知的衔接方式 "+mode)
            return
        stamp=Stamp.describe(a)
        DirAccess.make_dir_recursive_absolute(folder)
        data=FileAccess.open(folder+"/cell-play-%s-%s-%d.jsonl"%[mode,"quick" if quick else "full",hz],FileAccess.WRITE)
    for site in 2:
        if site and quick:break
        if site:scene.switch_course()
        for size in HEIGHTS:
            if quick and size!=0:continue
            cm=size
            start(1,"fit",false)
            hold(.15)
            if a.office:expect(a.fit.set_at_rest(a,cm*.01),"切换身高")
            else:a.fit.apply(a,cm*.01)
            for action in OPTIONS:
                for owner in 2:
                    for mask in 8:
                        _combo(action,owner,mask)
            data.flush()
            print("CELL_LIVE ",id," ",cm," ",site," n=",checked," errors=",errors)
        a.choices.company()
        a.fit.apply(a,0.)
        if site:scene.switch_course()
    if id=="man":
        data.close()
        expect(checked==(96 if quick else 1152),"装配数量不完整")
        if not errors:print("CELL_LIVE_OK hz=",hz," mode=",mode," n=",checked," errors=",errors)
