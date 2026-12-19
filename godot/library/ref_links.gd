extends RefCounted
## REF02 source windows are one-based, 30 Hz. The fitted tracks are 60 Hz.
## Keep all public animation positions in seconds to avoid double retiming.
const FLOW=preload("res://library/flow_rules.gd")
const RULES=preload("res://library/links/humanoid.tres")
const Stride=preload("res://library/links/running_flip.gd")
const Choices=preload("res://library/motion_choices.gd")
const SideFlip=preload("res://library/side_flip.gd")
const SidePlan=preload("res://library/links/side_plan.gd")
const SOURCE:={&"ref_010":&"Run",&"ref_060":&"Jog",&"ref_002":&"Walk",&"ref_005":&"Back",
    &"ref_038":&"Climb",&"ref_017":&"Jump",&"ref_018":&"Fall"}
const TARGET:={KEY_SPACE:&"Jump",KEY_Q:&"FrontFlip",KEY_V:&"Roll",KEY_N:&"Slide",
    KEY_E:&"BackFlip",SideFlip.KEY:SideFlip.FAMILY,KEY_Y:&"Cartwheel",KEY_J:&"Dodge",KEY_C:&"Duck",KEY_Z:&"Crawl",KEY_F:&"Reach"}
const ENDING:={&"ref_053":&"Dodge",&"ref_054":&"Dodge",&"ref_065":&"SneakRoll",&"ref_062":&"StepUp",&"vault":&"Vault",&"run_vault":&"Vault",&"ref_034":&"Vault",
    &"wall":&"Mantle",&"mantle":&"Mantle",&"ledge_recover":&"Mantle",&"ref_042":&"Mantle",
    &"ref_063":&"Mantle",&"ref_064":&"Mantle",&"roll":&"Roll",&"run_roll":&"Roll",&"ref_045":&"Roll",
    &"landing_roll":&"Roll",&"ref_slide":&"Slide",&"ref_056":&"Cartwheel",&"ref_057":&"Cartwheel",
    &"frontflip":&"FrontFlip",&"run_frontflip":&"FrontFlip",&"backflip":&"BackFlip",&"run_backflip":&"BackFlip"}
var stride:=Stride.new()
var plant:=preload("res://library/links/plant.gd").new()
var opening:Dictionary={}
var last_entry:Dictionary={}
var last_exit:Dictionary={}
var waiting:=0
var _expiry:=0.
var _pending_origin:=&""
var _queued:=0
var _queued_side:=0
var _active:=false
var _blend:=.135

func clear() -> void:
    _queued=0
    waiting=0
    _expiry=0.
    opening.clear()
    last_entry.clear()
    last_exit.clear()
    finish()

func finish() -> void:
    plant.clear()
    _active=false
    _blend=.135
    stride.clear()

static func family(clip:StringName) -> StringName:
    if clip in Choices.FRONT:return &"FrontFlip"
    if clip in Choices.BACK:return &"BackFlip"
    if clip in SideFlip.TAKES:return SideFlip.FAMILY
    return ENDING.get(clip,&"")

static func pair(player:AnimationPlayer,dest:StringName) -> Dictionary:
    var current:=player.current_animation
    if current not in SOURCE:return {}
    var take:=player.get_animation(current)
    var loop:=take.loop_mode!=Animation.LOOP_NONE
    var count:=roundi(take.length*RULES.fps)+int(not loop)
    return RULES.window(SOURCE[current],dest,player.current_animation_position,count,loop)

static func nearest(player:AnimationPlayer,dest:StringName,frame:int) -> Dictionary:
    # In the responsive preset, reuse the nearest recorded support instead
    # of idling the button until the next window. Never seek the outgoing run.
    var source:StringName=SOURCE[player.current_animation]
    var count:=roundi(player.current_animation_length*RULES.fps)
    for n in range(1,1+ceili(count*.5)):
        for offset in [n,-n]:
            var index:=posmod(frame-1+int(offset),count)
            var match_at:Dictionary=RULES.window(source,dest,index/RULES.fps,count,true)
            if match_at.has("support"):
                match_at.request_frame=frame
                match_at.offset_frames=offset
                return match_at
    return {}

