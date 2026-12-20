extends RefCounted
## Observe the controller once after each tick. Never send input here.
## Keep physical contacts, animation markers and chosen clips distinct.
const Routes=preload("terrain_actions.gd")
const Command=preload("terrain_input.gd")
var cmd:Command
var ready:bool
var speed_before:float
var had_run:bool
var approach:Array
var trigger_clip:String
var trigger_phase:float
var home:Vector3
var tilt:float
var upright:Quaternion
var moving_jump:=false
var inverted:=false
var airborne:=false
var shortened:=false
var brake_trim:=0.
var fixed:=false
var catch_edge:=false
var seeking:=false
var chain:=false
var promised:=Vector3.INF
var rolling:=false
var grip_hint:=""
var max_shift:=0.
var skin_contact:=INF
var feet_frames:=0
var rejected:=""
var linked:=""
var contact:=""
var entry:=""
var gap:float=INF
var standing:=0.
var planted:=0.
var overhead:=0.
var turn:=0.
var slip:=0.
var last_toe:=[Vector3.ZERO,Vector3.ZERO]
var last_contact:=[false,false]
var contact_tick:=-2
var count_feet:=0
var launch:=0.
var recovery:=0.
var launch_ticks:=0
var recovery_ticks:=0
var wrist_turn:=0.
var last_hand:Array[Quaternion]=[]
var stamp:=0.
var worst_time:=-1.
var finish_time:=0.
var moved:=false
var assembly:Dictionary={}
var parts_played:=[]
var frames:={}
var sequence:Array=[]
var seen:Dictionary
var request:Dictionary
var grounded:bool
var done:bool
var hanging:bool
var pose_ok:=true
var speed:float
var travel:Vector3
var dist:float
var command_ticks:int
var observed_ticks:int
var window_end:Dictionary={}
var entry_pose:Dictionary={}
var drift:=INF
var _was_air:=false

func _init(input:Command,prepared:bool):
    cmd=input
    ready=prepared

func begin(driver):
    var a=driver.a
    var sk:Skeleton3D=driver.sk
    approach=driver.seen.keys()
    trigger_clip=a._anim.current_animation
    trigger_phase=a._anim.current_animation_position
    home=a.global_position
    tilt=rad_to_deg(acos(clampf(a.get_floor_normal().y,-1.,1.)))
    speed_before=a.speed_mps
    had_run=cmd.running_entry and a._is_running() and speed_before>.1
    entry_pose={"on_floor":a.is_on_floor(),"yaw":a._yaw,"pose":a._pose,
        "feet":[a.footing.contact[0],a.footing.contact[1]]}
    upright=_rotation(sk,driver.pelvis)
    if cmd.keycode==KEY_E:
        for bone in driver.hands:last_hand.append(_rotation(sk,bone))

static func _rotation(sk:Skeleton3D,bone:int) -> Quaternion:
    return (sk.global_basis*sk.get_bone_global_pose(bone).basis).get_rotation_quaternion().normalized()

# Near rest a float dot product rounds to one. Extract the small rotation
# from the vector part instead. Changing the quaternion sign must not turn
# a stationary frame into a 360 degree step.
static func rotation_degrees(previous:Quaternion,current:Quaternion) -> float:
    var q:=previous.inverse()*current
    return 2.*rad_to_deg(atan2(Vector3(q.x,q.y,q.z).length(),absf(q.w)))

static func active(a) -> bool:
    return a._action!=&"" or a._takeoff>0. or not a.is_on_floor() or a._carry_fall or a.air_link.active or a.surfaces.grip.pending()

func _history(a,dt:float):
    if not a.recent.has_event():return
    a.recent.record(a,dt)
    var note:Dictionary=a.recent.last_flip()
    # Only event frames are captured in this driver. Use the actual input
    # clock for comparisons instead of the sparse replay age.
    note.erase("seconds_ago")
    request=note
    brake_trim=note.get("brake_trim_m",brake_trim)
    contact=note.get("exit",contact)
    fixed=note.get("in_place",fixed)
    if note.has("matched_turn"):shortened=not note.matched_turn

