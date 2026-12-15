extends SceneTree
## Read only the two reviewed AnimationLibrary files, never scenes or scripts.
const BANKS := {
    "flow": "3122d6274256566232bf136e811d2b82541d2b3d25961f6f45a31dc7b2fa8f46",
    "compare": "329d0037366ae886d0a6a04cf211af2bcb27eb5efb7bd493a6b76df2fc4ed2d6"
}

func _initialize() -> void:
    var inputs:=OS.get_cmdline_user_args()
    if inputs.size()!=1:
        push_error("Supply the path to REF02 at 0809743")
        quit(1)
        return
    var out:=ProjectSettings.globalize_path("res://../assets/ref02").simplify_path()
    var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(out+"/index.json"))
    var result:Dictionary={"files":BANKS,"tracks":{}}
    var bytes:=PackedByteArray()
    for bank:String in BANKS:
        var path:=inputs[0].path_join("Godot/library/motions/"+bank+".res")
        if FileAccess.get_sha256(path)!=BANKS[bank] or not ResourceLoader.get_dependencies(path).is_empty():
            push_error("Unreviewed motion resource: "+path)
            quit(1)
            return
        var library:=load(path) as AnimationLibrary
        for key in library.get_animation_list():
            var anim:=library.get_animation(key)
            var n:=1+roundi(anim.length*30.)
            var hip:=anim.find_track(^"Skeleton3D:pelvis",Animation.TYPE_POSITION_3D)
            var channels:=PackedInt32Array()
            for b:Dictionary in source.bones:
                var bone_name:String="Head" if b.name=="head" else b.name
                channels.append(anim.find_track(NodePath("Skeleton3D:"+bone_name),Animation.TYPE_ROTATION_3D))
            if hip<0 or channels.count(-1)+anim.get_track_count()!=source.bones.size()+1:
                push_error("Layout changed in "+String(key))
                quit(1)
                return
            result.tracks[bank+"/"+key]={"offset":bytes.size()/4,"frames":n}
            for frame in n:
                var t:=minf(frame/30.,anim.length)
                var pos:=anim.position_track_interpolate(hip,t)
                var row:=PackedFloat32Array([pos.x,pos.y,pos.z])
                for i in channels.size():
                    if channels[i]<0:
                        row.append_array(PackedFloat32Array(source.bones[i].rotation))
                    else:
                        var q:=anim.rotation_track_interpolate(channels[i],t)
                        row.append_array(PackedFloat32Array([q.x,q.y,q.z,q.w]))
                bytes.append_array(row.to_byte_array())
    if result.tracks.size()!=5:
        quit(1)
        return
    var payload:=FileAccess.open(out+"/variants.bin",FileAccess.WRITE)
    payload.store_buffer(bytes)
    payload.close()
    result.sha256=FileAccess.get_sha256(out+"/variants.bin")
    var meta:=FileAccess.open(out+"/variants.json",FileAccess.WRITE)
    meta.store_string(JSON.stringify(result,"  ")+"\n")
    meta.close()
    print("VARIANTS_OK ",result.tracks.keys())
    quit()