func request(a,dt:float) -> void:
    opening={}
    if not a.choices.chained or a._action!=&"" or not a.is_on_floor() or a._pose!=a.HEIGHT or a._takeoff>0.:
        waiting=0
        return
    if a._key!=0:
        waiting=0
        _expiry=RULES.input_expiry
    elif waiting!=0:
        if a._held==Vector3.ZERO or _pending_origin!=a._anim.current_animation:
            # A released key still deserves its standing flip.
            _expiry=0.
        a._key=waiting
    if a._key==KEY_F:
        opening=pair(a._anim,&"Vault")
        return
    var target:=&""
    if a._key==KEY_Q and a.choices.selected.front!="local":
        target=&"FrontFlipB" if a.choices.selected.front=="scissor" else &"FrontFlip"
    elif a._key==KEY_E and a.choices.selected.back=="company":
        target=&"BackFlip"
    if target==&"":
        waiting=0
        return
    _expiry-=dt
    var choice:=pair(a._anim,target)
    if a.choices.selected.links=="instant" and choice.get("wait",false):
        choice=nearest(a._anim,target,choice.frame)
    if choice.get("wait",false):
        if _expiry>0. and not a._held.is_zero_approx():
            waiting=a._key
            _pending_origin=a._anim.current_animation
            a._key=0
            return
        # Slower cycles on tall rigs can skip the opening by one tick.
        # Keep the input deadline and match the closest recorded leg.
        choice=nearest(a._anim,target,choice.frame) if not a._held.is_zero_approx() else {}
    waiting=0
    if not choice.is_empty():
        opening=choice
        opening.source=String(SOURCE[a._anim.current_animation])
        opening.target=String(target)
        opening.waited=maxf(0.,RULES.input_expiry-_expiry-dt)

func take(a,move:StringName,running:bool) -> StringName:
    if not a.choices.chained:return move
    if move in Choices.FRONT+Choices.BACK and opening.has("mirror"):
        var mirror:bool=opening.mirror
        if move in Choices.BACK:return Choices.BACK[int(mirror)]
        var slot:=4 if move.begins_with("ref_061") else 0
        return Choices.FRONT[slot+int(running)*2+int(mirror)]
    return move

# Reusing the reference arc on a retry must not reset the stride or
# consume another transition. The original request already did that.
func side_reference(a,move:StringName,flight) -> void:
    flight.side_lead=SidePlan.lead(move,a.choices.quick,a._ground_speed())
    var back:StringName=Choices.BACK[0]
    if a._anim.has_animation(back):
        flight.match_turn(a._anim.get_animation(back),a.choices.cells.turn_span(back))

func plan(a,move:StringName,flight) -> void:
    stride.clear()
    if move in SideFlip.COMPANY:
        side_reference(a,move,flight)
        return
    if not a.choices.chained or move not in Choices.FRONT+Choices.BACK:return
    var first:=int(opening.get("entry",1))
    var curve:=a._anim.get_animation(move) as Animation
    var span:Dictionary=a.choices.cells.turn_span(move)
    if span.is_empty():return
    var push:=float(span.first)/60.
    var strike:=float(span.limit)/60.
    flight.entry=clampf((first-1)/RULES.fps,0.,push-.05)
    if move not in Choices.FRONT or not move.contains("_flow"):return
    var forward:float=a.get_real_velocity().dot(a._facing)
    if a._exit_pace>0.:
        forward=maxf(forward,a.velocity.dot(a._facing))
    if forward<1.95:return
    stride.entry_speed=forward
    stride.start_frame=first-1
    stride.approach_time=push-flight.entry
    stride.weight=smoothstep(1.95,2.85,forward)
    var raw:PackedVector3Array=curve.get_meta("trajectory")
    var stock:float=(raw[span.limit]-raw[span.first]).length()/(strike-push)
    var ratio:=.88 if move.begins_with("ref_061") else .92
    stride.air_speed=lerpf(stock,forward*ratio,stride.weight)
    stride.approach_length=stride.approach_time*(forward+stride.air_speed)*.5
    stride.landing_side=0 if move.ends_with("_r") else 1
    stride.landing_at=strike
    stride.landing_speed=stride.air_speed
    stride.active=true
    flight.stride=stride

func entry_blend(a) -> float:
    return float(opening.get("blend",.135)) if a.choices.chained else _blend

func begin(a,move:StringName) -> void:
    _queued=0
    plant.clear()
    if a._flight and a._flight.side_lead:
        # Hold the recorded push foot through the shorter transition.
        # A brief release beyond push-off avoids snapping the knee back.
        var dir:Vector3=Vector3.UP.cross(a._facing)*a._flight._along.x
        var span:float=a._flight.plant_duration()/a._action_rate
        plant.start(a,SideFlip.plant_foot(move),false,dir,span+.05)
    _active=a.choices.chained
    if not _active:return
    if move not in Choices.FRONT+Choices.BACK:stride.clear()
    _blend=entry_blend(a)
    last_entry=opening.duplicate()
    last_entry.clip=String(move)
    last_exit={}
    if stride.active and a._flight:
        stride.landing_speed=a._flight.landing_speed()
        if opening.has("support"):
            plant.start(a,0 if opening.support=="L" else 1,false,a._facing,stride.approach_time)
    opening={}

