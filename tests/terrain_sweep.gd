extends "course_driver.gd"
## Property tests on procedural physics shapes. Same seed means the same
## geometry on every rig at all three rates. No editor scene is modified.
const BASE:=7.
const DEFAULT_SEED:=42013
# Stable seed streams. Adding a case must not change an existing replay.
const TYPES:={"bar":0,"bench":1,"grade":2,"shelf":3,"roof":4,"late":5,
    "cliff":0x100000000,"vanish":0x100000001,"join":0x100000002}
var first:=DEFAULT_SEED
var rounds:=4
var total:=0
var failures:=0
var solids:Array[StaticBody3D]=[]
var rng:=RandomNumberGenerator.new()
var first_reason:={}
var notes:=false
var wanted:=""
var select_height:=0
var selected_case:=""

func _initialize():
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--seed="):first=int(arg.get_slice("=",1))
        if arg.begins_with("--rounds="):rounds=int(arg.get_slice("=",1))
        if arg.begins_with("--body="):wanted=arg.get_slice("=",1)
        if arg.begins_with("--cm="):select_height=int(arg.get_slice("=",1))
        if arg.begins_with("--case="):selected_case=arg.get_slice("=",1)
        if arg=="verbose":notes=true
    super()

func add_box(s:StaticBody3D,at:Vector3,size:Vector3) -> CollisionShape3D:
    var c:=CollisionShape3D.new()
    var b:=BoxShape3D.new()
    b.size=size
    c.shape=b
    c.position=at
    s.add_child(c)
    return c

func shape(at:Vector3,size:Vector3,angle:=0.,tilt:=0.) -> StaticBody3D:
    var s:=StaticBody3D.new()
    add_box(s,Vector3.ZERO,size)
    s.rotation=Vector3(tilt,angle,0.)
    s.position=at
    scene.add_child(s)
    solids.append(s)
    return s

func clear_shapes():
    for s in solids:s.free()
    solids.clear()

