extends Resource
# This is an allowlist of voluntary action changes. Locomotion direction,
# gravity, forced falls and collision recovery are outside this table.
# One-based source frames. Each row is [first, preferred, last, destination
# frame, blend frames, support side]. A route can override the generic blend.
@export var windows: Dictionary
@export var air_flips: Dictionary = {}
@export var fps := 30.0
@export var input_expiry := .19
@export var groups: Dictionary
@export var entries: Dictionary
@export var finishes: Dictionary
@export var air_grab_buffer := .18
@export var max_shortening := .15
@export var max_drop := 4.5
@export var roll_drop := 1.85

func accept(source: StringName, target: StringName, speed: float) -> bool:
    if not entries.has(target): return false
    var rule: Dictionary = entries[target]
    var family: StringName = groups.get(source,source)
    var limit:float=rule.get("max_speed",99.)
    if family!=&"Air":limit=rule.get("ground_max_speed",limit)
    return family in rule.from and speed>=rule.get("min_speed",0.0) and speed<=limit

func can_chain(source: StringName,target: StringName,phase: float,remaining_seconds: float) -> bool:
    if not finishes.has(source): return false
    var rule: Dictionary = finishes[source]
    return target in rule.to and phase>=rule.after and remaining_seconds<=rule.buffer

func carry(source: StringName) -> float:
    return float(finishes.get(source,{}).get("carry",0.0))

func window(source: StringName,destination: StringName,seconds: float,frame_count: int,loop: bool) -> Dictionary:
    var pairs: Array=windows.get(str(source)+">"+str(destination),[])
    if pairs.is_empty(): return {}
    var frame := clampi(floori(seconds*fps+.001)+1,1,frame_count)
    var best: Array=[]
    var smallest := 999.0
    for row in pairs:
        if frame<row[0] or frame>row[2]: continue
        var diff := absf(float(frame)-row[1])
        if diff<smallest:
            best=row
            smallest=diff
    if best.is_empty(): return {"wait":loop,"frame":frame}
    return {"wait":false,"frame":frame,"prefer":best[1],"entry":best[3],"blend":best[4]/fps,"support":best[5],"mirror":best[6] if best.size()>6 else false}
