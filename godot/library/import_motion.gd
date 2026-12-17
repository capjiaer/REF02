extends SceneTree
## Convert exchange GLB animation tracks into standalone Godot libraries.
const Avatar = preload("res://library/avatar.gd")
const CATALOG := "res://library/motions/humanoid.json"

func _initialize() -> void:
    var failed := false
    for id in Avatar.people:
        if not extract(id, "res://../build/bound/"+id+".glb", true):
            failed = true
    quit(1 if failed else 0)

func _boxes(rows:Array) -> Array[AABB]:
    var boxes:Array[AABB]=[]
    for row in rows:
        var lower:=Vector3(row[0],row[1],row[2])*.001
        var upper:=Vector3(row[3],row[4],row[5])*.001
        boxes.append(AABB(lower,upper-lower))
    return boxes

func extract(id: String, source: String, human: bool) -> bool:
    var doc := GLTFDocument.new()
    var state := GLTFState.new()
    var path := ProjectSettings.globalize_path(source).simplify_path()
    if doc.append_from_file(path,state)!=OK:
        push_error("Cannot open "+path)
        return false
    var root3d := doc.generate_scene(state,60.0,false,false)
    var player: AnimationPlayer = root3d.find_children("*","AnimationPlayer",true,false)[0]
    var rig: Skeleton3D = root3d.find_children("*","Skeleton3D",true,false)[0]
    var library := AnimationLibrary.new()
    var actions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
    var paths: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
        "res://library/motions/"+id+".paths.json")) if human else {}
    var contact: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://library/motions/"+id+".support.json"))
    for name in player.get_animation_list():
        var anim := player.get_animation(name)
        if human:
            if not actions.has(name) or absf(actions[name].seconds-anim.length)>0.001:
                push_error("动作列表或时长与烘焙结果不符 "+name)
                root3d.free()
                return false
            anim.set_meta("title", actions[name].title)
            anim.set_meta("speed_mps", float(actions[name].speed))
            for item in ["source","group","note","markers","frames"]:
                anim.set_meta(item,actions[name][item])
            for item in ["entry_phase","incoming","outgoing","yaw_degrees","corner","brace_frame",
                         "code","command","ref_id","ref_key","ref_take","ref_settings","play_rate"]:
                if actions[name].has(item):
                    anim.set_meta(item,actions[name][item])
            if actions[name].requires_path != paths.has(name) or actions[name].check_space != contact.clearance.has(name):
                push_error("位移或空间数据与动作清单不符 "+id+" / "+name)
                root3d.free()
                return false
            if actions[name].has("roll_window"):
                var limits: Array=actions[name].roll_window
                if limits.size()!=2 or limits[0]>=limits[1] or limits[0]<0 or limits[1]>=actions[name].frames or not actions.has("landing_roll"):
                    push_error("落地接滚翻的窗口无效 "+name)
                    root3d.free()
                    return false
                anim.set_meta("roll_window",Vector2(limits[0],limits[1])/60.)
            if actions[name].has("gait_phase"):
                anim.set_meta("gait_phase",float(actions[name].gait_phase))
            if actions[name].has("travel_axis"):
                var axis: Array=actions[name].travel_axis
                if not contact.get("reach",{}).has(name) or axis.size()!=3:
                    push_error("缺少定向步态数据 "+id+" / "+name)
                    root3d.free()
                    return false
                anim.set_meta("travel_axis",Vector3(axis[0],axis[1],axis[2]))
            if contact.get("transfers",{}).has(name):
                var fitted:Dictionary=contact.transfers[name]
                if fitted.frames.size()!=int(actions[name].frames) or fitted.step_mm<=0:
                    push_error("跨越动作的接触数据无效 "+name)
                    return false
                anim.set_meta("obstacle_profile",fitted)
            if contact.clearance.has(name):
                var volumes: Array[AABB] = []
                for row in contact.clearance[name]:
                    var low := Vector3(row[0],row[1],row[2])
                    var high := Vector3(row[3],row[4],row[5])
                    volumes.append(AABB(low,high-low))
                anim.set_meta("clearance",volumes)
                # The older packs only supplied whole-body intervals.
                if contact.has("clearance_detail_mm"):
                    var rows:Array=contact.clearance_detail_mm.get(name,[])
                    if rows.is_empty() or rows.size()!=5*volumes.size():
                        push_error("身体分区数量与动作长度不符 "+id+" / "+name)
                        root3d.free()
                        return false
                    anim.set_meta("clearance_detail",_boxes(rows))
                var fine:Array=contact.get("clearance_frames_mm",{}).get(name,[])
                if not fine.is_empty():
                    if fine.size()!=5*int(actions[name].frames):
                        push_error("逐帧身体分区数量错误 "+id+" / "+name)
                        root3d.free()
                        return false
                    anim.set_meta("clearance_frames",_boxes(fine))
            if paths.has(name):
                var motion := PackedVector3Array()
                for row in paths[name]:
                    motion.append(Vector3(row[0],row[1],row[2]))
                if motion.size()!=int(actions[name].frames) or not motion[0].is_zero_approx():
                    push_error("动捕轨迹与动作帧数不符 "+name)
                    root3d.free()
                    return false
                anim.set_meta("trajectory",motion)
        anim.loop_mode = Animation.LOOP_LINEAR if not human or actions[name].loop else Animation.LOOP_NONE
        for t in anim.get_track_count():
            var node := anim.track_get_path(t)
            if node.get_subname_count()!=1 or rig.find_bone(node.get_subname(0))<0:
                push_error("Unexpected channel "+str(node))
                root3d.free()
                return false
            anim.track_set_path(t,NodePath(".:"+String(node.get_subname(0))))
        library.add_animation(name,anim)
    library.set_meta("expected_bones",rig.get_bone_count())
    if contact.profile != id or contact.support.points.is_empty() or contact.body_sha256 != FileAccess.get_sha256("res://library/creatures/humanoid/"+id+".glb"):
        push_error("蒙皮采样点与生物文件不匹配 "+id)
        root3d.free()
        return false
    library.set_meta("catalog_sha256",FileAccess.get_sha256(CATALOG))
    library.set_meta("profile",id)
    library.set_meta("body_sha256",contact.body_sha256)
    var chain: Array=contact.support.get("tail",[])
    var wings: Array=contact.support.get("wings",[])
    if wings.size()!=(2 if rig.find_bone(&"wing_arm_l")>=0 else 0):
        push_error("翼骨与碰撞采样不匹配 "+id)
        root3d.free()
        return false
    for wing in wings:
        if rig.find_bone(wing.root)<0 or wing.samples.is_empty():
            push_error("翼部采样无效 "+id)
            root3d.free()
            return false
    if chain.is_empty() != (rig.find_bone(&"tail_1")<0):
        push_error("尾骨与碰撞采样不匹配 "+id)
        root3d.free()
        return false
    for part in chain:
        if rig.find_bone(part.name)<0 or part.vector.size()!=3 or not is_finite(part.radius) or part.radius<=0.:
            push_error("尾部采样无效 "+id)
            root3d.free()
            return false
    library.set_meta("support",contact.support)
    for kind in ["ground","leap","vertical","prone","reverse"]:
        var reach: float=contact.get("reach",{}).get(kind,0.)
        if not is_finite(reach) or reach<=.05:
            push_error("缺少前伸距离 "+id+" / "+kind)
            root3d.free()
            return false
    library.set_meta("reach",contact.reach)
    var ok := library.get_animation_list().size()==(actions.size() if human else 1)
    var dest := "res://library/motions/"+id+".res"
    if ok:
        ok = ResourceSaver.save(library,dest,ResourceSaver.FLAG_COMPRESS)==OK
    print("MOTION_LIBRARY ",id," ",rig.get_bone_count()," ",library.get_animation_list().size()," ",ok)
    root3d.free()
    return ok
