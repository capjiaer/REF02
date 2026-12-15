extends Node3D
# One unit is a metre. Only physical obstacles use layer 1.
const STONE := Color("e0ded2")
const EDGE := Color("1c495b")
const JADE := Color("18a49f")
const GOLD := Color("e49149")
const BLUE := Color("7ba2b3")
var _materials := {}

func _ready() -> void:
    var world := WorldEnvironment.new()
    var env := Environment.new()
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color("497fac")
    sky_mat.sky_horizon_color = Color("b4d7de")
    sky_mat.ground_horizon_color = Color("d7eceb")
    sky_mat.ground_bottom_color = Color("7db0bc")
    sky_mat.sun_angle_max = 4.0
    sky.sky_material = sky_mat
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("dceaff")
    env.ambient_light_energy = 0.42
    env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
    env.fog_enabled = true
    env.fog_light_color = Color("cae6ec")
    env.fog_density = 0.009
    world.environment = env
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-45, -57, 0)
    sun.light_color = Color("fff0d2")
    sun.light_energy = 0.52
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 38.0
    sun.shadow_bias = 0.035
    add_child(sun)
    # The circular courtyard has a clean, uninterrupted middle for shuttles.
    var disc := CylinderMesh.new()
    disc.top_radius = 21.0
    disc.bottom_radius = 20.3
    disc.height = 0.8
    disc.radial_segments = 96
    var court := _draw_mesh(disc, Vector3(0, -0.4, 0), STONE)
    var mat := ShaderMaterial.new()
    mat.shader = preload("res://library/courtyard.gdshader")
    court.material_override = mat
    var floor_shape := CylinderShape3D.new()
    floor_shape.radius = 21.0
    floor_shape.height = 0.8
    _solid("Floor", court.position, floor_shape)
    _landscape()
    _obstacles()
    _climb_station()
    _wall_lane()

