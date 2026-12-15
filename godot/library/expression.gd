extends RefCounted
## Left and right Faceunits remain independently editable in Blender.
## One symmetric performance drives the face, brows and fitted eyelashes.
static var cues: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://library/motions/expressions.json"))
const UNITS := ["eyeBlink","mouthSmile","browDown"]
var values := Vector3.ZERO
var _meshes: Array[MeshInstance3D]=[]
var _indices := PackedInt32Array()
var _channel := PackedInt32Array()

func _init(model: Node3D,enabled:=true) -> void:
    if not enabled:
        return
    for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        for i in mesh.get_blend_shape_count():
            var name: String=mesh.mesh.get_blend_shape_name(i)
            for channel in UNITS.size():
                if name in [UNITS[channel]+"Left",UNITS[channel]+"Right"]:
                    _meshes.append(mesh)
                    _indices.append(i)
                    _channel.append(channel)

func write(weights: Vector3) -> void:
    if _meshes.is_empty():
        return
    for i in _meshes.size():
        var k:=_channel[i]
        if absf(values[k]-weights[k])>.000001:
            _meshes[i].set_blend_shape_value(_indices[i],weights[k])
    values=weights

func sample(clip: StringName,at: float,length: float,dt:=0.) -> void:
    if _meshes.is_empty():
        return
    var cue: Dictionary=cues.get(clip,{})
    var blink:=0.
    for time in cue.get("blink_s",[]):
        var t:=at-float(time)
        blink=maxf(blink,smoothstep(-.083,0.,t)*(1.-smoothstep(.018,.147,t)))
    var env:=smoothstep(.03,.35,at)*(1.-smoothstep(length-.44,length-.04,at))
    var smile:=float(cue.get("smile",0.))*env
    var focus:=float(cue.get("focus",0.))
    if dt>0.:
        # Allow interruption even halfway through a blink or a smile.
        blink=maxf(blink,values.x-dt*10.)
        smile=maxf(smile,values.y-dt*2.5)
        focus=move_toward(values.z,focus,dt*2.8)
    write(Vector3(blink,smile,focus))

func describe() -> Dictionary:
    return {"blink":values.x,"smile":values.y,"focus":values.z}
