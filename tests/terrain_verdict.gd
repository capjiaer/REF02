extends RefCounted
## A verdict consumes finished observations, never a scene or a raycast.
## Unexpected outcomes (missed, no_turn, unfinished) intentionally have
## no entry in RESULT_NAMES: they fail the run instead of inflating coverage.
const Routes=preload("terrain_actions.gd")
const Observation=preload("terrain_observation.gd")

static func _out(result:String,reason:="") -> Dictionary:
    return {"result":result,"reason":reason}

static func decide(o:Observation) -> Dictionary:
    var cmd:=o.cmd
    if not o.ready:return _out("missed","预备姿态没有完成")
    if o.hanging:return _out("grip")
    if not o.done or (not o.window_end.is_empty() and o.finish_time<=.20):
        return _out("unfinished","观察结束时仍未恢复")
    if o.catch_edge:return _out("mount" if o.travel.y>.12 else "unfinished")
    if o.seeking:return _out("seek")
    if o.contact!="" and o.contact!="落地收步":
        return _out("fall" if o.contact=="转入自由下落" else "impact",o.contact)
    if not o.rejected.is_empty():return _out("blocked",o.rejected)
    if Routes.uses_hands(cmd.move):
        return _out("no_target" if o.grip_hint.is_empty() else "unreachable",o.grip_hint)
    if o.window_end.get("airborne",false):
        if not o.frames.has("after_release_floor"):return _out("unfinished","离开支撑后没有触地证据")
        return _out("fall","松键时仍在空中，随后落地")
    if cmd.mode=="roll_link" and not o.rolling:return _out("link_missed","未接入落地滚翻")
    if cmd.mode in ["link","run_link"] and not o.chain:return _out("link_missed",o.linked)
    if cmd.move in ["leap","jump"] and not o.airborne:return _out("missed")
    if not o.pose_ok:return _out("missed")
    if cmd.move=="dance" and not o.seen.has("ref_055"):return _out("missed")
    var speed:float=o.window_end.get("speed_mps",o.speed)
    var dist:float=o.window_end.get("horizontal_m",o.dist)
    if cmd.move=="brake" and speed>.04:return _out("unfinished")
    if cmd.staying and cmd.move not in ["idle","brake"] and (dist<.20 or speed<.04):
        return _out("stopped")
    if not cmd.staying and not o.moved:return _out("missed")
    if (cmd.keycode in [KEY_Q,KEY_E,KEY_X,KEY_Y,KEY_I,KEY_U] or o.chain) and not o.inverted:
        return _out("no_turn")
    if o.contact=="落地收步":return _out("braked")
    if o.fixed:return _out("stationary")
    if o.shortened:return _out("short")
    return _out("done")

# Do not infer follow-up presses or roll acceptance from unique clip names.
static func follow_up(o:Observation) -> String:
    if o.cmd.mode not in ["roll_link","link","run_link","grab_jump"]:return ""
    if not o.frames.has("follow"):return "not_sent"
    if o.rolling or o.chain or o.catch_edge:return "entered"
    if o.frames.get("blocked",-1)>=o.frames.follow:return "blocked"
    return "missed"

static func check(o:Observation,row:Dictionary,standard:bool,edge:int,expect:Callable):
    var name:=o.cmd.move
    var lane:int=row.station
    var outcome:String=row.result
    var cap:=maxf(50.,3000./row.hz)
    expect.call(outcome in Routes.RESULT_NAMES,"异常结束 "+outcome+" "+row.reason)
    if o.entry in ["backflip","run_backflip"]:
        expect.call(o.wrist_turn<cap,"后翻切入时手腕突转 "+str(o.wrist_turn))
    if row.open and not Routes.uses_hands(name):
        expect.call(outcome in ["done","short"],"开阔区域未完成 "+outcome)
        if o.cmd.running_entry:
            expect.call(o.had_run,"开阔区域没有助跑")
            if o.cmd.keycode==KEY_SPACE:expect.call(o.moving_jump,"开阔区域跑跳退回原地")
    if o.fixed:expect.call(o.dist<.035 and o.inverted,"原地翻漂移")
    if name in Routes.SIDE_INPUTS and o.request.has("side"):
        var side:Dictionary=o.request.side
        expect.call(side.direction==o.cmd.x,"侧翻候选反向")
        if not side.rejected.is_empty():
            expect.call(o.request.long_obstruction==side.rejected[0].reason,"丢失第一条侧翻受阻原因")
        if outcome in ["short","done","stationary"]:
            expect.call(side.has("arc") and side.has("entry_frame"),"未记录侧翻路线")
            expect.call(side.arc.begins_with("hold_")==o.fixed,"原地候选与执行不符")
            if side.get("lead_frames",0)>0:
                expect.call(side.plant==int(o.cmd.x>0),"侧翻支撑脚错误")
    if lane in Routes.LEDGES and (name=="jump_f" or lane==16):
        expect.call(outcome in ["mount","grip"],"可达台沿未响应")
    if name=="idle":expect.call(o.standing<.015 and is_finite(o.gap),"静止脚底离地")
    expect.call(o.gap>-.003,"脚底穿模 "+str(o.gap))
    if (name in Routes.PLANTED or row.has("mix")) and outcome in ["done","short","stationary","braked"]:
        if o.launch_ticks:expect.call(o.launch<.024,"起跳支撑脚离地 "+str(o.launch))
        if o.recovery_ticks:expect.call(o.recovery<.024,"落地支撑脚离地 "+str(o.recovery))
    if name in Routes.STEPS:
        if row.open:expect.call(o.count_feet>0,"支撑脚没有采样")
        if o.count_feet:expect.call(o.planted<.024,"支撑脚浮空 "+str(o.planted))
    if name=="front_roll" and row.get("follow_up","") in ["entered","blocked"]:
        var events:Array=o.request.get("roll_link",[])
        expect.call(events.size()>=2 and events[0].stage=="queued" and events[-1].stage==row.follow_up,
            "滚翻排队和接入记录不一致")
        if row.follow_up=="blocked":
            expect.call(o.inverted and not o.rolling and o.done,"无法接滚翻时应完成前翻并恢复")
    if name=="air_e" and outcome=="done":
        expect.call(o.drift<.003,"垂直跳接后翻的落脚预测偏差 %.1f 毫米"%[o.drift*1000.])
    if standard and row.variant=="company" and ((lane==21 and name=="front") or (lane==23 and name=="back")):
        var wall:Dictionary=o.request.get("grip_check",{})
        expect.call(outcome=="seek" and o.airborne and o.done and not o.catch_edge,"两墙交线未试抓后落稳")
        expect.call(wall.get("confirmed",false) and wall.get("shared_edge",false),"交线没有复核到同一接触面")
    if name=="slide" and not row.has("station_seed"):
        if lane==28:expect.call(outcome=="done" and o.dist>3.4,"背向内角未能滑出")
        if lane in [12,27]:expect.call(outcome=="blocked" and o.dist<.05,"滑铲穿过正前方高墙")
    # Arbitrary nearby poses and custom approaches can encounter another obstacle.
    if name in Routes.AIR_AND_SIDE and lane!=edge and standard:
        if name in Routes.AIR_INPUTS:
            expect.call(outcome=="done" and o.inverted and o.done,"跳接失败 "+outcome)
        else:
            expect.call(o.request.has("side"),"固定侧翻样本缺少规划记录")
            expect.call(outcome in ["done","short","stationary"] and o.inverted and o.done,"侧翻没有完成 "+outcome)
    expect.call(o.turn<cap,"收势瞬间扭转 "+str(o.turn))
