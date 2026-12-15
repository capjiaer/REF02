extends RefCounted
# The stock JogToFlip_RM covers 5 m but eases to a full stop. Sample its
# ground phases. Take-off velocity drives the airborne centre of mass.
const RM := [0,0.138889,0.277778,0.416667,0.602384,0.772614,0.930366,1.078647,1.220466,1.358829,1.496744,1.63722,1.782663,1.933069,2.087835,2.246356,2.408028,2.572246,2.738406,2.905904,3.074135,3.242495,3.41038,3.577185,3.742306,3.904923,4.063353,4.215701,4.360067,4.494556,4.617269,4.726308,4.819777,4.895779,4.952415,4.987787,5]
const STRIKE := {&"Run":[1,11], &"Jog":[24,12], &"Walk":[1,21]}
var active:=false
var entry_speed:=0.
var air_speed:=0.
var landing_speed:=0.
var start_frame:=0.
var approach_time:=0.
var brake_clock:=0.
var braking:=false
var landing_side:=1
var resumed:=false
var approach_length:=0.
var landing_at:=0.
var weight:=0.

func clear():
    active=false
    braking=false
    resumed=false
    weight=0.
    brake_clock=0.
    entry_speed=0.
    landing_speed=0.
    landing_at=0.
    approach_length=0.

func prepare(actor:CharacterBody3D,key:StringName,dir:Vector3,first:int,plan) -> void:
    clear()
    if not actor.use_momentum or key not in [&"FrontFlip",&"FrontFlipB"]:return
    if actor.clip not in [&"Run",&"Jog",&"RunIn",&"RunOut",&"Walk",&"WalkLeft",&"WalkRight"]:return
    # Use measured speed along the actual intended direction, even when
    # acceleration hasn't finished, or a wall has damped the velocity.
    entry_speed=maxf(0.,actor.get_real_velocity().dot(dir))
    if entry_speed<=1.95:return
    weight=smoothstep(1.95,2.85,entry_speed)
    start_frame=first-1
    approach_time=plan.start-plan.entry
    if approach_time<.001:return
    var standing:float=plan.planned
    var flight_time:float=plan.end-plan.start
    var ratio:float=actor.tuning.get_value(key,"retention",.92)
    air_speed=lerpf((standing-minf(plan.extra,standing*.45))/flight_time,entry_speed*ratio,weight)
    approach_length=lerpf(minf(plan.extra,standing*.45),approach_time*(entry_speed+air_speed)*.5,weight)
    plan.planned=approach_length+air_speed*flight_time
    plan.extra=approach_length
    active=true

static func sample(frame:float) -> float:
    var i:=clampi(floori(frame),0,RM.size()-2)
    return lerpf(RM[i],RM[i+1],clampf(frame-i,0.,1.))

func push_fraction(progress:float) -> float:
    var t:=clampf(progress,0.,1.)
    var first:=sample(start_frame)
    var recorded:float=(sample(lerpf(start_frame,7.,t))-first)/(RM[7]-first)
    # Integral of linear speed change. Preserve the start and end slopes,
    # with the recorded footfall accent in the middle.
    var analytic:=t*(2.*entry_speed+(air_speed-entry_speed)*t)/maxf(entry_speed+air_speed,.01)
    return lerpf(analytic,recorded,.30*4.*t*(1.-t))

func brake_factor(t:float) -> float:
    var phase:=clampf(t,0.,1.)
    var frame:=lerpf(26.,36.,phase)
    var v:=sample(frame+.5)-sample(frame-.5)
    var v0:=sample(26.5)-sample(25.5)
    return clampf(v/v0*(1.-smoothstep(.9,1.,phase)),0.,1.)

func strike_frame(gait:StringName) -> int:
    return STRIKE[gait][landing_side]
