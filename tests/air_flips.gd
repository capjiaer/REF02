extends "course_driver.gd"
## Compare matched launches through the contact tick. An airborne front
## flip can change horizontal reach, never the initial jump or its gravity.
const LANES:={"open":1,"last":10,"top":18,"close":18,"tread":14,"side":12,"bar":2,"low":2,"ramp":6}
var count:=0
var chords:=0
var turned:=0
var worst:=0.
var rejected:=0
var inverted:=false
var linked:=false
var notice:=""
var prefix:=""
var origin:=Vector3.ZERO
var expected_end:=Vector3.ZERO
var boost:=0.
var trigger:=-1
var extended:=0
var plain_tucks:=0
var flat_pairs:=0
var flat_error:=0.
var aim_error:=0.

func launch(kind:String,code:int,delay:float,record:=false) -> PackedVector3Array:
    var tag:=prefix+kind+"_"+("q" if code==KEY_Q else ("e" if code else "base"))+str(roundi(delay*1000.))
    start(LANES[kind],tag,false)
    var sprint:bool=kind in ["low","bar"]
    if kind in ["close","tread","side"]:hold(.71,-1)
    if kind=="low":a.position.x=-5.5
    if sprint:hold(.30,-1,true)
    if kind=="ramp":
        a.position=Vector3(7,.835,-4.)
        hold(.15)
        hold(.28,-1)
    if kind=="last":
        a.position=Vector3(9.95,1.261,-8.50)
        hold(.12)
    origin=a.position
    trigger=-1
    boost=0.
    var path:=PackedVector3Array()
    var press:=maxi(1,roundi(hz*delay))
    var left_floor:=false
    var observed:=false
    var head:=sk.find_bone(&"head")
    var hip:=sk.find_bone(&"pelvis")
    inverted=false
    linked=false
    notice=""
    seen.clear()
    if save and record:capture(tag)
    for n in roundi(hz*1.4):
        var k:=KEY_SPACE if n==0 else (code if n==press and delay>0. else 0)
        if n==0 and code and delay==0.:
            # Real key events can share a physics tick.
            key(KEY_SPACE)
            key(code)
            k=a._key
        tick(k,-1,sprint)
        path.append(a.position)
        if not a.is_on_floor():left_floor=true
        if not a.air_link.reason.is_empty():notice=a.air_link.reason
        if code and not observed and (a.air_link.active or not notice.is_empty()):
            a.recent.record(a,dt)
            var surface:String=a.recent.movement().surface
            var expected:String=("空中前翻" if code==KEY_Q else "空中后翻") if a.air_link.active else notice.get_slice("，",0)
            expect(surface.begins_with(expected),"回放观察信息 "+surface)
            var attempt:Dictionary=a.recent.last_flip()
            expect(not attempt.is_empty() and attempt.air and attempt.result==("已接入" if a.air_link.active else notice),"空中接翻的反馈与实际结果不一致")
            if a.air_link.active:
                trigger=n
                expected_end=a.air_link.landing
                boost=a.air_link.gain
                expect(is_equal_approx(attempt.get("gain_m",-1.),boost),"反馈丢失预计增程")
            observed=true
        if a.air_link.active:
            linked=true
            if sk.get_bone_global_pose(head).origin.y<sk.get_bone_global_pose(hip).origin.y-.15:inverted=true
        if left_floor and a.is_on_floor():break
    expect(left_floor and a.is_on_floor() and not a.air_link.active and not a.air_link.armed,"空中状态未正常结束")
    if code:
        expect(observed,"没有记录跳接或回退原因")
        hold(.17,-1,sprint)
        expect(a._action==&"" and not a.practice.active and not a.surfaces.active,"空中按键在落地后又触发动作")
    stop()
    return path

