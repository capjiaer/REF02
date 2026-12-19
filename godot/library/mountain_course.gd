extends Node3D
## Repeatable playable terrain. Physics and the drawn surface use the
## same indexed triangles. No movement code depends on these coordinates.
const HALF:=28.
const CELL:=.25
const N:=225
const BOUNDS:=26.
const STARTS:=[
    Vector3(-3.,0.,11.), Vector3(-3.,PI,-10.), Vector3(-8.,-PI*.5,-.5),
    Vector3(3.5,.76,1.5), Vector3(-9.,.09,16.5), Vector3(-17.,0.,7.),
    Vector3(-17.,0.,-13.), Vector3(18.1,0.,-11.), Vector3(19.1,0.,8.75),
    Vector3(18.1,0.,23.65), Vector3(19.1,0.,16.), Vector3(15.5,0.,8.75),
    Vector3(18.1,PI,-17.), Vector3(-18.,0.,-4.5), Vector3(-12.,PI,-21.),
    Vector3(-20.,0.,19.), Vector3(5.,0.,-17.)
]
const NAMES:=["碎石上行","山脊下行","横切山腰","斜穿浅沟","连续起伏","斜坡贴墙","山地内角","上坡对照","平地内角",
    "平地对照","平地贴墙","正对高墙","下坡对照","斜地转角","山脊远眺","山腰矮台","山腰高沿"]
const KEYS:={KEY_F6:10,KEY_F7:11,KEY_F8:12,KEY_F9:13,KEY_F10:14,KEY_F11:15,
    KEY_BRACKETLEFT:16,KEY_BRACKETRIGHT:17}
# The alternate approaches are actual reproducible spawns as well. Reuse
# each wall's base position. All offsets and angles are in world space.
# [Shift + key, original station, yaw (degrees), dx, dz, display name]
const APPROACHES:=[
    [KEY_1,11,180.,0.,0.,"平地左墙"], [KEY_6,6,180.,0.,0.,"山地左墙"],
    [KEY_9,9,-45.,0.,0.,"斜对平角"], [KEY_7,7,-45.,0.,0.,"斜对内角"],
    [KEY_2,9,135.,0.,0.,"背向平角"], [KEY_3,7,135.,0.,0.,"背向内角"],
    [KEY_5,14,-54.5,0.,0.,"斜对外角"], [KEY_4,6,0.,.30,0.,"贴紧右墙"],
    [KEY_F7,7,0.,.30,-.30,"贴紧内角"], [KEY_8,7,-45.,.30,-.30,"迎向近角"],
    [KEY_0,7,135.,.30,-.30,"背向近角"], [KEY_F9,9,-90.,.30,-.30,"贴紧平角"],
    [KEY_F6,6,45.,.30,0.,"斜离右墙"], [KEY_F8,11,-45.,.30,0.,"斜向右墙"]
]
var starts:=STARTS.duplicate()
var names:=NAMES.duplicate()
var shifted:={}
var edge_station:=0
var shelf_top:=0.
const Field=preload("res://library/movement/height_field.gd")
var ground:=Field.new()
var noise:=FastNoiseLite.new()

func _height(x:float,z:float) -> float:
    # The east terrace and its constant grade are controls. Elsewhere
    # a long ridge, small folds and short roughness overlap continuously.
    var y:=-.134*z+.72*sin(.27*x+.13*z)+.32*cos(.40*z-.25*x)
    y+=.085*sin(1.12*z+.52*x)+.050*cos(1.54*x-.57*z)
    y+=.048*noise.get_noise_2d(x,z)+.019*sin(2.5*x+.72*z)*cos(2.25*z+.32*x)
    var ramp:=maxf(0.,-z-6.)*.275
    return 4.5+lerpf(y,ramp,smoothstep(4.,12.,x))

func _ready() -> void:
    for pose in APPROACHES:
        var centre:Vector3=STARTS[pose[1]-1]
        starts.append(Vector3(centre.x+pose[3],deg_to_rad(pose[2]),centre.z+pose[4]))
        names.append(pose[5])
        shifted[pose[0]]=starts.size()
    # A resting balance check, separate from the flat and angled runs.
    # The capsule touches the near rim with its centre just off the deck.
    starts.append(Vector3(3.85638,deg_to_rad(-83.78854),-17.757254))
    names.append("台沿站姿")
    edge_station=starts.size()
    noise.seed=42013
    noise.noise_type=FastNoiseLite.TYPE_SIMPLEX_SMOOTH
    noise.frequency=.58
    noise.fractal_octaves=2
    var samples:=PackedFloat32Array()
    samples.resize(N*N)
    for row in N:
        for col in N:
            samples[row*N+col]=_height(col*CELL-HALF,row*CELL-HALF)
    ground.name="Upland"
    ground.build(samples,N,CELL)
    add_child(ground)

    # Right-hand wall and the two inward-facing corners. The hillside
    # passes under the bases, with no hidden level landing or helper ramp.
    _wall("SlopeWall",Vector2(-15.85,7.),Vector2(.8,13.),8.4)
    _wall("SlopeCornerE",Vector2(-15.85,-9.75),Vector2(.8,8.),10.1)
    _wall("SlopeCornerN",Vector2(-19.95,-14.15),Vector2(9.,.8),10.1)
    _wall("LevelCornerE",Vector2(20.25,14.),Vector2(.8,12.),7.95)
    _wall("LevelCornerN",Vector2(16.15,7.6),Vector2(9.,.8),7.95)
    # Distinguish a missing handhold from a failed approach on rough ground.
    _wall("Ledge",Vector2(-20.,16.9),Vector2(4.2,2.8),level(-20.,19.)+1.04)
    shelf_top=level(5.,-17.)+1.65
    _wall("Shelf",Vector2(5.,-19.2),Vector2(4.2,2.8),shelf_top)
    if DisplayServer.get_name()!="headless":
        preload("res://library/mountain_view.gd").build(self)

func _wall(label:String,centre:Vector2,size:Vector2,top:float) -> void:
    var panel:=StaticBody3D.new()
    panel.name=label
    panel.position=Vector3(centre.x,top*.5,centre.y)
    var collision:=CollisionShape3D.new()
    collision.shape=BoxShape3D.new()
    collision.shape.size=Vector3(size.x,top,size.y)
    panel.add_child(collision)
    panel.add_to_group(&"office_panel")
    add_child(panel)

func level(x:float,z:float) -> float:
    return ground.level(x,z)

func spawn(lane:int) -> Vector3:
    var p:Vector3=starts[lane-1]
    if lane==edge_station:return Vector3(p.x,shelf_top-.00312,p.z)
    return Vector3(p.x,level(p.x,p.z)+.045,p.z)
