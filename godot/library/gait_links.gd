extends RefCounted
## Interruptible optical links run alongside physics. Starting, braking or
## changing one's mind never locks movement or defers a jump.
var _mirror:=preload("res://library/links/mirror_pose.gd").new()
var clip: StringName = &""
var _time := 0.0
var _duration := 0.0
var _from := 0.0
var _angle := 0.0
var _target := &""
var _curve: Array=[]
var _changing_gear := false

func match_stop(actor) -> void:
    if clip==&"run_stop_mirror" and actor.choices.chained and actor._anim.current_animation==&"ref_012":
        _mirror.apply(actor._anim.get_parent() as Skeleton3D)

func cancel() -> void:
    clip = &""
    _time = 0.0
    _curve=[]
    _changing_gear=false

func left_turn() -> bool:
    return _angle>0.

func rotating() -> bool:
    return clip.ends_with("_turn") or clip.begins_with("pivot_")

func yaw() -> float:
    return _from + _angle * smoothstep(0.0, 1.0, _time / _duration)

func steer(request: Vector3) -> Vector3:
    if _curve.is_empty() or request.normalized().dot(Vector3(sin(_from+_angle),0.,cos(_from+_angle)))<.6:
        return request
    var t:=clampf(_time/_duration,0.,1.)*(_curve.size()-1)
    var i:=mini(floori(t),_curve.size()-2)
    var bend:=lerpf(_curve[i][0],_curve[i+1][0],t-i)
    var pace:=lerpf(_curve[i][1],_curve[i+1][1],t-i)
    return Vector3.BACK.rotated(Vector3.UP,_from+_angle*bend)*request.length()*pace

# Both runs share speed, foot phase and the acceleration/braking records.
static func _gear(name: StringName) -> StringName:
    if name in [&"parkour_run",&"ref_010"]:
        return &"run"
    return &"walk" if name==&"ref_002" else name

func match_step(player: AnimationPlayer, base: StringName) -> StringName:
    var sample:=player.get_animation(base)
    if not sample.has_meta("entry_phase") or _gear(player.current_animation)!=StringName(sample.get_meta("incoming")):
        return base
    var phase:=player.current_animation_position/player.current_animation_length
    var distance:=absf(wrapf(phase-float(sample.get_meta("entry_phase")),-.5,.5))
    return StringName(base+"_mirror") if distance>.25 else base

func _start(actor, name: StringName, target: StringName) -> void:
    var anim: Animation = actor._anim.get_animation(name)
    _time = 0.0
    _duration = anim.length
    _target = target
    clip = name
    _curve=anim.get_meta("corner",[])
    _changing_gear=anim.has_meta("entry_phase")
    var blend:=.105 if _changing_gear else .075
    if actor.choices.quick and not _changing_gear and not name.begins_with("pivot_"):
        if name.ends_with("_turn"):
            _duration=minf(_duration,.245 if name.begins_with("run") else .205)
        elif name.contains("_stop"):
            _duration=minf(_duration,.23 if name.begins_with("run") else .155)
        else:
            _duration=minf(_duration,.21 if name.begins_with("run") else .15)
        blend=.052
    # The longer REF02 originals use their authored playback windows. The
    # body still obeys input every tick, even when the player interrupts.
    var entry:=0.
    if actor.choices.selected.starts=="company" and name in [&"run_start",&"run_stop",&"run_stop_mirror"]:
        _duration=.36 if name==&"run_start" else .46
        if name!=&"run_start" and actor.choices.chained:
            # R012 starts with the previous running stride. Keeping it while
            # compressing the entire take into .46 s makes the pelvis drop
            # in a single tick. Blend directly to its braking contact.
            entry=7./30.
        actor._bridge.capture(actor._anim,.17 if entry>0. else .10,false,entry>0. and actor._anim.current_animation==&"ref_011")
    if actor.choices.selected.turn=="company" and rotating():
        _duration=.33 if name.begins_with("pivot_") else .31
        actor._bridge.capture(actor._anim,.11,false)
    # Contact can still leave residual speed after the landing. A compressed
    # braking take should pick up the actual shoulder and wrist pose.
    if actor.choices.chained and name.begins_with("walk_stop") and actor.choices.original(actor._anim.current_animation)==&"jump_land":
        actor._bridge.capture(actor._anim,.105,false)
    if name==&"walk_start" and actor.choices.quick:
        # The animation player knows the idle take, but not the stance
        # correction left on top of it. Carry the actual load into step one.
        actor._bridge.capture(actor._anim,.115,false,true)
    var rate:=anim.length/_duration
    if entry>0.:
        rate*=1.-entry/actor._anim.get_animation(&"ref_012").length
    actor._play(name,anim.get_meta("title"),blend,rate)
    if entry>0.:actor._anim.seek(entry,false)

