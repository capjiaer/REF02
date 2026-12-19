extends RefCounted
## Fingerprint only files that feed the simulation and measurements.
## No Git checkout is required. Ignore user settings, logs and import caches.
const INPUTS:=["course_driver.gd","pose_capture.gd","ledge_balance.gd","mountain.gd",
    "terrain_input.gd","terrain_observation.gd","terrain_actions.gd","terrain_verdict.gd",
    "terrain_row.gd","terrain_version.gd","terrain_contacts.py","ledge_surface.py",
    "check_surface.py","office_surface.py","flip_surface.py"]

static func _collect(folder:String,files:Array[String]):
    for file in DirAccess.get_files_at(folder):
        if file.get_extension() in ["gd","godot","tscn","tres","json","res","glb"]:
            files.append(folder.path_join(file))
    for sub in DirAccess.get_directories_at(folder):
        if not sub.begins_with("."):_collect(folder.path_join(sub),files)

static func describe(actor) -> Dictionary:
    var engine:=Engine.get_version_info()
    var version:={"engine":engine.string,"revision":engine.hash,
        "space":actor.get_world_3d().direct_space_state.get_class()}
    var files:Array[String]=[]
    _collect("res://",files)
    for script in INPUTS:files.append("res://../tests/"+script)
    files.sort()
    var parts:=PackedStringArray([JSON.stringify(version)])
    for path in files:
        var digest:=FileAccess.get_sha256(path)
        if digest.is_empty():
            push_error("缺少测试输入 "+path)
            return {}
        parts.append(path+"="+digest)
    version.id="\n".join(parts).sha256_text()
    return version
