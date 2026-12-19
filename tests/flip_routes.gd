extends "course_driver.gd"
## Measured office regressions. Also exercise template selection and both
## directions without relying on camera look during the contact window.
var attempted:=0
var successes:=0
var grips:=0
var falls:=0
var worst:=0.
var prefix:=""
var local_trials:=0
var turned:=0

func place(name:String,p:Vector3,axis:Vector3,back:bool,record:bool,run:bool=false):
    start(1,prefix+name,false)
    var face:Vector3=-axis if back else axis
    a.position=p
    a._facing=face
    a._yaw=atan2(-face.x,-face.z)
    a._model.rotation.y=a._yaw+PI
    hold(.23)
    expect(a.is_on_floor(),"起点没有支撑")
    seen.clear()
    if record and save:capture(label)
    if run:hold(.23,-1,true)

func attempt(name:String,p:Vector3,axis:Vector3,mode:String,top:float,record:=true,sprint:=false):
    var back:=mode=="e"
    var tag:=name+"_"+mode
    a.choices.set_one("front","scissor" if mode=="s" else "tuck")
    place(tag,p,axis,back,record,sprint)
    var origin:Vector3=a.position
    var first:=""
    var low:=INF
    var peak:=origin.y
    var error:=0.
    var note:=""
    var started:=false
    var max_velocity:=0.
    for i in range(hz*3):
        var old:Vector3=a.position
        tick((KEY_E if back else KEY_Q) if i==0 else 0,-1 if sprint and not started else 0,sprint and not started)
        if a._blocked>0. and not started:note=a.hint
        if a._action!=&"":
            if not started:first=a._action
            started=true
            var face:Vector3=a._axis
            var expect_at:Vector3=a._start+Basis(Vector3.UP,atan2(face.x,face.z))*a._trajectory(a._elapsed/a._duration)
            error=maxf(error,expect_at.distance_to(a.position))
            if name.begins_with("bar") and absf(a.position.z+1.)<.32:low=minf(low,a.position.y)
            peak=maxf(peak,a.position.y)
            max_velocity=maxf(max_velocity,a.position.distance_to(old)*hz)
        elif started or i>.20*hz:break
    var finish:Vector3=a.position
    hold(.19)
    var traveled:float=(a.position-origin).dot(axis)
    var go:=started and first.begins_with({"q":"ref_043","e":"ref_044","s":"ref_061"}[mode])
    var target:=clampf((-a.position.z-1.5)*.32,0.,1.60) if top<0. else top
    var actual:=absf(a.position.y-target)
    var correct:bool=go and a._action==&"" and a.is_on_floor() and actual<.03 and traveled>.40 and error<.025 and peak-origin.y>.26
    if name.begins_with("bar"):
        var height:=.55 if name=="bar55" else (.80 if name!="bar105" else 1.05)
        correct=correct and is_finite(low) and low>=height-.002 and finish.z< -1.32-a._capsule.radius
    attempted+=1
    if correct:successes+=1
    worst=maxf(worst,error)
    if not correct or "verbose" in OS.get_cmdline_user_args():
        print("FLIP_ROW ",id," ",label," ",first," from=",origin," end=",finish," dh=%.3f drift=%.3f speed=%.2f "%[actual,error,max_velocity],note)
    expect(correct,"翻越或落地失败 "+note)
    stop()

func catch_edge(name:String,p:Vector3,back:bool,climb:bool,record:=true):
    place(name,p,Vector3.BACK,back,record)
    var g=a.surfaces.grip
    var airborne:=false
    for i in range(2*hz):
        tick((KEY_E if back else KEY_Q) if i==0 else 0)
        airborne=airborne or (not a.is_on_floor() and not a.surfaces.active and a.position.y>.025)
        if g.holding:break
    var pos:Vector3=a.position
    var t:float=a._elapsed
    if recorder.stream:recorder.info.hold=[recorder.info.frames-1]
    hold(.4,-1)
    if recorder.stream:recorder.info.hold.append(recorder.info.frames)
    expect(airborne and g.holding and a._action==&"ref_064" and absf(a._elapsed-t)<.0001 and pos.distance_to(a.position)<.002 and a.hint.contains("F"),"未抓沿停留")
    expect((a._model.global_basis.z.normalized().dot(Vector3.BACK)>.985),"没有转向台沿")
    tick(KEY_F if climb else KEY_SPACE)
    hold(1.62)
    expect(not g.holding and not g.pending() and a.is_on_floor() and a._action==&"" and absf(a.position.y-(1.60 if climb else 0.))<.02,"按键退出抓沿失败")
    if climb:grips+=1
    else:falls+=1
    stop()