func update(actor, dt: float, previous: Vector3, direction: Vector3, speed: float, sprint: bool) -> bool:
    var player: AnimationPlayer = actor._anim
    var current := _gear(actor.choices.original(player.current_animation))
    var moving := speed > 0.045
    var released := direction.is_zero_approx()
    var was_running: bool = previous.length() >= actor.RUN_THRESHOLD
    var desired := &"run" if sprint else &"walk"
    if clip.begins_with("pivot_") and (not released or not actor.footwork.enabled):
        cancel()
    if actor.footwork.enabled and clip==&"" and current==&"idle" and released and not moving and not actor._route.braking:
        var angle:=angle_difference(actor._model.rotation.y,actor._yaw+PI)
        if absf(angle)>deg_to_rad(59.):
            _from=actor._model.rotation.y
            _angle=signf(angle)*PI*.5
            _start(actor,&"pivot_left" if angle>0. else &"pivot_right",&"idle")
    if rotating() and not released and direction.dot(Vector3(sin(_from+_angle),0.0,cos(_from+_angle)))<0.5:
        cancel()
    if actor.choices.quick and rotating() and released and not clip.begins_with("pivot_"):
        cancel()
    if not rotating():
        if _changing_gear and (released or desired!=_target):
            cancel()
        if not released and clip.contains("_stop"):
            cancel()
        if clip.ends_with("_start") and (not moving or desired!=_target):
            cancel()
        if not released and previous.length()>0.8 and direction.dot(previous.normalized()) < 0.30:
            _from = actor._model.rotation.y
            _angle = angle_difference(_from,atan2(direction.x,direction.z))
            if absf(_angle)>2.15:
                if not actor.choices.quick and actor.choices.selected.turn!="company":
                    _angle=fposmod(_angle,TAU)
                _start(actor,&"run_turn" if was_running else &"walk_turn",desired)
            elif absf(_angle)>1.05:
                var prefix: String="run_" if was_running else "walk_"
                _start(actor,StringName(prefix+("left_turn" if _angle>0. else "right_turn")),desired)
        elif released and previous.length() > 0.45 and not clip.contains("_stop"):
            var right: bool = not actor._left_leads()
            var name := &"walk_stop_mirror" if right else &"walk_stop"
            if was_running:
                name = &"run_stop" if right else &"run_stop_mirror"
            _start(actor,name,&"idle")
        elif moving and not released and clip == &"" and previous.length()<0.045 and current in [&"idle",&"look"]:
            _start(actor,&"run_start" if sprint else &"walk_start",desired)
        elif moving and not released and clip==&"" and current in [&"walk",&"run"] and current!=desired:
            var name:=match_step(player,&"walk_to_run" if sprint else &"run_to_walk")
            _start(actor,name,desired)
    if clip == &"":
        return false
    if _time + 0.00001 < _duration:
        _time = minf(_duration, _time + dt)
        if clip.begins_with("pivot_"):
            actor._facing=Vector3.BACK.rotated(Vector3.UP,yaw())
        return true
    var completed := clip
    cancel()
    if _target == &"idle" or released or not moving:
        actor._play(&"idle","站立",0.055)
        return true
    if _target != desired:
        return false
    var phase: float = player.get_animation(completed).get_meta("gait_phase")
    var recorded: float = player.get_animation(_target).get_meta("speed_mps")
    actor._play(_target,"奔跑" if sprint else "行走",0.0,speed / recorded)
    player.seek(phase * player.current_animation_length,false)
    return true
