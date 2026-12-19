extends "flip_routes.gd"
## Two gameplay reports plus their mirrored sides and nearby clearances.
## Test the controller's actual displacement and the donor's inversion.
var cases:=0
var largest_deviation:=0.
var lost_centre:=0
var peak_wrist:=0.

func _wrist(hand:int) -> Quaternion:
    return (sk.global_basis*sk.get_bone_global_pose(hand).basis).get_rotation_quaternion().normalized()

func replay(tag:String,p:Vector3,angle:float,button:int,floor_y:float):
    var facing:=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(angle))
    a.footwork.enabled=false
    place(tag,p,facing,false,true)
    var source:Vector3=a.position
    var inverted:=false
    var activated:=false
    var deviation:=0.
    var fall:=false
    var peak:=source.y
    var largest:=0.
    var hands:=[sk.find_bone("hand_l"),sk.find_bone("hand_r")]
    var previous:=[_wrist(hands[0]),_wrist(hands[1])]
    var wrist:=0.
    var code:="ref_044" if button==KEY_E else "ref_043"
    for i in range(roundi(hz*2.25)):
        var before:Vector3=a.position
        tick(button if i==0 else 0)
        # The shoulder can dip past a ledge while the controller stays
        # clear. A wrist snap can occur during recovery, not only on entry.
        for j in 2:
            var now:=_wrist(hands[j])
            wrist=maxf(wrist,rad_to_deg(now.angle_to(previous[j])))
            previous[j]=now
        activated=activated or a._action.begins_with(code)
        var hip:=sk.get_bone_global_pose(sk.find_bone(&"pelvis"))
        var head:=sk.get_bone_global_pose(sk.find_bone(&"head"))
        inverted=inverted or head.origin.y<hip.origin.y-.16
        largest=maxf(largest,a.position.distance_to(before))
        peak=maxf(peak,a.position.y)
        fall=fall or a._carry_fall
        if not fall:deviation=maxf(deviation,absf((a.position-source).dot(Vector3.UP.cross(facing))))
    stop()
    var progress:float=(a.position-source).dot(facing)*(-1. if button==KEY_E else 1.)
    var settled:bool=a.is_on_floor() and a._action==&"" and (fall if tag=="off" else absf(a.position.y-floor_y)<.026)
    var good:=activated and inverted and progress>.7 and peak>source.y+.32 and deviation<.003 and largest*hz<13. and settled
    if not good:print("SIDE_FAIL ",id," ",label," ",source," => ",a.position," ",activated," ",inverted," ",progress," ",deviation," ",largest*hz," ",fall," ",a.hint)
    expect(good,"应沿原方向翻转，按真实接触落地或转入下落")
    peak_wrist=maxf(peak_wrist,wrist)
    expect(wrist<maxf(50.,3000./hz),"贴台沿收臂突转 %.3f°"%wrist)
    cases+=1
    largest_deviation=maxf(deviation,largest_deviation)
    if tag=="off" and fall:lost_centre+=1

func shortcuts():
    for spec in [[KEY_F6,19,-4.6076],[KEY_F8,20,-.6886]]:
        key(spec[0],true)
        hold(.12)
        var facing:=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(spec[2]))
        expect(a.station==spec[1] and a._facing.dot(facing)>.9999 and a.is_on_floor(),"复测起点和方向")
        key(KEY_0)
        expect(a.station==spec[1],"复测位置不能用 0 重试")

func real_course():
    a.choices.company()
    shortcuts()
    for h in [0.,1.20,1.35,1.50,1.65,1.80]:
        start(1,"setup",false)
        hold(.15)
        expect(a.fit.set_at_rest(a,h),"无法切换身高")
        prefix="b%d_"%roundi(100.*h)
        # Keep the tangent start outside the actual capsule at every scale.
        var edge:float=14.95+maxf(.3413,a._capsule.radius+.001)
        var p:=Vector3(edge,.001,-7.6153)
        replay("lower",p,-4.6076,KEY_E,0.)
        replay("arm",p+Vector3.RIGHT*.26,-4.6076,KEY_E,0.)
        replay("left",Vector3(edge,.001,-9.3847),184.6076,KEY_E,0.)
        replay("corner",Vector3(7.88088,.001,2.6936),-.6886,KEY_Q,.87)
        replay("off",Vector3(7.75,.001,2.6936),-.6886,KEY_Q,0.)
        replay("gap",Vector3(7.26,.001,2.6936),-.6886,KEY_Q,0.)
        # The same ledge can be below, beside or above the hand during
        # the load, inversion and release. Sample both sides of the reach.
        for gap_cm in [38,42,50,54,57]:
            var tag:="rise" if gap_cm==57 else "rise%d"%gap_cm
            replay(tag,Vector3(-9.3-.01*gap_cm,3.001,-10.),180.,KEY_E,3.)
        print("SIDE_HEIGHT ",id," ",prefix," count=",cases," errors=",errors)
    if id=="man":
        expect(cases==198 and lost_centre==18,"漏测边缘或离台")
        print("SIDE_EDGE hz=%d attempts=%d exits=%d drift_mm=%.3f wrist_deg=%.3f errors=%d"%[hz,cases,lost_centre,largest_deviation*1000.,peak_wrist,errors])
