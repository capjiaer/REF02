extends Resource
# Defaults travel with the game, per-user overrides never change shared clips.
@export var defaults: Dictionary
@export var variants: Dictionary
var changes: Dictionary = {}
var choice := 0
var transient := false
const PRESETS=preload("res://library/base/height_presets.tres")
var baseline: Dictionary=PRESETS.at_height(1.68)

func base_value(key: StringName,property: String,fallback: float=1.0) -> float:
    var bank: Dictionary=defaults.get(key,{})
    var library_value: float=bank.get(property,fallback)
    if property in ["max_wall","step_height"] and bank.has(property):
        # Metres for this body, before the user-specific override.
        var reach:float=bank.get("reach_adjust",0.)*(dimensions.y-1.)*dimensions.x/1.68
        return minf(library_value,dimensions.x*bank.body_ratio+reach)
    if property=="rate":return baseline.rates.get(key,library_value)
    if property=="speed":return baseline.speeds.get(key,library_value)
    return library_value

func base_asset(key: StringName, fallback: StringName) -> StringName:
    return baseline.bindings.get(key,fallback)

var slot := ""
var actor_key := ""
var dimensions := Vector2(1.68,1.0)
var memory := {}

func path() -> String:
    return "user://motion_"+slot+".cfg"

func body_path(key: String) -> String:
    return "user://body_"+key.validate_filename()+".cfg"

func saved_body(key: String,default_height: float) -> Vector2:
    var fallback := Vector2(default_height,1.0)
    if transient:return fallback
    var cfg:=ConfigFile.new()
    if cfg.load(body_path(key))!=OK:return fallback
    var v=cfg.get_value("body","dimensions",fallback)
    if typeof(v)!=TYPE_VECTOR2 or not v.is_finite():return fallback
    if v.x<1.199 or v.x>1.801 or v.y<.899 or v.y>1.101:return fallback
    return v

func select_preset(key: String,h: float,arm: float) -> void:
    var next := "%s_%d_%d" % [key.validate_filename(),roundi(h*1000),roundi(arm*100)]
    if next == slot:return
    if slot!="":memory[slot]=[choice,changes.duplicate(true)]
    actor_key=key
    dimensions=Vector2(h,arm)
    slot=next
    baseline=PRESETS.at_height(h)
    choice=baseline.front_form
    changes={}
    if memory.has(slot):
        choice=memory[slot][0]
        changes=memory[slot][1].duplicate(true)
    else:read_settings()

func get_value(key: StringName, property: String, fallback: float = 1.0) -> float:
    var base: float=base_value(key,property,fallback)
    return float(changes.get(key,{}).get(property,base))

func seconds(key: StringName, fallback: float=1.0) -> float:
    return get_value(key,"duration",fallback)/get_value(key,"rate",1.0)

func variant(key: StringName) -> StringName:
    if key==&"FrontFlip": return variants[key][choice]
    return key

func put(key: StringName, property: String, value: float) -> void:
    if not defaults.has(key) or not defaults[key].has(property) or not is_finite(value): return
    if not changes.has(key): changes[key]={}
    var limits := bounds(key,property)
    changes[key][property]=clampf(value,limits.x,limits.y)

func bounds(key: StringName,property: String) -> Vector3:
    match property:
        "step_height":return Vector3(.04,minf(.52,.42*dimensions.x),.005)
        "max_wall":
            var normal:=base_value(key,property)
            return Vector3(.12,floorf(100.*normal*1.15)*.01,.005)
        "speed":
            if key==&"Run": return Vector3(3.4,7.6,.1)
            if key==&"Jog": return Vector3(2.2,4.1,.05)
            var s: float = defaults[key].speed
            return Vector3(s*.6,s*1.5,.05)
        "distance":
            if key in [&"FrontFlip",&"FrontFlipB",&"BackFlip"]: return Vector3(.3,4.4,.05)
            var d: float = defaults[key].distance
            return Vector3(d*.84,d*1.16,.01)
        "duration":
            var t: float = defaults[key].duration
            return Vector3(t*.78,t*1.32,.01)
        "retention": return Vector3(.5,1.05,.01)
        "blend": return Vector3(0,.28,.01)
        "height": return Vector3(.80,1.28,.02) if key not in [&"AerialLeft",&"AerialRight"] else Vector3(.34,.60,.01)
        "rate": return Vector3(.50,1.75,.05)
    return Vector3(0,1,.01)

func read_settings() -> void:
    if transient: return
    var cfg := ConfigFile.new()
    if cfg.load(path())!=OK: return
    choice=clampi(int(cfg.get_value("Parkour","front_form",0)),0,1)
    for label in cfg.get_sections():
        if not defaults.has(label): continue
        for field in cfg.get_section_keys(label):
            if field not in ["takeoff","touchdown","body_ratio","reach_adjust"]:
                var v = cfg.get_value(label,field)
                if typeof(v)==TYPE_INT or typeof(v)==TYPE_FLOAT: put(label,field,float(v))

func save_settings() -> Error:
    if transient: return OK
    var cfg := ConfigFile.new()
    cfg.set_value("Parkour","front_form",choice)
    for key in changes:
        for field in changes[key]: cfg.set_value(key,field,changes[key][field])
    var err:=cfg.save(path())
    if err!=OK:return err
    var body:=ConfigFile.new()
    body.set_value("body","dimensions",dimensions)
    return body.save(body_path(actor_key))
