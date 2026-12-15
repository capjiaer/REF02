extends RefCounted
## The inspector and the live capsule must sample the same baked roots.
static func sample(points: PackedVector3Array, t: float) -> Vector3:
    if points.size() < 2:
        return Vector3.ZERO
    var cursor := clampf(t,0.0,1.0) * (points.size()-1)
    var index := mini(floori(cursor),points.size()-2)
    return points[index].lerp(points[index+1],cursor-index)
