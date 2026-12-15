extends Resource
# The five listed sizes are test presets. Measurements are continuous.
@export var heights: Array = [1.20,1.35,1.50,1.65,1.80]
@export var reach_ratios: Array = [.9,1.0,1.1]
@export var reference_height := 1.68
@export var contacts: Dictionary
@export var variants_by_build: Dictionary
@export var cartwheel_roots: Array
@export var aerial_roots: Array

func sample(values: Array, phase: float) -> float:
    var f := clampf(phase,0,1)*(values.size()-1)
    var i := mini(floori(f),values.size()-2)
    return lerpf(values[i],values[i+1],f-i)

func hand_weight(intent: StringName, side: int, phase: float) -> float:
    if not contacts.has(intent): return 0
    var ramp: Array = contacts[intent][side]
    if ramp.is_empty():return 0
    return smoothstep(ramp[0],ramp[1],phase)*(1.0-smoothstep(ramp[2],ramp[3],phase))

func selection(build: String, intent: StringName) -> StringName:
    return variants_by_build.get(build,{}).get(intent,intent)
