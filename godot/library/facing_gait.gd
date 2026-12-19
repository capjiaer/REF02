extends RefCounted
## Optional camera-facing movement. The base clips already contain the
## backwards and lateral foot placement. Use the recorded diagonal and
## lateral prone cycles, sharing residual crouch yaw across the spine.
const CLIPS := [&"strafe_left",&"strafe_right",&"walk_back",&"crouch_left",&"crouch_right",&"crouch_back"]
const DIAGONALS := [&"ref_006",&"ref_007",&"ref_008",&"ref_009"]
const CRAWLS := [&"ref_030",&"ref_031"]
# Both speeds refer to the same forward walk, regardless of which take
# the user picked for display. Keep recorded speeds as stride lengths.
const SNEAK_RATIO := .80
const CRAWL_RATIO := .70
const LOW_STEPS := [&"crouch_walk",&"crouch_left",&"crouch_right",&"crouch_back"]
const PRONE_STEPS := [&"crawl",&"crawl_back"]+CRAWLS
const PRONE_LOOPS := PRONE_STEPS+[&"ref_027"]
const SUPPORT_JOINTS := [&"upperarm_l",&"upperarm_r",&"lowerarm_l",&"lowerarm_r",&"hand_l",&"hand_r",
    &"thigh_l",&"thigh_r",&"calf_l",&"calf_r"]
const STEP_JOINTS := [&"thigh_l",&"thigh_r",&"calf_l",&"calf_r",&"foot_l",&"foot_r"]
const PHASES:=36
const LEVEL_TIME := .32
const SPINE := [&"spine_01",&"spine_02",&"spine_03",&"neck_01",&"head"]
const WEIGHTS := [.17,.20,.23,.24,.16]

var enabled := false
var stride := &""
var facing := Vector3.FORWARD
var _turn := 0.
var _offset := 0.
var _incoming_speed := 0.
var _remaining := 0.
var _level := &""

func reset() -> void:
    stride=&""
    _turn=0.
    _offset=0.
    _level=&""
    _remaining=0.

func target_speed(player: AnimationPlayer,clip: StringName) -> float:
    if clip in LOW_STEPS or clip in PRONE_STEPS:
        var walk:float=player.get_animation(&"walk").get_meta("speed_mps")
        return walk*(SNEAK_RATIO if clip in LOW_STEPS else CRAWL_RATIO)
    return player.get_animation(clip).get_meta("speed_mps")

# Choose the nearest point in the incoming cycle without seeking the live
# player. Contact order differs between signed crawl directions and banks.
static func support_phase(player:AnimationPlayer,clip:StringName,legs_only:=false) -> float:
    var rig:=player.get_parent() as Skeleton3D
    var motion:=player.get_animation(clip)
    var tracks:=PackedInt32Array()
    var pose:Array[Quaternion]=[]
    for key in (STEP_JOINTS if legs_only else SUPPORT_JOINTS):
        var bone:=rig.find_bone(key)
        var track:=motion.find_track(NodePath(".:"+str(key)),Animation.TYPE_ROTATION_3D)
        if bone>=0 and track>=0 and motion.track_get_key_count(track)>0:
            tracks.append(track)
            pose.append(rig.get_bone_pose_rotation(bone).normalized())
    var phase:=0.
    var best:=INF
    for k in PHASES:
        var u:=k/float(PHASES)
        var dist:=0.
        for j in tracks.size():
            var sample:=motion.rotation_track_interpolate(tracks[j],u*motion.length)
            dist+=1.-absf(sample.dot(pose[j]))
        if dist<best:
            best=dist
            phase=u
    return phase

func change_level(player: AnimationPlayer,choices,speed:float) -> bool:
    # Both halves have the same ordering and start on the same foot.
    # Transfer the cycle phase while crossing to a new support height.
    var index:=CLIPS.find(stride)
    if index<0 or choices.original(player.current_animation)!=stride:
        return false
    _incoming_speed=speed
    stride=CLIPS[(index+3)%CLIPS.size()]
    _level=stride
    _remaining=LEVEL_TIME
    return true

func pace(clip: StringName,target: float,dt: float) -> float:
    if _remaining<=0.:
        return target
    if clip!=_level:
        _remaining=0.
        return target
    _remaining=maxf(0.,_remaining-dt)
    return lerpf(target,_incoming_speed,smoothstep(0.,LEVEL_TIME,_remaining))

func blend_time() -> float:
    return LEVEL_TIME if _remaining>0. else .14

func choose(x: int,z: int,yaw: float,direction: Vector3,crouched: bool,prone: bool,auto_face:=false) -> void:
    stride=&""
    facing=direction
    _turn=0.
    if not (enabled or auto_face) or direction.is_zero_approx():
        return
    var forward:=Vector3.FORWARD.rotated(Vector3.UP,yaw)
    if prone:
        if not z:
            stride=CRAWLS[0 if x<0 else 1]
            facing=forward
        return
    if x and z and not crouched:
        stride=DIAGONALS[(2 if z>0 else 0)+(1 if x>0 else 0)]
        facing=forward
        return
    if z>0:
        stride=&"crouch_back" if crouched else &"walk_back"
        facing=-direction
    elif not z:
        if crouched:
            stride=&"crouch_left" if x<0 else &"crouch_right"
        else:
            stride=&"strafe_left" if x<0 else &"strafe_right"
        facing=forward
    _turn=facing.signed_angle_to(forward,Vector3.UP)

func turn_spine(rig: Skeleton3D,dt: float,grounded: bool) -> void:
    # A fresh pose has just been evaluated by AnimationPlayer. Never carry
    # a partial adjustment over to a planted hand, a jump, or a roll.
    if not grounded:
        _offset=0.
        return
    _offset=lerpf(_offset,_turn,1.-exp(-17.*dt))
    if absf(_offset)<.0001:
        _offset=0.
        return
    for i in SPINE.size():
        var bone:=rig.find_bone(SPINE[i])
        if bone==-1:
            continue
        var parent:=rig.get_bone_parent(bone)
        var up:=(rig.get_bone_global_pose(parent).basis.inverse()*Vector3.UP).normalized()
        var twist:=Quaternion(up,_offset*float(WEIGHTS[i]))
        rig.set_bone_pose_rotation(bone,(twist*rig.get_bone_pose_rotation(bone)).normalized())