func _draw_mesh(shape: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
    var result := MeshInstance3D.new()
    result.mesh = shape
    result.position = at
    if not _materials.has(color):
        var mat := StandardMaterial3D.new()
        mat.albedo_color = color
        mat.roughness = 0.86
        _materials[color] = mat
    result.material_override = _materials[color]
    add_child(result)
    return result

func _solid(title: String, at: Vector3, shape: Shape3D, tilt := 0.0) -> StaticBody3D:
    var solid := StaticBody3D.new()
    solid.name = title
    solid.position = at
    solid.rotation.x = tilt
    var collider := CollisionShape3D.new()
    collider.shape = shape
    solid.add_child(collider)
    add_child(solid)
    return solid

func _box(at: Vector3, size: Vector3, color: Color, title := "", tilt := 0.0) -> Node3D:
    var box := BoxMesh.new()
    box.size = size
    var view := _draw_mesh(box, at, color)
    view.rotation.x = tilt
    if not title.is_empty():
        var shape := BoxShape3D.new()
        shape.size = size
        return _solid(title, at, shape, tilt)
    return view

func _landscape() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 1138
    var sea := PlaneMesh.new()
    sea.size = Vector2(300,300)
    _draw_mesh(sea, Vector3(0,-4.5,0), Color("63afbd")).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    for i in range(60):
        var bearing := (float(i) + rng.randf()) * TAU / 60.0
        var radius := rng.randf_range(46.0,107.0)
        var rock := CylinderMesh.new()
        rock.height = rng.randf_range(6.0, 20.0)
        rock.bottom_radius = rng.randf_range(7.0, 17.0)
        rock.top_radius = rock.bottom_radius * rng.randf_range(0.10,0.49)
        rock.radial_segments = rng.randi_range(5,8)
        var pillar := _draw_mesh(rock,Vector3(sin(bearing)*radius,-6.1+rock.height*.5,cos(bearing)*radius),[Color("5a8b9d"),Color("72a0ae"),Color("51859a")][i%3])
        pillar.rotation = Vector3(rng.randf_range(-.27,.27),bearing,.08)
        pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    for i in range(24):
        var bearing := i*TAU/24.0
        var pos := Vector3(sin(bearing+0.11),0,cos(bearing+0.11))*20.8
        var height := 2.4 if i%3 == 0 else .55
        _box(pos+Vector3.UP*height*.5,Vector3(.22,height,.22),EDGE).rotation.y = bearing
        _box(pos+Vector3.UP*(height+.04),Vector3(.24,.08,.24),GOLD if i%3==0 else JADE).rotation.y = bearing

func _obstacles() -> void:
    # Amber is a vault surface. Teal is a running or low-clearance station.
    for i in range(3):
        var x := -5.5 - i*3.70
        var height := .55 + i*.25
        var block := _box(Vector3(x,height*.5,-1),Vector3(3.1,height,.64),STONE,"Vault")
        block.add_to_group("vault")
        block.set_meta("bounds",Vector3(3.1,height,.64))
        _box(Vector3(x,height-.045,-1),Vector3(3.115,.09,.655),GOLD)
        _box(Vector3(x,.075,-.675),Vector3(3.10,.15,.025),EDGE)
    var ramp_angle := atan(1.6/5.0)
    var slope := sqrt(25.0 + 1.6*1.6)
    _box(Vector3(7,.8,-4.0)-Vector3.UP.rotated(Vector3.RIGHT,ramp_angle)*.12,Vector3(3.6,.24,slope),BLUE,"Slope",ramp_angle)
    _box(Vector3(7,.8,-8.5),Vector3(3.6,1.6,4.0),STONE,"Platform")
    for i in [-1,1]:
        _box(Vector3(7.0+i*1.7,.815,-4.0),Vector3(.12,.016,slope),JADE,"",ramp_angle)
    for i in range(3):
        _box(Vector3(10.0+2*i,.21*(3-i),-8.5),Vector3(1.9,.42*(3-i),4.0),BLUE if i%2 else STONE,"Step")
    for level in range(2):
        var x := 5.0+level*4.5
        var h := 1.22 if level==0 else .67
        for sign_x in [-1,1]:
            _box(Vector3(x+sign_x*1.55, h*.5, 4.5), Vector3(.22,h,2.4),EDGE,"Support")
        _box(Vector3(x,h+.10,4.5),Vector3(3.32,.2,2.4),JADE,"Clearance")
    for z in [-13.0, 13.0]:
        for x in [-2.1,2.1]:
            _box(Vector3(x,1.85,z),Vector3(.37,3.7,.52),STONE,"Gate")
            _box(Vector3(x,.48,z),Vector3(.40,.94,.56),EDGE)
            _box(Vector3(x,3.1,z),Vector3(.40,.18,.55),JADE)
        _box(Vector3(0,3.8,z),Vector3(4.6,.21,.53),EDGE,"Lintel")
        _box(Vector3(0,3.63,z),Vector3(3.90,.11,.26),JADE)
        _box(Vector3(0,.007,z),Vector3(4,.012,.17),JADE)
    for z in [-10.0,-5.0,0.0,5.0,10.0]:
        for side in [-1.0,1.0]:
            _box(Vector3(side*2,.005,z),Vector3(.5,.009,.075),EDGE)

func _climb_station() -> void:
    var center := Vector3(-6,1.84,-10.0)
    var bounds := Vector3(6.6,3.68,3.4)
    var block := _box(center,bounds,Color("325a70"),"ClimbingWall")
    block.add_to_group("climb")
    block.set_meta("bounds",bounds)
    var face := center.z+bounds.z*.5
    for i in range(7):
        for j in range(8):
            var lift := .3+.43*j+.10*((i+j)%2)
            var x := center.x+(i-3)*.90+.10*sin(i+j*1.3)
            var tint := GOLD if (i*3+j)%4==0 else Color("8acbc5")
            var grip := _box(Vector3(x,lift,face+.024),Vector3(.34,.095,.069),tint)
            grip.rotation.z = .23*sin(3.9*i-j*.33)
    _box(Vector3(-6,3.635,-10),Vector3(6.64,.10,3.45),JADE)
    for i in range(5):
        var x := -10.3-i*1.54
        var h := .60*(5-i)
        _box(Vector3(x,h*.5,-10), Vector3(1.54,h,2.75),STONE if i%2==0 else BLUE,"Descent")

func _wall_lane() -> void:
    var here := Vector3(-11.5,1.52,7.80)
    var block := _box(here,Vector3(.40,3.04,10.0),EDGE,"WallRun")
    block.add_to_group("wall_run")
    _box(here+Vector3.UP*1.53,Vector3(.45,.06,10.05),JADE)
    for s in [-1.0,1.0]:
        var x: float = -11.5+s*.21
        _box(Vector3(x,.85,7.8),Vector3(.022,.09,9.95),JADE)
        _box(Vector3(-11.5+s*1.04,.007,7.8),Vector3(.13,.009,9.95),JADE)
        for n in 6:
            for up in [-1,1]:
                _box(Vector3(x,1.52+up*.135,4.1+n*1.48),Vector3(.025,.079,.46),GOLD,"",-.66*up)
