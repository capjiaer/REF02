extends "course_driver.gd"
## Every registered take must actually reach the player. Let the current
## stride produce the requested leading foot, never select a mirror by hand.
const MODES:={
    "frontflip":{"choice":"front","key":KEY_Q,"middle":"turn_front","variants":["tuck","scissor","local"]},
    "backflip":{"choice":"back","key":KEY_E,"middle":"turn_back","variants":["company","local"]},
    "sideflip":{"choice":"side","key":KEY_X,"middle":"turn_side","variants":["company","local"]},
    "jump":{"choice":"jump","key":KEY_SPACE,"middle":"flight","variants":["company","local"]},
}
const RUNS:=["company","parkour","regular"]
const LINKS:=["company","instant","direct"]
var observed:={}
var moves:=0
var refusals:=0

func source_ok(kind:String,version:String,clip:String,pace:String) -> bool:
    match kind:
        "frontflip":
            if version=="local":return clip.ends_with("frontflip")
            return clip.begins_with("ref_043" if version=="tuck" else "ref_061")
        "backflip":return clip.begins_with("ref_044") if version=="company" else clip.ends_with("backflip")
        "sideflip":return clip in ["ref_058","ref_059"] if version=="company" else "sideflip" in clip
        "jump":
            if pace!="stand":return clip.begins_with(pace+"_jump_")
            return clip in ["ref_017","ref_018","ref_019"] if version=="company" else clip.begins_with("jump_")
    return false

func trial(kind:String,version:String,links:String,pace:String,run:String,left:bool,blocked:=false):
    var spec:Dictionary=MODES[kind]
    a.choices.company()
    a.choices.set_one(spec.choice,version)
    a.choices.set_one("run",run)
    a.choices.set_one("links",links)
    a.footwork.enabled=false
    start(1,"%s/%s/%s/%s/%s/left=%s/off=%s"%[kind,version,links,pace,run,left,blocked],false)
    var sprint:=pace=="run"
    var z:=0 if pace=="stand" else -1
    var x:=(-1 if left else 1) if kind=="sideflip" else 0
    hold(.17)
    if z:
        # The local right flip travels 5.2 m. Run past the low tunnel's
        # entrance before testing its source on clear ground.
        hold(.93 if sprint else .68,z,sprint)
        for i in hz:
            if a._left_leads()==left:break
            tick(0,z,sprint)
        expect(a._left_leads()==left,"脚步未交替")
    if sprint:
        var gait:=String(a._anim.current_animation)
        expect(gait==String(a.choices.sprint()),"未播选定奔跑 "+gait)
        observed[gait]=true
    if blocked:expect(a.choices.cells.set_enabled(spec.middle,kind,false),"该用途无法关闭")
    var reason:=""
    var played:=false
    var seen_now:={}
    var settle:=0
    var start_height:float=a.global_position.y
    var peak:=0.
    var keep:=roundi(hz*.17)
    for i in roundi(hz*(1.08 if blocked else 2.3)):
        tick(spec.key if i==0 else 0,z if i<keep else 0,sprint and i<keep,x if i==0 else 0)
        if blocked:
            a.recent.record(a,dt)
            if a._blocked>0:reason=a._obstruction
        var clip:=String(a._anim.current_animation)
        var segment:Dictionary=a.choices.cells.at(clip,a._anim.current_animation_position if clip else 0.)
        if segment.get("action","")==kind:
            if not seen_now.has(clip):
                expect(not blocked and source_ok(kind,version,clip,pace),"片段不符 "+clip)
                if kind=="sideflip":
                    expect((clip==&"ref_058" or clip.ends_with("_left"))==left,"侧翻片段方向不符 "+clip)
                seen_now[clip]=true
                if not blocked:observed[clip]=true
            if segment.cell==spec.middle:played=true
        peak=maxf(peak,a.global_position.y-start_height)
        if played and not blocked and a.is_on_floor() and a._action==&"" and a._landing<=0.:
            settle+=1
            if settle>=3:break
        else:settle=0
    expect(a.is_on_floor() and a._action==&"","未落稳")
    if blocked:
        expect(not played and peak<.08 and "未启用" in reason,"禁用未生效 "+reason)
        if kind!="jump":
            var info:Dictionary=scene.feedback.describe(scene)
            var last:Dictionary=info.get("last_flip",{})
            expect("未启用" in last.get("result","") and last.get("clip","")!="","K 未记录起翻被拒")
            expect(info.movement.cell.clip==info.clip,"K 的单元与片段不一致")
        refusals+=1
    else:
        expect(played and peak>.1,"缺少腾空片段 "+str(seen_now.keys()))
        moves+=1

func real_course():
    observed.clear()
    moves=0
    refusals=0
    var index:=0
    for kind in MODES:
        for version in MODES[kind].variants:
            for link in LINKS:
                trial(kind,version,link,"stand","company",false)
                if kind=="sideflip":trial(kind,version,link,"stand","company",true)
                for run in RUNS:
                    for left in [false,true]:trial(kind,version,link,"run",run,left)
                trial(kind,version,link,"run",RUNS[(index+LINKS.find(link))%RUNS.size()],false,true)
            index+=1
    # Walking exposes both standing flip mirrors and both walk-jump leads.
    for left in [false,true]:
        trial("jump","local","direct","walk","company",left)
        for style in ["tuck","scissor"]:trial("frontflip",style,"direct","walk","company",left)
    a.choices.company()
    var missing:=[]
    for clip in a.choices.cells.ranges:
        if a.choices.cells.ranges[clip][0].action and not observed.has(clip):missing.append(clip)
    expect(missing.is_empty(),"片源未实播 "+str(missing))
    print("CELL_SOURCES ",id," hz=",hz," clips=",observed.size()," moves=",moves," denied=",refusals," errors=",errors)
    print("CELL_CLIPS ",id," ",JSON.stringify(observed.keys()))
