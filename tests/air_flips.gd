extends "office.gd"
## Same launch with and without an airborne pose. Record the whole capsule
## path including the touchdown tick. A successful clip alone is insufficient.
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
    var distance:=0.
    for i in mini(path.size(),base.size()):
        distance=maxf(distance,path[i].distance_to(base[i]))
    var same:=base.size()==path.size() and distance<.003
    var ok:=linked==should_turn and inverted==should_turn
    if not ok or not same:
        print("LINK_DIFF ",id," ",label," frames=",base.size(),"/",path.size()," m=",distance," end=",base[-1]," turn=",linked," inverted=",inverted," ",notice)
    expect(same,"接翻改变了起跳轨迹或落地帧")
    expect(ok,"未按预期完成翻转或安全回退 "+notice)
    worst=maxf(worst,distance)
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
            pair(kind,base,KEY_Q,.05,not high,kind in ["bar","close","side"] and not high)
            if kind in ["top","close","tread","ramp","last","open"]:
                pair(kind,base,KEY_Q,.15,true,kind in ["top","ramp","tread"])
            if kind in ["open","close","ramp"]:
                pair(kind,base,KEY_E,.05,true,kind=="close")
            if kind in ["open","close"]:
                for turn in [KEY_Q,KEY_E]:
                    pair(kind,base,turn,0.,true)
                    chords+=1
            if kind=="close":
                pair(kind,base,KEY_Q,.42,false)
        print("AIR_HEIGHT ",id," ",prefix," trials=",count," errors=",errors)
    if id=="man":
        expect(count==345 and turned==327 and rejected==18 and chords==60,"跳接用例有遗漏")
        print("AIR_PATH hz=%d pairs=%d turns=%d fallback=%d chords=%d drift_mm=%.3f errors=%d"%[hz,count,turned,rejected,chords,worst*1000.,errors])