func _skeleton(driver,i:int,measuring:bool):
    var a=driver.a
    var sk:Skeleton3D=driver.sk
    var hz:int=driver.hz
    # The motor can come to a stop against a panel a tick before E.
    # Check the wrist in world space across the actual handoff.
    if stamp<.24 and not last_hand.is_empty() and entry in ["backflip","run_backflip"]:
        for hand in 2:
            var rot:=_rotation(sk,driver.hands[hand])
            wrist_turn=maxf(wrist_turn,rad_to_deg(rot.angle_to(last_hand[hand])))
            last_hand[hand]=rot
    var hip:=sk.get_bone_global_pose(driver.pelvis)
    inverted=inverted or sk.get_bone_global_pose(driver.head).origin.y<hip.origin.y-.09*a.fit.ratio
    var now:Quaternion=(sk.global_basis*hip.basis).get_rotation_quaternion().normalized()
    turn=maxf(turn,rotation_degrees(upright,now))
    upright=now
    var below:Vector2=a.footing.gap
    if is_finite(below.x):
        feet_frames+=1
        skin_contact=minf(skin_contact,a.footing.body_gap)
        gap=minf(gap,minf(below.x,below.y))
        if not measuring:return
        var name:=cmd.move
        var recorder=driver.recorder
        if stamp>.18 and name=="idle":standing=maxf(standing,maxf(below.x,below.y))
        # Use the recorded contact markers, leaving the immediate
        # toe-off and first touch to the capture. Never pin a swing.
        var jump:bool=not a.choices.cells.sources.is_empty() and name in ["jump","air_q"] and a.is_on_floor()
        var flip:bool=name in Routes.PLANTED and a._flight and not a._flight.grounded
        if jump or flip:
            var low:=minf(below.x,below.y)
            if (flip and a._elapsed<=a._flight.push-.025 and not cmd.running_entry) or (jump and a._takeoff>0.):
                launch=maxf(launch,low)
                launch_ticks+=1
                if recorder.stream:recorder.info.loaded.push.append(recorder.info.frames-1)
            elif (flip and a._elapsed>=a._flight.touch+.025) or (jump and a._landing>0.):
                recovery=maxf(recovery,low)
                recovery_ticks+=1
                if recorder.stream:recorder.info.loaded.land.append(recorder.info.frames-1)
        if name in Routes.STEPS and stamp>.20 and a.is_on_floor() and a.speed_mps>.15:
            var low:=minf(below.x,below.y)
            if low>planted:
                planted=low
                worst_time=stamp
            count_feet+=1
            if recorder.stream:recorder.info.loaded.step.append(recorder.info.frames-1)
            for leg in 2:
                var pressed:bool=a.footing.contact[leg]>.92 and below[leg]<.016
                var toe:=sk.to_global(sk.get_bone_global_pose(driver.toes[leg]).origin)
                if pressed and last_contact[leg] and contact_tick==i-1:
                    var prior:Vector3=last_toe[leg]
                    slip=maxf(slip,(toe-prior).slide(Vector3.UP).length()*hz)
                last_contact[leg]=pressed
                last_toe[leg]=toe
            contact_tick=i

# These are the first frames of observed events, relative to the command.
# A planned touchdown on the animation is not an is_on_floor() sample.
func _events(a,i:int,code:int):
    var current:String=a._anim.current_animation
    if sequence.is_empty() or sequence[-1][1]!=current:sequence.append([i,current])
    if i>0 and code:frames.follow=i
    if not frames.has("move") and travel.length()>.001:frames.move=i
    if not frames.has("action") and a._action!=&"":frames.action=i
    if not frames.has("launch") and a._takeoff>0.:frames.launch=i
    if not grounded and not frames.has("off_floor"):frames.off_floor=i
    if grounded and _was_air and not frames.has("floor_again"):frames.floor_again=i
    _was_air=not grounded
    if inverted and not frames.has("inverted"):frames.inverted=i
    if a.roll_link.queued and not frames.has("queued"):frames.queued=i
    if rolling and not frames.has("roll"):frames.roll=i
    if seeking and not frames.has("seek"):frames.seek=i
    if not rejected.is_empty() and not frames.has("blocked"):frames.blocked=i
    if not linked.is_empty() and not frames.has("link_reason"):frames.link_reason=i
    if chain and not frames.has("linked"):frames.linked=i
    if a._flight and not a._flight.grounded:
        if a._elapsed>a._flight.push and not frames.has("push_end"):frames.push_end=i
        if a._elapsed>=a._flight.touch and not frames.has("clip_touch"):frames.clip_touch=i
    if (moved or rejected!="") and done and not frames.has("inactive"):frames.inactive=i
    if not window_end.is_empty() and grounded and not frames.has("after_release_floor"):
        frames.after_release_floor=i

