extends Node3D
## Static training court. All distances are metres, the approach faces -Z.
## Keep collision geometry independent of trim and painted markings.

const Traversal = preload("res://traversal.gd")
const MINT := Color("007260")
const ORANGE := Color("ed480b")
const BLUE := Color("1355b7")
const INK := Color("23364a")
const PAPER := Color("f8faf7")
const STEEL := Color("6a8190")
# Allow a complete high-to-low front flip and the captured recovery roll.
const FAR_Z := -17
const NEAR_Z := 11
const LENGTH_Z := NEAR_Z-FAR_Z
const CENTRE_Z := (NEAR_Z+FAR_Z)*.5

var _surface := SurfaceTool.new()
var _font := SystemFont.new()
var _random := RandomNumberGenerator.new()


const Mountain=preload("res://library/mountain_course.gd")
var mountain:Mountain
var _upland:="--mountain" in OS.get_cmdline_user_args()
var office:=_upland or "--office" in OS.get_cmdline_user_args()
var _prior_office:=office

func _ready() -> void:
	_build_map()

func swap(hills:=false) -> void:
	for node in get_children():
		node.free()
	mountain=null
	if _upland:
		_upland=false
		office=_prior_office if hills else true
	elif hills:
		_prior_office=office
		_upland=true
		office=true
	else:
		office=not office
	_build_map()

func _build_map() -> void:
	if _upland:
		mountain=Mountain.new()
		mountain.name="Mountain"
		add_child(mountain)
		return
	if office:
		var courtyard:=preload("res://library/office_course.gd").new()
		courtyard.name="REF02"
		add_child(courtyard)
		return
	_random.seed = 470
	_font.font_names = PackedStringArray(["Noto Sans SC", "Microsoft YaHei", "Arial"])
	_font.font_weight = 760
	_font.generate_mipmaps = true
	_daylight()
	_start_batch()
	_court()
	_commit_batch("Court")
	_tunnel()
	var course := Traversal.course
	_barrier(0.0, 2.90, course.bar.height, course.bar.depth, ORANGE, "vault", "02   翻越")
	_barrier(4.0, 3.00, course.high.height, course.high.depth, BLUE, "wall", "03   攀爬")
	_commit_batch("Obstacles")
	_perimeter()
	_commit_batch("Railings")
	_practice_court()
	_campus()
	_commit_batch("Surroundings")


