extends RefCounted
## Course navigation only. No request, pose or animation changes.
const Office=preload("res://library/office_course.gd")

static func destination(a:CharacterBody3D,code:int,shift:bool) -> int:
    if a.mountain:
        if shift and code==KEY_BRACKETRIGHT:return a.mountain.edge_station
        if shift and code in a.mountain.shifted:return a.mountain.shifted[code]
        if code in a.mountain.KEYS:return a.mountain.KEYS[code]
    elif a.office:
        if shift and code in Office.SHIFT_KEYS:return Office.SHIFT_KEYS[code]
        if code in Office.KEYS:return Office.KEYS[code]
    if code==KEY_R:return 0
    if code==KEY_0 and a.office:return a.station
    if code>=KEY_1 and code<=KEY_9:return code-KEY_0
    return -1

static func place(a:CharacterBody3D,lane:int) -> void:
    # R 留出冲刺、起跳和落地空间，数字键仍直接到各障碍的起点。
    a.global_position = Vector3((lane-2)*4.0,0.0,4.0) if lane in [1,2,3] else Vector3(0.0,0.0,8.0)
    if not a.office and lane in a.practice.START:
        a.global_position=a.practice.START[lane]
    if a.mountain:
        a.station=clampi(lane,1,a.mountain.starts.size())
        a.global_position=a.mountain.spawn(a.station)
    elif a.office:
        a.station=clampi(lane,1,Office.ORIGINS.size())
        a.global_position=Office.ORIGINS[a.station-1]
    elif lane in [4,5]:
        for panel in a._panels:
            var box: AABB=a._panels[panel]
            if (lane==4 and panel.is_in_group(&"tunnel") and box.size.x>1.) or (lane==5 and panel.is_in_group(&"wall")):
                a.global_position=Vector3(box.get_center().x,box.end.y+.001,box.position.z+.275)
                break

static func yaw(a:CharacterBody3D) -> float:
    if a.mountain:return a.mountain.starts[a.station-1].y
    return Office.angle(a.station) if a.office else 0.

static func outside(a:CharacterBody3D) -> bool:
    if a.global_position.y< -3.:return true
    if a.mountain:return maxf(absf(a.position.x),absf(a.position.z))>a.mountain.BOUNDS
    return Vector2(a.position.x,a.position.z).length()>21.4
