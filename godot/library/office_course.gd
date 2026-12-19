extends "res://library/courtyard.gd"
## From REF02 0809743. Keep the original solids, heights and practice positions.
## Bind them to the shared controller without copying its player or HUD.
const SUMMIT:=18
const STAIR_SIDE:=19
const GREEN_CORNER:=20
const WALL_FACE:=21
const RAMP_SIDE:=22
const CLIMB_START:=23
const GAP_FLUSH:=24
const GAP_MIDDLE:=25
const WALL_WEST:=26
const WALL_EAST:=27
const SIDE_DECK:=28
const SIDE_NEAR:=29
const FALL_WALL:=30
const FALL_LEDGE:=31
const SIDE_INCLINE:=32
const SIDE_UPHILL:=33
const SIDE_WALL:=34
const SHIFT_KEYS:={KEY_F6:STAIR_SIDE,KEY_F7:WALL_FACE,KEY_F8:GREEN_CORNER,
    KEY_F9:RAMP_SIDE,KEY_F10:SUMMIT,KEY_F11:CLIMB_START,
    KEY_BRACKETLEFT:GAP_FLUSH,KEY_BRACKETRIGHT:GAP_MIDDLE,
    KEY_4:SIDE_DECK,KEY_5:SIDE_NEAR,KEY_6:FALL_WALL,KEY_7:FALL_LEDGE,
    KEY_8:SIDE_INCLINE,KEY_9:SIDE_UPHILL,KEY_0:SIDE_WALL}
const ORIGINS:=[
    Vector3(0,.015,6.5),Vector3(-9.2,.015,1.7),Vector3(-6,.015,-5.55),
    Vector3(5,.015,8),Vector3(9.5,.015,8),Vector3(7,.015,.7),
    Vector3(-10.46,.015,11.55),Vector3(-12.54,.015,11.55),Vector3(-6,3.689,-8.91),
    Vector3(16.55,.015,-8.50),Vector3(7,.015,-11.64),Vector3(12,.015,-5.36),
    Vector3(15.40,.015,-8.50),Vector3(-16.56,.615,-10),Vector3(-11.84,.015,-7.80),
    Vector3(2.52,.015,4.5),Vector3(11.98,.015,4.5),
    Vector3(-10.38,3.015,-10.),Vector3(15.2913,.015,-7.6153),Vector3(7.88088,.015,2.6936),
    Vector3(-2.08466,.015,-9.23465),Vector3(4.6875,.015,-4.64),Vector3(-6.,.015,-7.52),
    Vector3(7.500049,.015,4.428676),Vector3(7.266400,.015,4.858994),
    Vector3(-6.622,.015,-7.694),Vector3(-7.680,.015,-7.517),
    Vector3(10.088,.015,6.762),Vector3(10.234,.015,6.306),
    Vector3(-6.,3.689,-8.91),Vector3(7.,1.615,-9.89),
    Vector3(4.6875,.015,-3.81),Vector3(7.,.435,-2.7),Vector3(-6.,.015,-7.74)
]
const KEYS:={KEY_F6:10,KEY_F7:11,KEY_F8:12,KEY_F9:13,KEY_F10:14,KEY_F11:15,KEY_BRACKETLEFT:16,KEY_BRACKETRIGHT:17,
    KEY_MINUS:WALL_WEST,KEY_EQUAL:WALL_EAST}

static func angle(lane:int) -> float:
    match lane:
        STAIR_SIDE:return deg_to_rad(-4.6076)-PI
        GREEN_CORNER:return deg_to_rad(-.6886)-PI
        WALL_FACE:return deg_to_rad(88.8322)
        RAMP_SIDE:return deg_to_rad(-83.47)
        GAP_FLUSH:return deg_to_rad(101.069758)
        GAP_MIDDLE:return deg_to_rad(87.456276)
        WALL_WEST:return deg_to_rad(72.74)
        WALL_EAST:return deg_to_rad(-65.45)
        SIDE_DECK:return deg_to_rad(98.182)
        SIDE_NEAR:return deg_to_rad(80.443)
        9,11,FALL_LEDGE:return PI
        10,17,SIDE_UPHILL,SIDE_WALL:return PI*.5
        13,14,16,SUMMIT:return -PI*.5
    return 0.

func _box(at:Vector3,size:Vector3,color:Color,title:="",tilt:=0.) -> Node3D:
    var index:=get_child_count()
    var item:=super._box(at,size,color,title,tilt)
    if title.is_empty():return item
    item.set_meta("station",title)
    if title=="ClimbingWall":item.add_to_group(&"ref_climb")
    if title=="WallRun":item.add_to_group(&"ref_run")
    if title=="Clearance" or title=="Support":item.add_to_group(&"tunnel")
    if title in ["Step","Descent","Platform","Gate","Lintel"]:item.add_to_group(&"office_panel")
    if title in ["Step","Descent","Platform"]:item.add_to_group(&"office_tread")
    # Matching the local hierarchy makes obstructing panels fade with their collider.
    var mesh:=get_child(index) as MeshInstance3D
    if mesh:mesh.reparent(item,true)
    return item
