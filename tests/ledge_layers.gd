extends "course_driver.gd"
## On the lip the center ray can see the hillside below the deck. Its
## clearance is not a stance measurement. Check contact on both layers.
const Command=preload("terrain_input.gd")
const SIZES:=[0,120,135,150,165,180]
var hill_frames:=0
var profiles:=0
var worst:=0.

func _stand(phase:String):
    var f=a.footing
    var gap:Vector2=f.gap
    var high:=maxf(absf(gap.x),absf(gap.y))
    worst=maxf(worst,high)
    expect(a.is_on_floor() and f.rim.active and f.contact==Vector2.ONE,phase+"台面双脚承重")
    expect(high<.012 and minf(gap.x,gap.y)>-.003,phase+"脚底间隙异常")
    for leg in 2:
        expect(absf(f.supports[leg].y-a.mountain.shelf_top)<.008,phase+"支撑点不在台面")

func _trial(cm:int):
    start(10,"fit",false)
    hold(.18)
    expect(a.fit.set_at_rest(a,cm*.01),"身高")
    start(a.mountain.edge_station,"ledge_air_%d"%cm,false)
    hold(.42)
    _stand("起跳前")
    var cmd:=Command.new("air_q",hz)
    cmd.prepare(self)
    var left_floor:=false
    var follow:=false
    for i in ceili(1.55*hz):
        var code:=cmd.step(self,i)
        follow=follow or code==KEY_Q
        left_floor=left_floor or not a.is_on_floor()
        var f=a.footing
        if f.rim.active:continue
        var lower:=false
        for leg in 2:
            if not is_finite(f.gap[leg]):continue
            var p:Vector3=f.supports[leg]
            if p.y>=a.mountain.shelf_top-a.safe_margin:continue
            expect(absf(p.y-a.mountain.level(p.x,p.z))<.001,"下层采样点不在山坡")
            expect(not a.is_on_floor() and f.contact[leg]==0.,"把腾空时的山坡距离当成了支撑")
            lower=true
        if lower:hill_frames+=1
    expect(follow and left_floor,"没有跳起并请求空中接翻")
    _stand("落稳后")
    profiles+=1

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    a.choices.company()
    for body in 3:
        if body:scene.choose(body)
        id=scene.body.get_meta("profile")
        var previous:=hill_frames
        for cm in SIZES:
            await physics_frame
            _trial(cm)
        expect(hill_frames>previous,"未触发下层地形探测")
        a.fit.apply(a,0.)
    print("LEDGE_LAYERS hz=",hz," profiles=",profiles," hill_frames=",hill_frames,
        " stand_mm=",snappedf(1000.*worst,.001)," errors=",errors)
    quit(int(errors>0))
