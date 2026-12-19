extends RefCounted
## Frame zero is the command, after the approach. No terrain or verdict
## logic here. Keep the exercise timings separate from F4's demonstration.
const Routes=preload("terrain_actions.gd")
const RUN_UP:=["run","brake","turn_back","run_link"]
const DEFAULT_RUNUP_MS:=500
const LINK_SECONDS:=.14
const GRAB_SECONDS:=.28

var move:String
var mode:String
var keycode:int
var x:int
var sprint:bool
var running_entry:bool
var staying:bool
var lead:int
var window:int
var _link_frame:int
var _grab_frame:int
var _follow_sent:=false

func _init(name:String,hz:int,runup_ms:=DEFAULT_RUNUP_MS):
    move=name
    var spec:Array=Routes.COMMANDS[name]
    keycode=spec[1]
    x=spec[2]
    mode=spec[3]
    sprint=mode in ["run","sprint","run_link","turn_back"]
    running_entry=mode in RUN_UP
    staying=move in Routes.FEET
    lead=roundi(.001*runup_ms*hz) if running_entry else 0
    var seconds:=1.4 if staying else 5.6
    if move=="idle":seconds=.68
    if move=="brake":seconds=.82
    window=ceili(hz*seconds)
    _link_frame=roundi(LINK_SECONDS*hz)
    _grab_frame=roundi(GRAB_SECONDS*hz)

func prepare(driver) -> bool:
    driver.seen.clear()
    for frame in lead:driver.tick(0,-1,true)
    if mode not in ["low","prone"]:return true
    driver.tick(KEY_C if mode=="low" else KEY_Z)
    driver.hold(.78 if mode=="low" else 1.4)
    # Different source clips have different lengths.
    for j in driver.hz:
        if driver.a._action==&"":break
        driver.tick()
    return driver.a._pose==(driver.a.DUCK if mode=="low" else driver.a.PRONE)

func _press(actor,frame:int) -> int:
    if frame==0:return keycode
    if mode in ["link","run_link"] and frame==_link_frame:
        return KEY_Q if move.ends_with("_q") else KEY_E
    if mode=="roll_link" and not _follow_sent and actor.roll_link.window.y>0. and actor._elapsed>=actor.roll_link.window.x:
        _follow_sent=true
        return KEY_V
    if mode=="grab_jump" and frame==_grab_frame:return KEY_F
    return 0

func step(driver,frame:int) -> int:
    var code:=_press(driver.a,frame)
    var stamp:float=frame*driver.dt
    var walk:=mode in ["walk","jog","sprint"] or (mode in ["run","run_link"] and (frame==0 or (keycode==KEY_SPACE and stamp<.80)))
    var z:=1 if mode in ["reverse","turn_back"] else (-1 if walk else 0)
    driver.tick(code,z,(sprint and z!=0) or mode=="shift",x if staying or frame==0 else 0,
        mode=="grab_jump" and stamp>=GRAB_SECONDS,mode=="jog")
    return code
