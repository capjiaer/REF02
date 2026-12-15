extends RefCounted
# Samples correspond to the baked SafetyVault, ClimbUp_2m and flip clips.
const VAULT_LIFT := [0.0,0.0,.02,.12,.26,.41,.58,.75,.91,1.0,1.0,1.0,1.0,1.0,.96,.86,.69,.49,.31,.16,.08,.03,0.0]

static func flight(t: float) -> float:
    return clampf((t*36.0-7.0)/19.0,0,1)

static func point(kind: StringName, start: Vector3, end: Vector3, top: float, t: float) -> Vector3:
    if kind == &"Grab": return start.lerp(end,smoothstep(0,.65,t))
    if kind == &"Mantle":
        var above := start.lerp(end, .16*smoothstep(.07,.49,t) + .84*smoothstep(.46,1.0,t))
        above.y = lerpf(start.y,end.y,.25*smoothstep(0,.47,t)+.75*smoothstep(.43,1.0,t))
        return above
    var phase := t*(VAULT_LIFT.size()-1)
    var i := clampi(floori(phase),0,VAULT_LIFT.size()-2)
    var lift := lerpf(VAULT_LIFT[i],VAULT_LIFT[i+1],phase-i)
    var pos := start.lerp(end,t)
    pos.y += (top-pos.y)*lift
    return pos

# Facing a wall is a local-space question. Reject the short sides of the
# training boxes while allowing a rotated wall or a raised deck.
static func face(hit: Dictionary, pos: Vector3, front: Vector3) -> bool:
    if hit.is_empty() or front.dot(hit.normal)>-.63: return false
    var body := hit.collider as StaticBody3D
    if not body or not body.has_meta("bounds"): return false
    if not body.is_in_group("climb") and not body.is_in_group("vault"): return false
    var normal: Vector3 = body.global_basis.inverse()*hit.normal
    if absf(normal.z)<.97 or (body.is_in_group("climb") and normal.z<.95): return false
    var bounds: Vector3 = body.get_meta("bounds")
    return absf(body.to_local(pos).x)<bounds.x*.5-.23