# Exercise the ordinary user path separately from exact starting poses.
# Turn the camera half a turn, back towards the wall, release S, then E.
func turned_grip():
    start(1,prefix+"turn",false)
    key(KEY_F7)
    hold(.18)
    for i in 12:
        a._rotate_view(Vector2(873./12.,0.))
        tick()
    hold(.105,1)
    hold(.30)
    key(KEY_E)
    tick(a._key)
    hold(1.55)
    expect(a.surfaces.grip.holding,"转镜头后倒步接 E 没有挂住")
    key(KEY_C)
    tick(a._key)
    hold(1.6)
    expect(not a.surfaces.active and a._action==&"" and a.is_on_floor() and
           absf(a.position.y)<.02 and a._pose==a.HEIGHT,"按 C 未松手回到地面站稳")
    turned+=1

func course():
    for mode in ["q","e","s"]:
        attempt("up",Vector3(7,.84,-4),Vector3.FORWARD,mode,-1.)
        attempt("down",Vector3(7,1.16,-5),Vector3.BACK,mode,-1.)
        attempt("cross",Vector3(7.60,1.61,-6.55),Vector3.RIGHT,mode,1.26)
        attempt("away",Vector3(7,.01,-10.5-a._capsule.radius-.014),Vector3.FORWARD,mode,0.)
        attempt("flush",Vector3(9.19,1.27,-8.5),Vector3.LEFT,mode,1.60)
        attempt("stair",Vector3(-16.43,.61,-10),Vector3.RIGHT,mode,1.20)
        attempt("first",Vector3(14.95+a._capsule.radius+.01,.012,-8.5),Vector3.LEFT,mode,.42)
        attempt("side",Vector3(12,.01,-6.5+a._capsule.radius+.01),Vector3.FORWARD,mode,.84)
        attempt("bar55",Vector3(-5.5,.01,-.68+a._capsule.radius+.01),Vector3.FORWARD,mode,0.)
        attempt("bar80",Vector3(-9.2,.01,.45),Vector3.FORWARD,mode,0.)
        if a.fit.height>=1.35:attempt("bar105",Vector3(-12.9,.01,.36),Vector3.FORWARD,mode,0.)
    # A stance spanning two walkable planes must carry its full first
    # step. The gap between the two tunnel posts clears the actual limbs.
    attempt("seam",Vector3(7,1.63,-6.45),Vector3.FORWARD,"q",1.60)
    attempt("posts",Vector3(7,.046,-.20),Vector3.BACK,"q",0.)
    attempt("barSprint",Vector3(-9.2,.01,1.7),Vector3.FORWARD,"q",0.,true,true)
    for b in [false,true]:
        catch_edge("climb_"+str(int(b)),Vector3(7,.01,-11.64),b,true)
        catch_edge("letgo_"+str(int(b)),Vector3(7,.01,-11.04),b,false)

func local_course(only_mid:bool):
    # The 90 cm beam is clearable in either direction. The 1.85 m wall
    # has a much narrower top. A short jump must not snap up to it.
    scene.switch_course()
    a.choices.apply({})
    for h in a.fit.sizing.heights:
        if only_mid and h!=1.65:continue
        start(0,"local_fit",false)
        a.fit.apply(a,h)
        for lane in [2,3]:
            for back in [false,true]:
                start(lane,"local_%d_%d_%d"%[roundi(h*100.),lane,int(back)],false)
                a.position.z=-1.04 if lane==2 else -.80
                if back:
                    a._yaw=PI
                    a._model.rotation.y=0.
                    a._facing=Vector3.BACK
                hold(.13)
                tick(KEY_E if back else KEY_Q)
                var first:StringName=a._action
                var latched:=false
                var jumped:=false
                for i in 3*hz:
                    if a.surfaces.grip.holding:
                        latched=true
                        tick(KEY_F)
                        break
                    tick()
                    jumped=jumped or a.position.y>.25
                    if i>hz*.50 and a._action==&"" and a.is_on_floor() and a._takeoff<=0.:break
                hold(1.8)
                expect(a._action==&"" and a.is_on_floor() and jumped,"本地训练场未起跳或未落稳")
                if lane==2:
                    expect(first==(&"backflip" if back else &"frontflip") and not latched and a.position.z< -2.7 and absf(a.position.y)<.01,"本地低栏")
                elif h>1.2:
                    expect(latched and absf(a.position.y-1.85)<.02,"窄墙未抓沿登顶")
                else:
                    expect(not latched and absf(a.position.y)<.01 and a.position.z> -1.9,"够不到的窄墙")
                local_trials+=1
    a.choices.company()
    scene.switch_course()

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    var args:=OS.get_cmdline_user_args()
    if "one" in args and id!="dragonkin":return
    for h in a.fit.sizing.heights:
        if "mid" in args and h!=1.65:continue
        prefix="f%d_"%roundi(h*100.)
        start(1,prefix+"fit",false)
        expect(a.fit.set_at_rest(a,h),"身高不能切换")
        course()
        turned_grip()
        print("FLIP_HEIGHT ",id," ",prefix," count=",attempted," errors=",errors)
    local_course("mid" in args)
    if id=="man" or "one" in args:
        print("FLIP_TERRAIN hz=%d attempts=%d correct=%d grabs=%d releases=%d turned=%d local=%d drift=%.4f errors=%d"%[hz,attempted,successes,grips,falls,turned,local_trials,worst,errors])