func queue(a,dt:float,side:int) -> bool:
    if not _active:return false
    var kind:=family(a._action)
    if kind==&"":return false
    var cutoff:float=a._duration
    if stride.active and not stride.braking:
        cutoff=minf(cutoff,stride.landing_at)
    if a._key in TARGET and cutoff>0. and not a.roll_link.queued:
        var phase:float=a._elapsed/cutoff
        var remain:float=(cutoff-a._elapsed)/a._action_rate
        var permit:bool=RULES.can_chain(kind,TARGET[a._key],phase,remain) or FLOW.accepts(kind,a._key,phase,remain)
        if not permit and not a._held.is_zero_approx() and a._action in FLOW.RECOVERY:
            var moving_end:float=FLOW.RECOVERY[a._action]*cutoff
            if a._elapsed<=moving_end+dt:
                var seconds:float=(moving_end-a._elapsed)/a._action_rate
                var progress:float=a._elapsed/moving_end
                permit=RULES.can_chain(kind,TARGET[a._key],progress,seconds) or FLOW.accepts(kind,a._key,progress,seconds)
        if permit:
            _queued=a._key
            _queued_side=side
    return true

func ready(a,phase:float) -> bool:
    return _active and not stride.active and FLOW.moving_exit(a,phase)

func pace(kind:StringName) -> float:
    return float(FLOW.CARRY.get(kind,RULES.carry(kind)))

func handoff(a) -> void:
    if _active and (_queued or not a._held.is_zero_approx()) and family(a._action)!=&"" and last_exit.is_empty():
        var dest:="Idle"
        if not a._held.is_zero_approx():dest="Run" if a._sprint else ("Jog" if a._jog else "Walk")
        if _queued:dest=String(TARGET[_queued])
        last_exit={"from":str(a._action),"at":a._elapsed,"to":dest,"buffered":_queued!=0}
    if _queued:
        a._next_key=_queued
        a._next_side=_queued_side
        a._next_window=RULES.input_expiry
        _queued=0

func resume(a,dt:float) -> bool:
    if not _active or not stride.active or a._elapsed+.00001<stride.landing_at or a.roll_link.queued:
        return false
    if a._flight and a._flight.drop>0. and absf(a.global_position.y-a._start.y+a._flight.drop)>.025:
        return false
    if not _queued and a._held.dot(a._axis)<.46:
        stride.braking=true
        stride.brake_clock+=dt
        return false
    var pace:float=stride.landing_speed
    if stride.braking:
        pace*=stride.brake_factor(stride.brake_clock/maxf(.01,a._duration-stride.landing_at))
    if pace<.35 and not _queued:return false
    var gait:=&"Run" if a._sprint else (&"Jog" if a._jog else &"Walk")
    var clip:=&"run" if a._sprint else (&"ref_060" if a._jog else &"walk")
    if not _queued and gait==&"Run" and a.choices.cells.abut("land","stride")!="allowed":return false
    var strike:=stride.strike_frame(gait)
    var axis:Vector3=a._axis
    var old:String=a._action
    var queued:=_queued!=0
    var support:=stride.landing_side
    var stride_contact:float=stride.landing_at
    var rolling:=not stride.braking
    last_exit={"from":old,"at":a._elapsed,"to":str(TARGET[_queued] if queued else gait),
        "frame":strike,"speed":pace,"support":"左" if stride.landing_side==0 else "右"}
    handoff(a)
    # The impact was integrated above. Just settle onto the floor here,
    # without advancing the horizontal trajectory a second time.
    a._finish_action()
    a._jump=a.JUMP
    a._air_time=0.
    a.motor.settle()
    # A running landing can last a single contact tick. Preserve its source
    # marker even when the stride is already the only visible pose this frame.
    if a.is_on_floor():
        var contact:Dictionary=a.choices.cells.at(old,stride_contact)
        if contact.get("cell")=="land":last_exit.contact=contact
    a.velocity=axis*pace
    a._exit_pace=pace
    if not queued:
        if rolling:plant.start(a,support,true,axis,.18)
        a._bridge.capture(a._anim,.145 if old.begins_with("ref_043") else .18,false)
        var rate:float=pace/maxf(.01,float(a._anim.get_animation(clip).get_meta("speed_mps")))
        a._play(clip,"奔跑" if a._sprint else "慢跑" if a._jog else "行走",0.,clampf(rate,.5,1.35))
        var count:int=Stride.STRIKE[gait].max()
        var physical:float=(strike-1)/RULES.fps
        if SOURCE.get(a._anim.current_animation)!=gait:
            physical=a._anim.current_animation_length*(.5 if strike==count else 0.)
        a._anim.seek(physical,false)
        a._clip_tick=0.
    return true
