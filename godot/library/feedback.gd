extends RefCounted
## K saves only the current game viewport and the pose coordinates listed
## below, never a desktop grab, input history, user name or external upload.
var pending := false
var rendering_sheet := false

func describe(scene) -> Dictionary:
    var actor = scene.get_node("Runner")
    var studio = scene.get_node("Studio")
    var profile: String=scene.body.get_meta("profile")
    var camera: Camera3D = scene.get_viewport().get_camera_3d()
    var anim: AnimationPlayer=studio.player if studio.active else actor._anim
    var sample: Dictionary={} if studio.active else actor.recent.current()
    var key: String=sample.get("clip",anim.current_animation)
    var seconds: float=anim.current_animation_position if anim.current_animation else 0.
    if sample:
        seconds=sample.at
    elif not studio.active and key.is_empty() and anim.assigned_animation:
        key=anim.assigned_animation
        seconds=anim.get_animation(key).length
    elif studio.active and studio.measuring:
        key=""
    var source: String=anim.get_animation(key).get_meta("source","") if key else ""
    var model: Node3D=studio.model if studio.active else scene.body
    var state: String="训练场"
    if studio.active:
        state="白模量体" if studio.measuring else "动作检视"
    elif actor.frozen:
        state="实机回看" if sample else "实机定格"
    var record:={
        "schema":1, "view":state, "tail_visible":scene.Avatar.with_tail and profile=="dragonkin" and not (studio.active and studio.measuring and studio._hide_parts), "profile":profile, "skeleton_visible":scene.view!=0,
        "motion_choices":actor.choices.selected.duplicate(),
        "height_m":actor.fit.height, "source_height_m":actor.fit.native, "collision_height_m":sample.get("collision_height",actor._capsule.height),
        "course":"mountain" if actor.mountain else "REF02" if actor.office else "lab",
        "entry":sample.get("entry",actor.ref_links.last_entry).duplicate(),
        "exit":sample.get("exit",actor.ref_links.last_exit).duplicate(),
        "body_sha256":anim.get_animation_library(&"").get_meta("body_sha256"),
        "catalog_sha256":anim.get_animation_library(&"").get_meta("catalog_sha256"),
        "motion_code":anim.get_animation(key).get_meta("code","") if key else "",
        "motion_title":anim.get_animation(key).get_meta("title","") if key else "",
        "clip":key, "clip_seconds":seconds, "clip_frame_60hz":roundi(seconds*60.) if key else null,
        "source":source,"time_scale":Engine.time_scale,"physics_hz":Engine.physics_ticks_per_second,
        "model_xyz_m":_array(model.global_position),"model_yaw_degrees":model.global_rotation_degrees.y,
        "expression":model.get_meta("expression").describe(),
        "camera_xyz_m":_array(camera.global_position),"camera_euler_degrees":_array(camera.global_rotation_degrees),
    }
    if studio.active:
        record.portrait=studio.portrait
        if studio.measuring:
            record.extensions=studio.profile=="dragonkin" and not studio._hide_parts
            record.tail_pose="idle:0" if record.extensions and studio.Avatar.with_tail else ""
        else:
            record.merge({"selected":studio.selected,"timeline_seconds":studio.at,
                "timeline_frame_60hz":roundi(studio.at*60.),"obstacle_visible":studio._show_feature})
    else:
        var flip:Dictionary=actor.recent.last_flip()
        if not flip.is_empty():record.last_flip=flip
        var wall:Array=actor.recent.wall_sequence()
        if not wall.is_empty():record.wall_sequence=wall
        if actor.office:record.station=actor.station
        if actor.mountain:record.terrain=actor.mountain.names[actor.station-1]
        record.merge({"movement":actor.recent.movement().duplicate(),
            "action":sample.get("action",actor.action_label),
            "speed_mps":sample.get("speed",actor.speed_mps),"seconds_before_pause":actor.recent.age(),
            "facing_mode":sample.get("facing_mode",actor.footwork.enabled),
            "controller_xyz_m":_array(sample.get("origin",actor.global_position))})
    return record

func _array(value: Vector3) -> Array:
    return [value.x,value.y,value.z]

func _folder() -> String:
    # Project checkout first for local development. In an exported game the
    # packed project is read-only, so save next to its other per-user data.
    if OS.has_feature("editor"):
        var local:=ProjectSettings.globalize_path("res://../feedback").simplify_path()
        if DirAccess.make_dir_recursive_absolute(local)==OK:
            return local
    var user:=ProjectSettings.globalize_path("user://feedback")
    return user if DirAccess.make_dir_recursive_absolute(user)==OK else ""

func export_views(scene) -> void:
    var studio=scene.get_node("Studio")
    if rendering_sheet or not studio.active or not studio.measuring:
        return
    var ui=scene.get_node("HUD")
    var folder:=_folder()
    if folder.is_empty() or DisplayServer.get_name()=="headless":
        ui.notice("三视图需要图形窗口和可写目录")
        return
    rendering_sheet=true
    var tag:=Time.get_datetime_string_from_system().replace(":","").replace("T","_")
    var name: String="%s_%s_views"%[tag,studio.profile]
    var dest:=folder.path_join(name)
    var suffix:=0
    while DirAccess.dir_exists_absolute(dest):
        suffix+=1
        dest=folder.path_join(name+"_"+str(suffix))
    var board:=preload("res://library/turnaround.gd").new()
    scene.add_child(board)
    var ok: bool=await board.save_views(studio.profile,not studio._hide_parts,dest)
    board.queue_free()
    if ok:
        ui.notice("已导出  feedback / "+dest.get_file()+"    正侧背三张透明图和一张量体图")
    else:
        ui.notice("三视图导出未完成，请检查目录和模型版本")
    rendering_sheet=false

func save(scene) -> void:
    if pending:
        return
    var ui=scene.get_node("HUD")
    if DisplayServer.get_name()=="headless":
        ui.notice("无图形窗口，未保存截图")
        return
    pending=true
    ui.notice("")
    await RenderingServer.frame_post_draw
    var record:=describe(scene)
    var folder:=_folder()
    var root: Viewport=scene.get_viewport()
    var shot: Image=root.get_texture().get_image()
    if folder.is_empty() or not shot or shot.is_empty():
        ui.notice("当前画面无法保存")
        pending=false
        return
    var stamp:=Time.get_datetime_string_from_system().replace(":","").replace("T","_")
    var name: String="%s_%s_%s"%[stamp,record.profile,record.clip if record.clip else "rest"]
    var base:=folder.path_join(name)
    var suffix:=0
    while FileAccess.file_exists(base+".png") or FileAccess.file_exists(base+".json"):
        suffix+=1
        base=folder.path_join(name+"_"+str(suffix))
    if shot.save_png(base+".png")!=OK:
        ui.notice("无法写入截图，请检查剩余空间")
    else:
        record.image=base.get_file()+".png"
        var data:=FileAccess.open(base+".json",FileAccess.WRITE)
        if data:
            data.store_string(JSON.stringify(record,"  ")+"\n")
            data.close()
            ui.notice("已保存到 "+("user://feedback" if folder==ProjectSettings.globalize_path("user://feedback") else "项目的 feedback 目录")+"    "+base.get_file())
        else:
            ui.notice("已保存图片，动作记录写入失败")
    pending=false
