extends RefCounted
## Keep full precision for the verdict and round only for display and export.
## Frame numbers start at the command.
const Routes=preload("terrain_actions.gd")
const Observation=preload("terrain_observation.gd")
const Verdict=preload("terrain_verdict.gd")

static func _mm(m:float):
    return snappedf(m*1000.,.1) if is_finite(m) else null

static func _point(v:Vector3) -> Array:
    return [v.x,v.y,v.z]

static func _overrides(choices) -> Dictionary:
    var result:={}
    for k in choices.selected:
        if choices.selected[k]!=choices.COMPANY[k]:result[k]=choices.selected[k]
    return result

static func make(driver,lane:int,o:Observation,verdict:Dictionary) -> Dictionary:
    var c:=o.cmd
    var row:={"suite_id":driver.version.id,"body":driver.id,"hz":driver.hz,"variant":driver.variant,"slope_deg":snappedf(o.tilt,.1),
        "title":Routes.COMMANDS[c.move][0],"land":driver.hills.names[lane-1],
        "open":lane in Routes.OPEN and not driver.approach_wall.has(lane),
        "brake_trim_m":snappedf(o.brake_trim,.001),"entry_mps":snappedf(o.speed_before,.01),
        "pre_run":c.running_entry,"run_entry":o.had_run,"runup_ticks":c.lead,
        "jump_from_run":o.moving_jump if c.keycode==KEY_SPACE else null,"peak_offset_mm":_mm(o.max_shift),
        "foot_frames":o.feet_frames,"sample_mm":_mm(o.skin_contact),"cm":driver.height,"station":lane,
        "move":c.move,"result":verdict.result,"reason":verdict.reason,
        "clip":o.entry,"seen":o.seen.keys(),"horizontal_m":snappedf(o.dist,.001),"rise_m":snappedf(o.travel.y,.001),
        "peak_m":snappedf(o.overhead,.001),"time":snappedf(o.stamp,.001),"inverted":o.inverted,"settled":o.done,
        "min_mm":_mm(o.gap),"standing_mm":_mm(o.standing),
        "push_mm":_mm(o.launch),"push_ticks":o.launch_ticks,"land_mm":_mm(o.recovery),"land_ticks":o.recovery_ticks,
        "support_mm":_mm(o.planted),"support_frames":o.count_feet,"worst_s":snappedf(o.worst_time,.001),
        "toe_max_mps":snappedf(o.slip,.01),"joint_deg":snappedf(o.turn,.1),
        "effective":_overrides(driver.a.choices),"approach":o.approach,
        "trigger_clip":o.trigger_clip,"trigger_s":o.trigger_phase,"trigger_m":_point(o.home),"trigger_pose":o.entry_pose,
        "end_m":_point(o.home+o.travel),"events":o.frames,"sequence":o.sequence,
        "command_ticks":o.command_ticks,"observed_ticks":o.observed_ticks}
    if not o.window_end.is_empty():
        row.release=o.window_end.duplicate()
        for k in ["horizontal_m","rise_m","speed_mps"]:row.release[k]=snappedf(row.release[k],.001)
    if not o.request.is_empty():row.request=o.request
    if not driver.a.choices.cells.sources.is_empty():
        row.mix=_mix(driver.a.choices.cells,o)
    var follow:=Verdict.follow_up(o)
    if follow!="":row.follow_up=follow
    if o.entry in ["backflip","run_backflip"]:row.wrist_deg=snappedf(o.wrist_turn,.01)
    if driver.selected.has("seed"):
        var spawn:Vector3=driver.hills.starts[lane-1]
        row.station_seed=int(driver.selected.seed)
        if driver.approach_wall.has(lane):row.wall_ahead_m=snappedf(driver.approach_wall[lane],.001)
        row.start_xz_yaw=[spawn.x,spawn.z,rad_to_deg(spawn.y)]
    return row

static func _mix(cells,o:Observation) -> Dictionary:
    var actual:={}
    for step in o.parts_played:actual[step[1]]=true
    var missing:=[]
    var plan:=o.assembly
    for id in plan.get("parts",[]):
        var part:Dictionary=cells.library.parts[id]
        if cells.sources.has(part.action+"/"+part.cell) and not actual.has(id):missing.append(id)
    var status:="played"
    if plan.is_empty():status="not_started"
    elif plan.has("fallback"):status="fallback"
    elif not missing.is_empty():status="interrupted"
    return {"status":status,"configured":cells.sources.duplicate(),"plan":plan,"observed":o.parts_played,
        "missing":missing}

static func describe(row:Dictionary) -> String:
    var profile:="原身高" if not row.cm else "%d cm"%row.cm
    var choice:String="" if row.variant=="company" else "  "+row.variant
    var note:String="刹步缩短 %.2f m"%row.brake_trim_m if row.brake_trim_m>0. and not row.reason else row.reason
    if row.has("mix"):note+="  "+row.mix.status+"  "+row.mix.plan.get("fallback","")
    if row.pre_run:
        var pace:="助跑" if row.run_entry else "未到冲刺速度"
        note="%s · %d 帧 · %.2f m/s  %s"%[pace,row.runup_ticks,row.entry_mps,note]
    if row.has("release"):note+="  追加观察 %d 帧"%(row.observed_ticks-row.command_ticks)
    if row.get("follow_up","")=="blocked":note="后续输入受阻  "+note
    return "TRIAL %s %s  %02d %s  %s%s  %s  %.2f m  %s"%[row.body,profile,row.station,row.land,row.title,choice,
        Routes.RESULT_NAMES.get(row.result,row.result),row.horizontal_m,note]
