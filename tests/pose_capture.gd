extends RefCounted
## Binary skin samples are optional. Capturing never advances the actor.
## Bone order, inverse binds and metadata must belong to the same body.
var info:Dictionary={}
var stream:FileAccess
var _base:String
var _inverse:Array[Transform3D]=[]

func prepare(sk:Skeleton3D,folder:String,id:String):
    assert(not stream)
    _base=folder+"/"+id
    _inverse.clear()
    var labels:=[]
    for bone in sk.get_bone_count():
        _inverse.append(sk.get_bone_global_rest(bone).affine_inverse())
        labels.append(sk.get_bone_name(bone))
    var names:=FileAccess.open(_base+".json",FileAccess.WRITE)
    names.store_string(JSON.stringify(labels))
    names.close()

func begin(episode:String,hz:int,fit):
    assert(not stream and not _base.is_empty())
    info={"name":"court_"+episode,"hz":hz,"frames":0,"ratio":fit.ratio,"height":fit.height,"clips":{},"events":[],"pressure":[]}
    stream=FileAccess.open(_base+"."+info.name+".bin",FileAccess.WRITE)
    assert(stream, "无法打开蒙皮记录 "+_base)

func sample(sk:Skeleton3D,player:AnimationPlayer):
    var name:String=player.current_animation
    if name in ["ref_062","ref_063"]:
        info.pressure.append([info.frames,player.current_animation_position*60.])
    var record:=PackedVector3Array()
    if not info.clips.has(name):info.clips[name]=info.frames
    if info.events.is_empty() or info.events[-1][1]!=name:info.events.append([info.frames,name])
    var space:=sk.global_transform
    for i in sk.get_bone_count():
        var t:=space*sk.get_bone_global_pose(i)*_inverse[i]
        record.append(t.basis.x)
        record.append(t.basis.y)
        record.append(t.basis.z)
        record.append(t.origin)
    stream.store_buffer(record.to_byte_array())
    info.frames+=1

func close():
    if not stream:return
    stream.close()
    stream=null
    var meta:=FileAccess.open(_base+"."+info.name+".json",FileAccess.WRITE)
    meta.store_string(JSON.stringify(info))
    meta.close()