func _daylight() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("488ecb")
	sky_material.sky_horizon_color = Color("c3e3f9")
	sky_material.sky_curve = 0.22
	sky_material.ground_horizon_color = sky_material.sky_horizon_color
	sky_material.ground_bottom_color = Color("c1cccf")
	sky_material.sun_angle_max = 5.0
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.38
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 5.0
	env.fog_enabled = true
	env.fog_light_color = Color("c9e1f4")
	env.fog_density = 0.003
	env.fog_sky_affect = 0.1
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 2.0
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("fff2da")
	sun.light_energy = 1.24
	sun.rotation_degrees = Vector3(-42, -58, 0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 0.8
	sun.directional_shadow_max_distance = 55.0
	sun.light_angular_distance = 0.0
	add_child(sun)


func _court() -> void:
	_solid("Ground", Vector3(0,-0.15,CENTRE_Z), Vector3(26,0.30,LENGTH_Z))
	_box(Vector3(0,-0.087,CENTRE_Z), Vector3(26,0.16,LENGTH_Z), STEEL)
	# The gaps between slabs are expansion joints. Markings have no collision.
	for x in range(-12,13,2):
		for z in range(FAR_Z+1,NEAR_Z,2):
			var concrete := Color("475f70").darkened(_random.randf_range(0.0,0.034))
			if abs(x) >= 10:
				concrete = Color("3c5161")
			_box(Vector3(x,-0.025,z), Vector3(1.99,0.05,1.99), concrete)
	for i in 3:
		var x := (i - 1) * 4.0
		var color: Color = [MINT, ORANGE, BLUE][i]
		for sign_x in [-1,1]:
			var edge := Vector3(x + 1.66 * sign_x,0.003,-1.75)
			_box(edge,Vector3(0.068,0.004,11.5),color)
			_box(edge + Vector3(0.095 * sign_x,0,0),Vector3(0.025,0.004,11.5),PAPER)
			for z in range(-7,5):
				_box(Vector3(x + 1.52 * sign_x,0.005,z),Vector3(0.2,0.005,0.045),PAPER)
		for z in [4.0,-7.5]:
			_box(Vector3(x,0.003,z),Vector3(3.32,0.005,0.115),color)
		# Three aligned chevrons in each approach.
		for z in [0.05,0.78,1.51]:
			for side in [-1,1]:
				_box(Vector3(x+side*0.265,0.006,z),Vector3(0.68,0.004,0.17),
						color,0,Basis(Vector3.UP, -side * 0.48))
		_box(Vector3(x,0.004,-1.42),Vector3(3.24,0.004,0.09),PAPER)
		_text("0" + str(i+1),Vector3(x,0.009,2.85),1.14,color,-90)
	# Peripheral measurement strips leave both side areas open for free movement.
	for side in [-1,1]:
		_box(Vector3(side*9.0,0.003,CENTRE_Z),Vector3(0.08,0.004,LENGTH_Z-.4),PAPER)
		for j in range(LENGTH_Z*2-1):
			var width := 0.48 if j % 4 == 0 else 0.24
			_box(Vector3(side*(9.04 + width*0.5),0.003,FAR_Z+.5+j*.5),Vector3(width,0.004,0.04),PAPER)
		for z in [-10,7]:
			_box(Vector3(side*5.0,0.003,z),Vector3(7.8,0.004,0.06),PAPER)


func _tunnel() -> void:
	var spec: Dictionary = Traversal.course.roof
	var roof_size := Vector3(3.1,spec.slab,spec.depth)
	var roof := Vector3(-4,spec.height - spec.slab * 0.5,-2.0 - spec.depth * 0.5)
	var gap: float = spec.height - spec.slab
	_solid("Roof",roof,roof_size,"tunnel")
	_text("01   钻行  /  攀上",Vector3(-4,roof.y,-1.986),0.215,PAPER)
	_box(roof,roof_size,MINT,0.035)
	_box(Vector3(-4,spec.height-0.004,roof.z),Vector3(2.82,0.010,spec.depth-0.22),MINT.lightened(0.1),0.012)
	for side in [-1,1]:
		var wall := Vector3(-4 + 1.48 * side,gap * 0.5,roof.z)
		var size := Vector3(0.14,gap,spec.depth)
		_solid("Side",wall,size,"tunnel")
		_box(wall,size,MINT.darkened(0.22),0.015)
		for z in [-2.12,-3.36,-4.64,-5.88]:
			_box(Vector3(wall.x,gap * 0.5,z),Vector3(0.14,gap-0.01,0.19),MINT,0.022)
		_box(Vector3(wall.x,0.065,-4),Vector3(0.14,0.13,spec.depth-0.04),INK,0.016)
		_box(Vector3(wall.x,0.80,-1.998),Vector3(0.1,0.08,0.014),PAPER)
		_box(Vector3(wall.x,0.65,-1.998),Vector3(0.1,0.08,0.014),PAPER)
		_box(Vector3(-4+1.1*side,0.006,-4),Vector3(0.07,0.006,3.66),PAPER)
		_box(Vector3(-4+side*1.28,1.053,-1.997),Vector3(0.30,0.043,0.01),PAPER)


func _barrier(x: float, width: float, height: float, depth: float, color: Color, group: String, title: String) -> void:
	var size := Vector3(width,height,depth)
	var center := Vector3(x,height*0.5,-2.0-depth*0.5)
	_solid(group.capitalize(),center,size,group)
	_box(center, size, color,0.055)
	_box(Vector3(x,0.07,center.z),Vector3(width-0.08,0.14,depth+0.008),INK,0.026)
	_box(Vector3(x,height-0.009,center.z),Vector3(width-0.09,0.024,depth-0.10),color.lightened(0.14),0.01)
	var face_y := (height+0.12)*0.5
	for side in [-1,1]:
		var edge_x: float = x + side * (width * 0.5 - 0.125)
		_box(Vector3(edge_x,face_y,center.z),Vector3(0.103,height-0.1,depth+0.016),
				color.darkened(0.2),0.023)
		for y in [height-0.10,0.225]:
			_box(Vector3(edge_x,y,-1.984),Vector3(0.042,0.042,0.016),STEEL.lightened(0.42),0.007)
		for i in 3:
			var dash_pos := Vector3(x+side*(width*0.5-0.35-0.12*i),face_y,-1.995)
			_box(dash_pos,Vector3(0.065,0.18,0.008),PAPER,0,Basis(Vector3.BACK,-0.34))
		_box(Vector3(x+side*(width/2-0.36),0.078,center.z),Vector3(0.36,0.145,depth+0.035),STEEL,0.028)
	_text(title,Vector3(x,face_y,-1.984),0.322,INK if group == "vault" else PAPER)
	# A contrasting sight line along the high wall makes the ledge readable from above.
	if group == "wall":
		_box(Vector3(x,height-0.13,-1.998),Vector3(width-0.4,0.04,0.01),PAPER)
		for j in range(1,4):
			_box(Vector3(x,0.18 + 0.11*j,-1.997),Vector3(0.68,0.025,0.01),color.darkened(0.28))

func _perimeter() -> void:
	for side in [-1,1]:
		var x: float = 13.05 * side
		var z: float = CENTRE_Z+(LENGTH_Z*.5+.05)*side
		_solid("Guard",Vector3(x,0.9,CENTRE_Z),Vector3(0.12,1.8,LENGTH_Z+.2))
		_solid("Guard",Vector3(0,0.9,z),Vector3(26,1.8,0.12))
		for y in [0.08,0.33,0.63]:
			var width := 0.16 if y < 0.1 else 0.065
			var color := Color("eaeae6") if y < 0.1 else INK
			_box(Vector3(x,y,CENTRE_Z),Vector3(width,width,LENGTH_Z+.1),color)
			_box(Vector3(0,y,z),Vector3(26.1,width,width),color)
		for post in range(FAR_Z,NEAR_Z+1,2):
			_box(Vector3(x,0.32,post),Vector3(0.085,0.64,0.085),INK)
		for j in range(13):
			_box(Vector3(j*2-12,0.32,z),Vector3(0.085,0.64,0.085),INK)


# A second court beyond the hedge. Its panel groups are deliberately distinct
# from the vault and the two measured mantle heights on the original course.
func _practice_court() -> void:
	var mid := Vector3(38,0,-2)
	var lilac := Color("594a9b")
	var aqua := Color("00767c")
	var gold := Color("ba5125")
	_solid("PracticeFloor",mid-Vector3.UP*.105,Vector3(26,.21,26))
	_box(mid-Vector3.UP*.110,Vector3(26,.21,26),Color("ccd2cb"))
	for i in range(-12,13):
		_box(mid+Vector3(i,0,0),Vector3(.015,.004,25.7),PAPER)
		_box(mid+Vector3(0,0,i),Vector3(25.7,.004,.015),PAPER)
	for side in [-1,1]:
		_solid("PracticeGuard",mid+Vector3(13*side,1,0),Vector3(.12,2,26))
		_solid("PracticeGuard",mid+Vector3(0,1,13*side),Vector3(26,2,.12))
		for height in [.08,.56]:
			_box(mid+Vector3(13*side,height,0),Vector3(.09,.08,26),INK)
			_box(mid+Vector3(0,height,13*side),Vector3(26,.08,.09),INK)
		for j in range(-12,13,3):
			_box(mid+Vector3(13*side,.29,j),Vector3(.08,.58,.08),INK)
			_box(mid+Vector3(j,.29,13*side),Vector3(.08,.58,.08),INK)
		_box(Vector3(38+side*1.13,.003,-4),Vector3(1.82,.006,17),aqua)
		_text("07   左墙" if side==1 else "08   右墙",Vector3(38+side*1.13,.015,2.8),.27,PAPER,-90)
		for j in range(-10,2,2):
			for sign_side in [-1,1]:
				_box(Vector3(38+side*1.13+sign_side*.14,.009,j),Vector3(.35,.006,.062),PAPER,0,Basis(Vector3.UP,sign_side*-.62))
	_text("M O T I O N    /    0 2",Vector3(38,.014,6),.52,INK,-90)
	_commit_batch("PracticeLanes")
	_solid("ClimbGrid",Vector3(31,2.5,-1.5),Vector3(6,5,3),"ref_climb")
	_box(Vector3(31,2.5,-1.5),Vector3(6,5,3),lilac,.036)
	for j in range(1,10):
		_box(Vector3(31,.50*j,.001),Vector3(5.94,.014,.006),lilac.lightened(.26))
	for j in range(-5,6):
		_box(Vector3(31+.5*j,2.5,.001),Vector3(.014,4.94,.006),lilac.lightened(.26))
	_box(Vector3(31,4.93,.002),Vector3(5.94,.068,.008),PAPER)
	_text("06    攀爬",Vector3(31,3.55,.021),.45,PAPER)
	_text("F    抓墙    /    松手",Vector3(31,3.04,.021),.18,PAPER)
	_solid("WallRun",Vector3(38,1.65,-5),Vector3(.40,3.3,14),"ref_run")
	_box(Vector3(38,1.65,-5),Vector3(.4,3.3,14),aqua,.025)
	for height in [.12,1.,2.7,3.18]:
		_box(Vector3(38,height,-5),Vector3(.408,.03,13.93),PAPER)
	for j in range(-11,2):
		_box(Vector3(38,.55,j),Vector3(.41,.35,.04),aqua.lightened(.42))
	_solid("LowStep",Vector3(45,.25,-2.5),Vector3(5,.50,5),"ref_step")
	_box(Vector3(45,.25,-2.5),Vector3(5,.5,5),gold,.024)
	_box(Vector3(45,.50,-.10),Vector3(4.96,.005,.056),PAPER)
	_text("09    跨步    /    50 cm",Vector3(45,.511,-1.52),.30,PAPER,-90)
	_commit_batch("PracticePanels")


func _campus() -> void:
	_box(Vector3(0,-0.28,0),Vector3(180,0.3,180),Color("939f9a"))
	# Pavilion behind the back straight.
	var shell := Color("d9e0e1")
	var glass := Color("547287")
	_box(Vector3(2,1.86,-26),Vector3(29,4.0,7),shell)
	_box(Vector3(2,1.48,-22.47),Vector3(27,3.0,0.1),glass)
	_box(Vector3(2,2.42,-22.38),Vector3(27,0.07,0.12),INK)
	_box(Vector3(2,0.14,-22.35),Vector3(27,0.28,0.12),STEEL)
	_box(Vector3(2,1.44,-22.38),Vector3(4.0,2.88,0.16),Color("264859"))
	_box(Vector3(2,1.44,-22.13),Vector3(0.085,2.88,0.12),STEEL)
	for i in range(-11,16):
		_box(Vector3(i,1.5,-22.37),Vector3(0.09,3.0,0.12),INK)
	_box(Vector3(2,3.18,-22.3),Vector3(30,0.26,2.8),INK)
	_box(Vector3(2,3.72,-22.1),Vector3(30,0.86,2.4),shell)
	for i in range(-11,17,4):
		_box(Vector3(i,1.55,-21.25),Vector3(0.23,3.1,0.23),shell)
	_box(Vector3(-6,4.1,-23.6),Vector3(7.8,2.0,4),Color("b2c0c4"))
	for i in range(16):
		_box(Vector3(-9.5+0.45*i,4.58,-21.55),Vector3(0.24,0.72,0.15),STEEL)
	_text("M O T I O N     /     L A B",Vector3(0,3.73,-20.86),0.55,INK)
	for i in range(30):
		var angle := TAU * i / 30.0
		var height := _random.randf_range(6.0,18.0)
		var center := Vector3(61*sin(angle)+3,height*0.5,61*cos(angle))
		var dims := Vector3(_random.randf_range(5,11),height,_random.randf_range(5,12))
		_box(center,dims,Color("a3b5c1").lightened(_random.randf_range(0,0.45)))
		for n in range(2,int(height),3):
			_box(Vector3(center.x,n,center.z),Vector3(dims.x+0.04,0.88,dims.z+0.04),Color("7d98ac"))
	for side in [-1,1]:
		for z in [-20.0,18.0]:
			_box(Vector3(12*side,0.44,z),Vector3(17,0.95,1.4),Color("c5cccb"))
			_box(Vector3(12*side,1.08,z),Vector3(16.7,0.62,1.2),Color("528160"),0.13)
			_tree(Vector3(18.5*side,0,z),1.42)
		_box(Vector3(22*side,0.9,0),Vector3(1.8,1.95,37),Color("527a6b"),0.2)
		for i in range(7):
			_tree(Vector3(16.5*side,0,-17+6*i),_random.randf_range(0.78,1.18))
		for z in [FAR_Z-1.25,14]:
			for i in range(2):
				_tree(Vector3((6.6+5.3*i)*side,0,z),_random.randf_range(0.85,1.1))
		for z in [-11,9]:
			var pole := Vector3(14.3*side,0,z)
			_box(pole + Vector3.UP*3.65, Vector3(0.15,7.3,0.15),STEEL)
			_box(pole + Vector3.UP*7.3, Vector3(0.3,0.9,2.1),INK)
			for i in range(3):
				_box(pole+Vector3(-0.155*side,7.3,0.66*(i-1)),Vector3(0.05,0.72,0.56),PAPER)


func _tree(p: Vector3, s: float) -> void:
	_box(p + Vector3.UP * 0.18,Vector3(3.1,0.44,2.1),Color("c2c6be"),0.06)
	_box(p + Vector3.UP * 0.4,Vector3(2.84,0.2,1.8),Color("688060"))
	_box(p + Vector3.UP * (s*1.85),Vector3(0.235,3.7*s,0.235),Color("655c50"))
	var green := Color("406e60").lerp(Color("7e9b56"),_random.randf())
	for i in range(5):
		var angle := i * TAU / 4.0
		var offset := Vector3(sin(angle)*0.93,3.58+_random.randf_range(-0.32,0.4),cos(angle)*0.93)
		if i == 4:
			offset = Vector3(0,4.72,0)
		_crown(p+offset*s, s*_random.randf_range(1.18,1.55),green.lightened(i*0.036))


func _crown(center: Vector3, radius: float, tint: Color) -> void:
	# Low-poly clusters from staggered rings with a smaller, brighter upper canopy.
	var previous := PackedVector3Array()
	for i in range(5):
		var latitude := PI*(i*0.25-0.5)
		var ring := PackedVector3Array()
		for j in range(8):
			var angle := TAU*(j+i*0.5)/8.0
			var point := Vector3(cos(angle)*cos(latitude),sin(latitude)*1.1,sin(angle)*cos(latitude))
			ring.append(center + point * radius * _random.randf_range(0.91,1.09))
		if i > 0:
			for j in range(8):
				var k := (j+1)%8
				if i > 1:
					_leaf(previous[j],ring[j],previous[k],tint)
				if i < 4:
					_leaf(previous[k],ring[j],ring[k],tint)
		previous = ring


func _leaf(a: Vector3,b: Vector3,c: Vector3,tint: Color) -> void:
	_surface.set_color(tint.darkened(_random.randf_range(0.0,0.1)).srgb_to_linear())
	_surface.set_normal((b-a).cross(c-a).normalized())
	_surface.add_vertex(a)
	_surface.add_vertex(c)
	_surface.add_vertex(b)


var _target: Node3D


func _solid(title: String, center: Vector3, size: Vector3, group := "") -> void:
	if _target != null:
		_commit_batch("Panel")
	var body := StaticBody3D.new()
	body.name = title
	body.position = center
	add_child(body, true)
	if not group.is_empty():
		body.add_to_group(group)
		_target = body
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)