func _part_event(a,i:int):
    if not a.assembly.decision.is_empty():assembly=a.assembly.decision
    var clip:String=a._anim.current_animation
    var cell:Dictionary=a.choices.cells.at(clip,a._anim.current_animation_position)
    if cell.is_empty() or cell.cell=="whole":return
    var id:String=a.choices.cells.library.per_clip[clip][cell.cell]
    if not a.assembly.current.is_empty():id=a.assembly.current.id
    if parts_played.is_empty() or parts_played[-1][1]!=id:parts_played.append([i,id])

func sample(driver,i:int,code:int,measuring:=true):
    var a=driver.a
    stamp=i*driver.dt
    observed_ticks=i+1
    if measuring:command_ticks=observed_ticks
    grounded=a.is_on_floor()
    hanging=a.surfaces.grip.holding or (a.practice.active and a._action==a.practice.CLING)
    done=not active(a)
    moved=moved or not done
    travel=a.global_position-home
    dist=travel.slide(Vector3.UP).length()
    speed=a.speed_mps
    if cmd.keycode==KEY_SPACE and a.air_link.armed and a._jump!=a.JUMP:moving_jump=true
    rolling=rolling or a._action==&"landing_roll"
    if Routes.uses_hands(cmd.move) and not a.surfaces.terrain.reason.is_empty():grip_hint=a.surfaces.terrain.reason
    max_shift=maxf(max_shift,a.practice._retreat.length())
    _history(a,driver.dt)
    airborne=airborne or not grounded
    if entry.is_empty() and a._action!=&"":entry=a._action
    if a._blocked>0.:rejected=a._obstruction if not a._obstruction.is_empty() else "动作空间不足"
    catch_edge=catch_edge or a.practice.active or a.surfaces.active
    seeking=seeking or a.surfaces.grip.pending()
    if cmd.move=="air_e" and a.air_link.active and not chain:promised=a.air_link.landing
    chain=chain or a.air_link.active
    if a.air_link.reason!="":linked=a.air_link.reason
    overhead=maxf(overhead,a.position.y-home.y)
    _skeleton(driver,i,measuring)
    _events(a,i,code)
    if not a.choices.cells.sources.is_empty():_part_event(a,i)
    if cmd.move in Routes.CROUCH:pose_ok=a._pose==a.DUCK
    elif cmd.move in Routes.PRONE:pose_ok=a._pose==a.PRONE
    elif cmd.move in ["rise_duck","rise_crawl"]:pose_ok=a._pose==a.HEIGHT
    if done:finish_time+=driver.dt
    else:finish_time=0.
    if finish_time>.20 and moved and not frames.has("stable"):frames.stable=i

func discrete_finished() -> bool:
    return hanging or (finish_time>.20 and (moved or rejected!="")) or (not moved and stamp>.6)

func release():
    # Preserve the last measured speed and displacement. Extra ticks after
    # releasing the controls must not make a successful walk look stopped.
    window_end={"ticks":command_ticks,"horizontal_m":dist,"rise_m":travel.y,
        "speed_mps":speed,"airborne":not grounded,"clip":sequence[-1][1]}

func finish(driver):
    seen=driver.seen.duplicate()
    if cmd.move=="air_e" and chain:
        drift=(promised-driver.a.global_position).slide(Vector3.UP).length()
