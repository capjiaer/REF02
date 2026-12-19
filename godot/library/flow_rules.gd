extends RefCounted
## Supplements REF02's 15 stock exits. The original windows and recorded
## takeoffs are never rewritten. The destination still performs its own
## space, support and stance checks in the controller.
# Releasing an existing grip leaves the hands close to the wall. Join
# R036 after the initial airborne arm swing, in one-based 30 Hz frames.
const REGRAB:={"entry":18,"blend":.21,"support":"hands","source":"release"}
const MORE:={
    &"Vault":[KEY_E,KEY_X,KEY_J,KEY_C],
    &"Mantle":[KEY_C,KEY_J],
    &"Roll":[KEY_N,KEY_E,KEY_X,KEY_J,KEY_C,KEY_F],
    &"Slide":[KEY_Q,KEY_J,KEY_C,KEY_F],
    &"FrontFlip":[KEY_N,KEY_J,KEY_C],
    &"BackFlip":[KEY_V,KEY_J,KEY_C],
    &"Cartwheel":[KEY_Q,KEY_V,KEY_J],
    &"Aerial":[KEY_V,KEY_J],
    &"Dodge":[KEY_SPACE,KEY_Q,KEY_E,KEY_V,KEY_N,KEY_C],
    &"SneakRoll":[KEY_SPACE,KEY_C,KEY_Z],
    &"StepUp":[KEY_SPACE,KEY_V,KEY_C],
}
# Earliest supported recovery on the fitted version of each take. Only
# release a held stride. At rest the complete authored ending still plays.
const RECOVERY:={
    &"ref_045":.824, &"ref_slide":.965, &"ref_053":.864, &"ref_054":.864,
    &"ref_056":.95, &"ref_057":.95, &"ref_058":.92, &"ref_059":.92,
    &"ref_044":.931, &"ref_044_r":.931, &"landing_roll":.915,
}
const CARRY:={&"Dodge":.34,&"StepUp":.72}
const RECOVERY_FADE:={&"ref_045":.14,&"ref_slide":.125,&"ref_065":.145,
    &"ref_032":.145,&"ref_033":.16,&"landing_roll":.135}

static func accepts(kind:StringName,key:int,phase:float,remain:float) -> bool:
    if key not in MORE.get(kind,[]):return false
    return phase>=.73 and remain<=.184

static func moving_exit(a,phase:float) -> bool:
    if a._held.is_zero_approx() or a._goal>0. or a.roll_link.queued or a._action not in RECOVERY:return false
    if a._flight and a._flight.drop>0.:return false
    if a._action in [&"ref_slide",&"ref_045",&"landing_roll"] and a._axis.dot(a._held)<.46:return false
    if a._action in a.ROLLS and not a._fits(a.HEIGHT):return false
    if phase<RECOVERY[a._action]:return false
    # No early exits over an exposed edge or down a drop.
    var here:Vector3= a.global_position
    var contact:Dictionary=a.perception.ray(here+Vector3.UP*.12,here-Vector3.UP*.065)
    return not contact.is_empty() and contact.normal.y>.82 and absf(here.y-contact.position.y)<.035

static func landing_request(a,code:int,dt:float) -> float:
    # Buffer late presses by time to the foot contact. A high drop must not
    # replay an old button several seconds later. The new take is still
    # planned on the actual support, never on the predicted point.
    if code not in [KEY_V,KEY_N,KEY_J,KEY_C,KEY_F] or a.velocity.y>=0. or a._pose!=a.HEIGHT:return 0.
    var horizon:=.285
    var gravity:float=a.jump_gravity()
    var offset:=Vector3(a.velocity.x,0.,a.velocity.z)*horizon
    var p:Vector3=a.global_position+offset
    var ray:Dictionary=a.perception.ray(p+Vector3.UP*.1,p-Vector3.UP*(absf(a.velocity.y)*horizon+.5*gravity*horizon*horizon+.12))
    if ray.is_empty() or ray.normal.y<.77:return 0.
    var left:float=maxf(0.,p.y-ray.position.y)
    var t:float=(sqrt(a.velocity.y*a.velocity.y+2.*gravity*left)+a.velocity.y)/gravity
    return t+2.5*dt if t<=horizon else 0.
