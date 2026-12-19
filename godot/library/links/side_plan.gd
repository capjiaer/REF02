extends RefCounted
## One X request. No actor, physics calls or animation state. A geometry
## check supplies one answer at a time. Stop at the first usable route.
const Side=preload("res://library/side_flip.gd")
const LONG:={"arc":"extended","reference":true,"stationary":false}
const SOURCE:={"arc":"source","reference":false,"stationary":false}
const HOLD_LONG:={"arc":"hold_extended","reference":true,"stationary":true}
const HOLD_SOURCE:={"arc":"hold_source","reference":false,"stationary":true}
const DEFAULT_REASON:="侧翻落点过窄或落差过大"
const PLANT_FRAMES:=14

var _options:Array
var rejected:Array[Dictionary]=[]
var selected:Dictionary={}
var reason:=""

static func take(side:int,setting:String,running:bool,keep_facing:bool,available:bool) -> StringName:
    var company:=setting=="company" or (setting=="auto" and keep_facing and not running and available)
    var pair:=Side.COMPANY if company else (Side.RUN if running else Side.STAND)
    return pair[Side.index(side)]

static func lead(clip:StringName,quick:bool,speed:float) -> int:
    if not quick or clip not in Side.COMPANY:return 0
    return 9 if speed>.6 else 11

func _init(reference:bool,precise:bool):
    _options=[LONG,SOURCE] if reference else [SOURCE]
    # A stationary retry needs measured per-frame clearance.
    if precise:
        if reference:_options.append(HOLD_LONG)
        _options.append(HOLD_SOURCE)

func pending() -> bool:
    return selected.is_empty() and rejected.size()<_options.size()

func current() -> Dictionary:
    return _options[rejected.size()]

func retry_entry(push:float,hz:float) -> float:
    # The original Parkour approach cannot translate a stationary root.
    if current().stationary and not _options[0].reference:
        return maxf(0.,push-PLANT_FRAMES/hz)
    return 0.

func observe(solution:String,cause:String) -> void:
    assert(pending())
    var option:=current()
    if not solution.is_empty():
        selected={"arc":option.arc,"via":solution}
        reason=""
        return
    rejected.append({"arc":option.arc,"reason":cause if cause!="" else "落点过窄或落差过大"})
    if not cause.is_empty():reason=cause
    if not pending() and reason.is_empty():reason=DEFAULT_REASON