func run_sample(kind:String,sequence:int,back:bool):
    var h:=roundi(a.fit.height*100.)
    rng.seed=sequence*6+int(TYPES[kind])
    var gap:=rng.randf_range(.43,1.56)
    var rise:=rng.randf_range(.25,.84)
    var thick:=rng.randf_range(.24,.63)
    var angle:=rng.randf_range(-.20,.20)
    var lip:=rng.randf_range(.04,.48)
    var grade:=rng.randf_range(.11,.38)
    var drop:=rng.randf_range(.28,1.60)
    var spot:=Vector3(0.,BASE+.014,0.)
    var dir:=Vector3.FORWARD
    var expected:=BASE
    var travel:=.45
    var late:=kind=="late"
    var barred:=late or kind=="roof"
    var cliff:=kind in ["cliff","vanish"]
    var missing:=false
    if cliff:
        gap=clampf(gap*.8,.51,1.10)
        dir=dir.rotated(Vector3.UP,angle)
        shape(dir*(gap-2.)+Vector3.UP*(BASE-1.),Vector3(4.,2.,4.),angle)
        # More than six metres below takeoff, beyond the landing probe.
        expected=BASE-6.55
        shape(dir*(gap+5.)+Vector3.UP*(expected-.2),Vector3(8.,.40,10.),angle)
        if kind=="vanish":
            shape(dir*(gap+4.)+Vector3.UP*(BASE-.10),Vector3(6.,.20,8.),angle)
        travel=gap+.3
    elif kind=="grade":
        var tilt:=atan(grade)
        var normal:=Vector3.UP.rotated(Vector3.RIGHT,tilt)
        shape(Vector3(0.,BASE,0.)-normal*.20,Vector3(4.,.40,11.*sqrt(1.+grade*grade)),0.,tilt)
        var sign_z:=1. if sequence%2 else -1.
        spot=Vector3(2.-lip-.22,BASE-sign_z*grade*1.6+.045,sign_z*1.6)
        dir*=sign_z
        # Test a join between a slope and a neighbouring high wall
        # outside the swept path. The two heights are independent.
        shape(Vector3(-3.,BASE,0.),Vector3(1.7,drop*3.,6.))
    elif kind=="join":
        # A ramp and the level floor meet at z = 0. Travel is independent
        # of both surface normals, including a start exactly over the seam.
        var tilt:=atan(grade)
        var normal:=Vector3.UP.rotated(Vector3.RIGHT,tilt)
        shape(Vector3(0.,BASE-.25,-4.),Vector3(16.,.50,8.))
        shape(Vector3(0.,BASE-grade*4.,4.)-normal*.25,Vector3(16.,.5,8.*sqrt(1.+grade*grade)),0.,tilt)
        var depth:=rng.randf_range(-.68,.68) if sequence%8!=1 else 0.
        spot=Vector3(0.,BASE-grade*maxf(0.,depth)+.052,depth)
        angle=rng.randf_range(-PI,PI)
        dir=dir.rotated(Vector3.UP,angle)
    elif kind=="shelf":
        # A small seam, a narrow side margin and a lower landing.
        gap=clampf(gap*.76,.48,1.08)
        spot.x=1.8-lip
        shape(Vector3(0.,BASE-1.,2.-gap),Vector3(3.6,2.,4.))
        shape(Vector3(0.,BASE-1.-drop,-gap-3.6),Vector3(6.,2.,7.))
        expected-=drop
        travel=gap+.22
    else:
        shape(Vector3(0.,BASE-.25,0.),Vector3(8.,.50,14.))
        if not barred:
            if kind=="bench":
                thick=rng.randf_range(2.90,3.60)
                expected+=rise
            var normal:=Vector3.BACK.rotated(Vector3.UP,angle)
            var front:=Vector3(0.,BASE+rise*.5,-gap)
            shape(front-normal*thick*.5,Vector3(4.,rise,thick),angle)
            travel=gap+(.19 if kind=="bench" else thick/cos(angle)+.22)
        elif not late:
            # Upright clearance exists, but the inverted arc would hit.
            shape(Vector3(0.,BASE+a._capsule.height+.21,0.),Vector3(4.,.18,8.))
    var mode:="e" if back else ("s" if sequence%2==0 else "q")
    label="%s/%d/%d/%s"%[kind,sequence,h,mode]
    start(1,label,false)
    var face:Vector3=-dir if back else dir
    a.position=spot
    a._facing=face
    a._yaw=atan2(-face.x,-face.z)
    a._model.rotation.y=a._yaw+PI
    a.choices.set_one("front","scissor" if mode=="s" else "tuck")
    hold(.19)
    var settled:bool=a.is_on_floor()
    var origin:Vector3=a.position
    var acted:=false
    var hit:=false
    var note:=""
    var lo:=INF
    var peak:=0.
    var max_step:=0.
    var wall_at:=0.
    var carry:=0
    var lateral:=0.
    var fall_error:=""
    for j in range(3*hz):
        if late and not hit and a._action!=&"" and a._elapsed>.31:
            wall_at=(a.position-origin).dot(dir)+a._capsule.radius+.22
            shape(origin+dir*(wall_at+.08)+Vector3.UP*2.,Vector3(4.,5.,.16))
            hit=true
        if kind=="vanish" and not missing and a._action!=&"" and a._elapsed>.33:
            solids.pop_back().free()
            missing=true
        var before:Vector3=a.position
        tick((KEY_E if back else KEY_Q) if j==0 else 0)
        var d:float=(a.position-origin).dot(dir)
        if a._action!=&"":acted=true
        if cliff:
            lateral=maxf(lateral,absf((a.position-origin).dot(dir.cross(Vector3.UP))))
            if a._carry_fall:
                carry+=1
                if a.velocity.y>=-.3 or a.velocity.dot(dir)<.40:fall_error="momentum"
                if a._landing>0. or a.is_on_floor() or a._action!=&"":fall_error="fake_contact"
            if a._landing>0. and a.position.y>expected+.02:fall_error="air_landing"
        if not acted and a._blocked>0.:note=a.hint
        if kind=="bar" and d>=gap and d<=gap+thick/cos(angle):lo=minf(lo,a.position.y-BASE-rise)
        peak=maxf(peak,d)
        max_step=maxf(max_step,a.position.distance_to(before)*hz)
        if j>hz*.17 and a._action==&"" and a.is_on_floor() and a._takeoff<=0.:break
    hold(.16)
    var distance:float=(a.position-origin).dot(dir)
    if kind=="grade":expected=BASE-grade*a.position.z
    if kind=="join":expected=BASE-grade*maxf(0.,a.position.z)
    var reason:=""
    if not settled:reason="origin"
    elif not a.is_on_floor() or a._action!=&"" or not a.position.is_finite():reason="unstable"
    elif absf(a.position.y-expected)>.035:reason="landing"
    elif cliff and fall_error!="":reason=fall_error
    elif cliff and (carry<hz*.16 or (kind=="vanish" and not missing)):reason="no_fall"
    elif cliff and lateral>.025:reason="redirect"
    elif late and (not hit or not acted or peak>wall_at-a._capsule.radius+.018):reason="late_wall"
    elif kind=="roof" and (acted or peak>.03):reason="roof"
    elif not barred and not acted:reason="refused"
    elif not barred and distance<travel:reason="short"
    elif lo<-.003:reason="clipped"
    elif max_step>18.:reason="discontinuity"
    var line:="%s %d %s %s gap=%.3f rise=%.3f width=%.3f yaw=%.1f edge=%.3f drop=%.3f grade=%.3f move=%.3f speed=%.2f dy=%.3f %s"%[
        id,hz,label,reason,gap,rise,thick,rad_to_deg(angle),lip,drop,grade,distance,max_step,a.position.y-expected,note]
    if reason!="":
        failures+=1
        first_reason[reason]=int(first_reason.get(reason,0))+1
        print("REPLAY ",line)
    elif notes:print("TERRAIN_PASS ",line)
    total+=1
    clear_shapes()

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    if wanted=="" or id==wanted:
        for h in a.fit.sizing.heights:
            if select_height and roundi(h*100.)!=select_height:continue
            start(1,"sizes",false)
            expect(a.fit.set_at_rest(a,h),"测试身高")
            for n in range(first,first+rounds):
                for kind in TYPES:
                    if selected_case!="" and selected_case!=kind:continue
                    for back in [false,true]:run_sample(kind,n,back)
    if id=="man":
        print("TERRAIN_RESULTS hz=%d seed=%d count=%d errors=%d"%[hz,first,total,failures])
        if not first_reason.is_empty():print("REASONS ",first_reason)
        expect(total>0 and failures==0,"未通过的合成地形见 REPLAY")