func pair(kind:String,base:PackedVector3Array,code:int,delay:float,should_turn:bool,record:=false):
    var path:=launch(kind,code,delay,record)
    var reach:=linked and code==KEY_Q and boost>.0
    var stable:=0.
    for i in mini(path.size(),base.size()):
        if not reach or i<=trigger:
            stable=maxf(stable,path[i].distance_to(base[i]))
        elif i+1<mini(path.size(),base.size()):
            stable=maxf(stable,absf(path[i].y-base[i].y))
    expect(stable<.003,"接翻改变了起跳、重力或未增程的轨迹")
    worst=maxf(worst,stable)
    expect(linked==should_turn and inverted==should_turn,"未按预期完成翻转或安全回退 "+notice)
    if not reach:
        expect(path.size()==base.size() and boost==0.,"后翻、回退或短跳的落地帧改变")
        if linked and code==KEY_Q:plain_tucks+=1
    else:
        extended+=1
        var diff:=path[-1]-base[-1]
        var axis:=(base[-1]-origin).slide(Vector3.UP).normalized()
        var progress:=diff.dot(axis)
        expect(progress>.015 and diff.slide(Vector3.UP).slide(axis).length()<.003,"飞跃横漂或没有向前")
        var slope:=kind=="ramp"
        if slope:
            # Taller runners can land beyond the crest onto its level top.
            var level:=minf(1.60,base[-1].y+.32*progress)
            expect(diff.y>0. and absf(path[-1].y-level)<.003 and path.size()<=base.size(),"上坡没有沿斜面或坡顶落脚")
        else:
            expect(absf(diff.y)<.003 and path.size()==base.size(),"飞跃偏离预期落脚面")
        var err:=path[-1].distance_to(expected_end)
        aim_error=maxf(aim_error,err)
        expect(err<(.03 if slope else .003),"实际和预测落点不符 "+str(err))
    if kind=="open" and code==KEY_Q:
        var length:=(base[-1]-origin).slide(Vector3.UP).length()
        var extra:=(path[-1]-base[-1]).slide(Vector3.UP).length()
        flat_error=maxf(flat_error,absf(extra-.20*length))
        flat_pairs+=1
        expect(reach and flat_error<.003,"平地前翻未延长两成")
    if linked:
        turned+=1
    else:rejected+=1
    count+=1

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    for h in a.fit.sizing.heights:
        start(1,"setup",false)
        hold(.10)
        expect(a.fit.set_at_rest(a,h),"无法换身高")
        prefix="a%d_"%roundi(100.*h)
        for kind in LANES:
            var base:=launch(kind,0,0.)
            var high:bool=kind=="side" and h<1.30
            if kind in ["top","close"]:expect(absf(base[-1].y-3.68)<.025,"普通跳应落到墙顶")
            if kind=="tread":expect(absf(base[-1].y-1.20)<.025,"普通跳应落到第二级")
            if kind=="last":expect(absf(base[-1].y-1.60)<.025,"普通跳应落到坡顶")
            if kind=="side":expect(absf(base[-1].y-(0. if high else .84))<.025,"跳高限制")
            # On a step too tall for the jump, turn in front, land on
            # the launch side and keep the unmodified trajectory.
            pair(kind,base,KEY_Q,.05,true,kind in ["bar","close","side"])
            if high:expect(base[-1].z> -6.5 and a.position.z> -6.5,"接前翻后穿过台阶")
            if kind in ["top","close","tread","ramp","last","open"]:
                pair(kind,base,KEY_Q,.15,true,kind in ["top","ramp","tread"])
            if kind in ["open","close","ramp","side"]:
                pair(kind,base,KEY_E,.05,true,kind in ["close","side"])
                if high:expect(base[-1].z> -6.5 and a.position.z> -6.5,"接后翻后穿过台阶")
            if kind in ["open","close"]:
                for turn in [KEY_Q,KEY_E]:
                    pair(kind,base,turn,0.,true)
                    chords+=1
            if kind=="close":
                pair(kind,base,KEY_Q,.42,false)
        print("AIR_HEIGHT ",id," ",prefix," trials=",count," errors=",errors)
    if id=="man":
        expect(count==360 and turned==345 and rejected==15 and chords==60,"跳接用例有遗漏")
        expect(flat_pairs==45 and extended+plain_tucks==255 and plain_tucks>0,"飞跃与保距前翻覆盖")
        print("AIR_PATH hz=%d pairs=%d turns=%d fallback=%d chords=%d extended=%d retained=%d flat=%d drift_mm=%.3f flat_mm=%.3f aim_mm=%.3f errors=%d"%[hz,count,turned,rejected,chords,extended,plain_tucks,flat_pairs,worst*1000.,flat_error*1000.,aim_error*1000.,errors])