func _text(caption: String, p: Vector3, height: float, tint: Color, x_rotation := 0.0) -> void:
	var label := Label3D.new()
	label.text = caption
	label.font = _font
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	label.font_size = 128
	label.pixel_size = height/128.0
	label.modulate = tint
	label.outline_size = 0
	label.double_sided = false
	label.rotation_degrees.x = x_rotation
	label.position = p - _target.position if _target != null else p
	var parent: Node3D = _target if _target != null else self
	parent.add_child(label)


func _start_batch() -> void:
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.86
	_surface.set_material(mat)


func _commit_batch(title: String) -> void:
	var geo := MeshInstance3D.new()
	geo.name = title
	geo.mesh = _surface.commit()
	if _target != null:
		geo.position = -_target.position
		_target.add_child(geo)
		_target = null
	else:
		add_child(geo)
	_surface.clear()
	_start_batch()


func _box(center: Vector3, size: Vector3, color: Color, radius := 0.0, basis := Basis.IDENTITY) -> void:
	# Project the edges of a subdivided cuboid onto a rounded core.
	_surface.set_color(color.srgb_to_linear())
	var half := size*0.5
	var core := half - Vector3.ONE * radius
	var cuts := 3 if radius > 0.0 else 1
	for axis in 3:
		var u := (axis+1)%3
		var v := (axis+2)%3
		var xs := [-half[u],-core[u],core[u],half[u]] if cuts > 1 else [-half[u],half[u]]
		var ys := [-half[v],-core[v],core[v],half[v]] if cuts > 1 else [-half[v],half[v]]
		for sign_axis in [-1,1]:
			var point := Vector3.ZERO
			point[axis] = sign_axis*half[axis]
			for ix in cuts:
				for iy in cuts:
					for idx in [0,2,1,0,3,2]:
						var corner: int = idx if sign_axis > 0 else (4-idx)%4
						point[u] = xs[ix + int(corner == 1 or corner == 2)]
						point[v] = ys[iy + int(corner > 1)]
						var normal := Vector3.ZERO
						normal[axis] = sign_axis
						var local := point
						if radius > 0:
							var closest := point.clamp(-core,core)
							normal = (point-closest).normalized()
							local = closest + normal*radius
						_surface.set_normal(basis*normal)
						_surface.add_vertex(center+basis*local)
