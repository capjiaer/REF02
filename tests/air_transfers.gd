extends SceneTree
## Jump and press F early, at mid-flight or late. Every body/height uses
## the same six actual court stations and standing / running inputs.
const DELAYS_CS:=[14,19,26,35,42,50]
const TOPS:={3:3.68,11:1.60,12:.84,14:1.20,16:1.42,17:.87}
# Slightly above the combined launch speed of the tallest sprinting body.
const SPEED_LIMIT:=8.4
var a
var profile:String
var dt:=0.
var hz:=60
var count:=0
var errors:=0
var caught:=0
var landed_first:=0
var peak:=0.
var context:=""

func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    for raw in args:
        if raw.is_valid_int():hz=int(raw)
    if not hz in [30,60,120] or "--office" not in args:
        push_error("Expected -- 30, 60 or 120 and --office")
        quit(2)
        return
    dt=1./hz
    Engine.physics_ticks_per_second=hz
    run.call_deferred()

func check(ok:bool,reason:String):
    if ok:return
    if errors<10:push_error(context+" "+reason)
    errors+=1

func tick(button:=0,drive:=false):
    a._key=button
    a._drive(dt,0,-int(drive),drive)

func reset(lane:int):
    a.reset_player(lane)
    for i in roundi(hz*.08):tick()

func attempt(lane:int,cs:int,drive:bool):
    count+=1
    reset(lane)
    context="%s %.0f cm / %d Hz / %d / F +%d ms / sprint=%s"%[
        profile,a.fit.height*100.,hz,lane,cs*10,drive]
    if lane==3:
        # Approach the wall and wait for the brake before jumping.
        for n in roundi(.84*hz):tick(0,true)
    var ground:float=a.position.y
    tick(KEY_SPACE,drive)
    var jumped:=false
    for n in range(1,roundi(cs*hz*.01)):
        tick(0,drive)
        if not a.is_on_floor() and a.position.y>ground+.01:jumped=true
    # A low enough surface can be reached with Space alone before the
    # late F. Require a real airborne interval AND the exact target then.
    var already_up:bool=jumped and lane!=3 and a.is_on_floor() and absf(a.position.y-TOPS[lane])<.025
    if already_up:landed_first+=1
    check(jumped and (already_up or (not a.is_on_floor() and a.position.y>ground+.01)),"抓取之前未离地或已落错台面")
    var entered:=false
    var speed:=0.
    for i in roundi(2.3*hz):
        var before:Vector3=a.position
        tick(KEY_F if i==0 else 0,i==0 and drive)
        if a.practice.active:
            check(lane==3,"抓到了无关的攀爬墙")
            caught+=1
            return
        if a.surfaces.active:entered=true
        if entered:speed=maxf(speed,a.position.distance_to(before)/dt)
        if i>0 and not a.surfaces.active and a.is_on_floor():break
    peak=maxf(peak,speed)
    check(lane!=3 and (already_up or entered) and a.is_on_floor() and absf(a.position.y-TOPS[lane])<.025,
        "未抓住或未登顶 "+str(a.position))
    check(speed<SPEED_LIMIT,"登台时前窜 %.2f m/s"%speed)

func run():
    var lab=load("res://main.tscn").instantiate()
    root.add_child(lab)
    a=lab.get_node("Runner")
    a.set_physics_process(false)
    await physics_frame
    await physics_frame
    for j in 3:
        if j:lab.choose(j)
        profile=lab.body.get_meta("profile")
        a.choices.company()
        for h in a.fit.sizing.heights:
            reset(1)
            if not a.fit.set_at_rest(a,h):
                check(false,"无法设置身高")
                continue
            for lane in TOPS:
                for cs in DELAYS_CS:
                    for drive in [false,true]:attempt(lane,cs,drive)
    check(count==1080 and caught==180,"抓墙和登顶组合有遗漏")
    print("AIR_TRANSFER hz=%d total=%d caught=%d landed_first=%d peak=%.3fm/s errors=%d"%[hz,count,caught,landed_first,peak,errors])
    if not errors:print("AIR_TRANSFER_OK")
    quit(int(errors>0))
