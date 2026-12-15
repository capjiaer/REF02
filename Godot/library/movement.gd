extends RefCounted
# Distances in metres per second at the native pace. Match animation playback
# to measured planar speed, not the requested velocity against a wall.
const GAITS := [
    [&"Walk", &"Back", &"StepLeft", &"StepRight", &"WalkLeft", &"WalkRight", &"BackLeft", &"BackRight"],
    [&"CrouchWalk", &"CrouchBack", &"CrouchLeft", &"CrouchRight"],
    [&"Crawl", &"CrawlBack", &"CrawlLeft", &"CrawlRight"],
    [&"Climb",&"Descend"],
    [&"TraverseLeft",&"TraverseRight"],
    [&"Run"]
]
const NATIVE := {
    &"Walk":.965, &"Back":1.00, &"StepLeft":.65, &"StepRight":.58,
    &"WalkLeft":1.02, &"WalkRight":1.02, &"BackLeft":1.32, &"BackRight":1.32,
    &"CrouchWalk":.717, &"CrouchBack":.717, &"CrouchLeft":.478, &"CrouchRight":.478,
    &"Crawl":.574, &"CrawlBack":.497, &"CrawlLeft":.377, &"CrawlRight":.34,
    &"Climb":.834, &"Descend":.834, &"TraverseLeft":.95, &"TraverseRight":.95
}

static func same_gait(a: StringName,b: StringName) -> bool:
    for group in GAITS:
        if a in group: return b in group
    return false

static func direction_clip(stick: Vector2, posture: int) -> StringName:
    var group: Array = GAITS[posture]
    if posture == 0 and absf(stick.x)>.38 and absf(stick.y)>.38:
        return group[(4 if stick.y<0 else 6) + (0 if stick.x<0 else 1)]
    if absf(stick.x)>absf(stick.y): return group[2 if stick.x<0 else 3]
    return group[0 if stick.y<=0 else 1]

static func rate(key: StringName, actual: float) -> float:
    if key==&"Run":return clampf(actual/5.4,.58,2.05)
    if key==&"Jog":return clampf(actual/2.9625,.72,1.66)
    return clampf(actual/float(NATIVE.get(key,1.0)),.56,1.75)
