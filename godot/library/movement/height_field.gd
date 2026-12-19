extends StaticBody3D
## Uniform horizontal grid in local metres. The two triangles used for
## vertical queries below are the same two triangles passed to Godot.
var vertices:=PackedVector3Array()
var indices:=PackedInt32Array()
var step:float
var width:int
var half:float
var _grid:CollisionShape3D

func build(heights:PackedFloat32Array,count:int,cell:float) -> void:
    assert(count>1 and heights.size()==count*count and cell>0.)
    width=count
    step=cell
    half=.5*step*(width-1)
    vertices.resize(width*width)
    for row in width:
        var z:=row*step-half
        for col in width:
            var x:=col*step-half
            var i:=row*width+col
            vertices[i]=Vector3(x,heights[i],z)
            if row and col:
                indices.append(i-width-1)
                indices.append(i-width)
                indices.append(i)
                indices.append(i-width-1)
                indices.append(i)
                indices.append(i-1)
    var faces:=PackedVector3Array()
    faces.resize(indices.size())
    for i in indices.size():faces[i]=vertices[indices[i]]
    var solid:=CollisionShape3D.new()
    var shape:=ConcavePolygonShape3D.new()
    shape.set_faces(faces)
    solid.shape=shape
    _grid=solid
    add_child(solid)

# Only this particular shape is single-valued. A wall or an overhang
# attached to the same body is still tested independently.
func is_ground_shape(index:int) -> bool:
    # Translation and yaw preserve the height function. A tilted or
    # inverted collider cannot be queried as a vertical height field.
    if not global_basis.y.normalized().is_equal_approx(Vector3.UP):return false
    if absf(global_basis.x.y)+absf(global_basis.z.y)>.000001:return false
    return shape_owner_get_owner(shape_find_owner(index))==_grid and _grid.transform==Transform3D.IDENTITY

func level(x:float,z:float) -> float:
    var col:=clampf((x+half)/step,0.,width-1.)
    var row:=clampf((z+half)/step,0.,width-1.)
    var i:=mini(floori(col),width-2)
    var j:=mini(floori(row),width-2)
    var a:=j*width+i
    var u:=col-i
    var v:=row-j
    var y:=vertices[a].y*(1.-maxf(u,v))+vertices[a+width+1].y*minf(u,v)
    return y+vertices[a+1].y*maxf(0.,u-v)+vertices[a+width].y*maxf(0.,v-u)
