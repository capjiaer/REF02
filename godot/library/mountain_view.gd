extends RefCounted
## Rendering is optional. Headless motion tests run identical terrain
## and wall colliders without loading any of the scenery.
static func build(course) -> void:
    _lighting(course)
    var g=course.ground
    var normals:=PackedVector3Array()
    normals.resize(g.vertices.size())
    for i in g.vertices.size():
        var p:Vector3=g.vertices[i]
        var d:float=g.step
        var dx:float=g.level(p.x-d,p.z)-g.level(p.x+d,p.z)
        var dz:float=g.level(p.x,p.z-d)-g.level(p.x,p.z+d)
        normals[i]=Vector3(dx,2.*d,dz).normalized()
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=g.vertices
    arrays[Mesh.ARRAY_INDEX]=g.indices
    arrays[Mesh.ARRAY_NORMAL]=normals
    var mesh:=ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    var turf:=ShaderMaterial.new()
    turf.shader=preload("res://library/mountain_ground.gdshader")
    _display(course,mesh,turf)
    for node in course.get_children():
        if node.is_in_group(&"office_panel"):_panel(node)
    _horizon(course)
    _woodland(course)

static func _display(parent:Node,mesh:Mesh,material:Material) -> MeshInstance3D:
    var object:=MeshInstance3D.new()
    object.mesh=mesh
    object.material_override=material
    parent.add_child(object)
    return object

static func _lighting(parent:Node) -> void:
    var sky_mat:=ProceduralSkyMaterial.new()
    sky_mat.sky_top_color=Color("3674ab")
    sky_mat.sky_horizon_color=Color("cee1e6")
    sky_mat.ground_horizon_color=Color("cee1e6")
    sky_mat.ground_bottom_color=Color("a8bec2")
    var env:=Environment.new()
    env.background_mode=Environment.BG_SKY
    env.sky=Sky.new()
    env.sky.sky_material=sky_mat
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_energy=.53
    env.ambient_light_color=Color("dae7fb")
    env.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
    env.fog_enabled=true
    env.fog_light_color=Color("c2dde9")
    env.fog_density=.006
    var world:=WorldEnvironment.new()
    world.environment=env
    parent.add_child(world)
    var sun:=DirectionalLight3D.new()
    sun.rotation_degrees=Vector3(-38,-52,0)
    sun.light_color=Color("ffefd5")
    sun.light_energy=1.02
    sun.directional_shadow_max_distance=48.
    sun.shadow_enabled=true
    sun.shadow_bias=.022
    sun.shadow_normal_bias=.65
    parent.add_child(sun)

static func _box(parent:Node,at:Vector3,size:Vector3,tint:Color) -> void:
    var mesh:=BoxMesh.new()
    mesh.size=size
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=tint
    mat.roughness=.92
    _display(parent,mesh,mat).position=at

static func _panel(node:Node3D) -> void:
    var size:Vector3=node.get_child(0).shape.size
    _box(node,Vector3.ZERO,size,Color("425562"))
    for j in ceili(size.y):
        var paint:=Color("f6b752") if j==0 else Color("748e94")
        var stripe:=Vector3(size.x+.002,.092 if j==0 else .014,size.z+.002)
        _box(node,Vector3.UP*(size.y*.5-j-.093),stripe,paint)

static func _colour_material() -> StandardMaterial3D:
    var mat:=StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo=true
    mat.vertex_color_is_srgb=true
    mat.roughness=1.
    mat.cull_mode=BaseMaterial3D.CULL_DISABLED
    return mat

# Outer rings begin at the playable mesh boundary. Their peaks are
# outside the practice area, so the walking surface has no proxy rocks.
static func _horizon(course) -> void:
    var surface:=SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var rng:=RandomNumberGenerator.new()
    rng.seed=4217
    var previous:=PackedVector3Array()
    var last:=PackedColorArray()
    for ring in 18:
        var row:=PackedVector3Array()
        var tints:=PackedColorArray()
        for i in 256:
            var a:=i*TAU/256.
            var d:=Vector3(cos(a),0.,sin(a))
            var edge:Vector3=d*course.HALF/maxf(absf(d.x),absf(d.z))
            edge.y=course.level(edge.x,edge.z)
            var p:=edge+d*ring*5.0
            var noise:float=course.noise.get_noise_2d(p.x*.05,p.z*.05)
            var crag:=.48+.28*sin(a*9.+ring*.31)+.15*sin(a*25.)+noise*.64
            p.y=lerpf(edge.y,4.+(4.+ring*2.)*crag,smoothstep(0.,5.,ring))
            p.y+=rng.randf_range(-.45,.45)*minf(ring,1.)
            var base:=Color("345951").lerp(Color("748277"),clampf(p.y/16.,0.,1.))
            var tint:=base.lerp(Color("485771"),smoothstep(8.,15.,p.y))
            tint=tint.lerp(Color("f3f7f6"),smoothstep(19.+noise*4.,24.,p.y))
            row.append(p)
            tints.append(tint)
        if ring:
            for i in 256:
                var j:=(i+1)%256
                for item in [[previous[i],last[i]],[row[i],tints[i]],[row[j],tints[j]],
                        [previous[i],last[i]],[row[j],tints[j]],[previous[j],last[j]]]:
                    surface.set_color(item[1])
                    surface.add_vertex(item[0])
        previous=row
        last=tints
    surface.generate_normals()
    _display(course,surface.commit(),_colour_material())

# One batched mesh for the distant tree line.
static func _woodland(course) -> void:
    var surface:=SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var rng:=RandomNumberGenerator.new()
    rng.seed=817
    for i in 235:
        var p:=Vector3(27.35+rng.randf_range(-.5,3.5),0.,rng.randf_range(-28.,28.)).rotated(Vector3.UP,PI*.5*(i%4))
        if sin(p.x*.4+p.z*.48)>.64:continue
        p.y=course.level(p.x,p.z)-.65
        var height:=rng.randf_range(2.8,8.9)
        var green:=Color("174343").lerp(Color("476a50"),rng.randf())
        for layer in 5:
            var width:=height*(.152-layer*.021)
            var at:=p+Vector3.UP*(height*(.065+.159*layer))
            var tip:=at+Vector3.UP*height*(.43-layer*.023)
            var tint:=green.lerp(Color("9aaf68"),.065*layer)
            var sides:=9
            for k in sides:
                var a:=k*TAU/sides+.5*layer
                var b:=a+TAU/sides
                surface.set_color(tint.darkened(.1))
                surface.add_vertex(at+Vector3(cos(a),0.,sin(a))*width)
                surface.add_vertex(at+Vector3(cos(b),0.,sin(b))*width)
                surface.set_color(tint)
                surface.add_vertex(tip)
    surface.generate_normals()
    _display(course,surface.commit(),_colour_material())
