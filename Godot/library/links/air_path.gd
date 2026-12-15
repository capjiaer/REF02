extends RefCounted
# Predict the full motion using a sweep, then let CharacterBody3D handle the
# real collisions. Distances are world metres, not animation frame counts.
var grade=preload("res://library/links/grade.gd").new()
var allow_grade:=false
var hurdle=preload("res://library/links/clearance.gd").new()
var stride=preload("res://library/links/running_flip.gd").new()
var distance := 0.0
var planned := 0.0
var height := 0.0
var start := 0.0
var end := 0.0
var drop := 0.0
var total := 0.0
var active := false
var interrupted := false
var previous := 0.0
var root_curve := []
var cart_scale:=0.
var cart_offset:=0.
var support_missing:=false
var duration := 0.0
var last_v := Vector3.ZERO
var margin := .020
var approach := 0.0
var entry := 0.0
var parking: Array=[]
var extra := 0.0

func _elevation(seconds: float) -> float:
    if seconds<0: return 0
    var u := minf(seconds/(end-start),1.0)
    var more := maxf(seconds-(end-start),0)
    var up:=4.0*height*u*(1.0-u) - (4.0*height/(end-start))*more - 9.0*more*more
    if hurdle.active and hurdle.raised:up+=hurdle.lift*smoothstep(0.,.88,u)
    return up

func _distance_at(clock: float) -> float:
    if not root_curve.is_empty():
        var t := clampf(clock/duration,0,1)
        var f := t*(root_curve.size()-1)
        var idx := mini(floori(f),root_curve.size()-2)
        var curve:=lerpf(root_curve[idx],root_curve[idx+1],f-idx)
        if cart_scale>0.:
            # Add extra distance only on the approach and recovery. The
            # space between the two planted hands stays tied to anatomy.
            var shift:=.5*(smoothstep(0.,.33,t)+smoothstep(.69,1.,t))
            return curve*cart_scale+shift*cart_offset
        return distance*curve/float(root_curve[-1])
    if hurdle.active and clock>=start:
        return hurdle.travel((clock-start)/total)
    if hurdle.active and approach<0. and clock<start:
        return approach*smoothstep(entry,start,clock)
    if stride.active and clock<start:
        return approach*stride.push_fraction((clock-entry)/(start-entry))
    if not parking.is_empty() and clock<start:
        var p := clampf((clock-entry)/(start-entry),0.0,1.0)*(parking.size()-1)
        var j := mini(floori(p),parking.size()-2)
        return approach*lerpf(parking[j],parking[j+1],p-j)
    return approach + (distance-approach)*clampf((clock-start)/total,0,1)

func _height_at(clock:float) -> float:
    var h:=_elevation(clampf(clock-start,0.,total))
    if not grade.active:return h
    if clock<start:return grade.sample(_distance_at(clock))
    return h+lerpf(grade.takeoff,grade.rise,clampf((clock-start)/total,0.,1.))

func _sweep(a: CharacterBody3D,dir: Vector3) -> bool:
    if distance>hurdle.stop_at:return false
    approach=hurdle.launch if hurdle.active else minf(extra,distance*.45)
    if not is_zero_approx(approach):
        var pre: Dictionary=a._ray(a.position+dir*approach+Vector3.UP*.06,a.position+dir*approach-Vector3.UP*.09)
        if pre.is_empty():
            if stride.active or hurdle.active:return false
            approach=0
    var landing := a.position+dir*distance
    if Vector2(landing.x,landing.z).length()>a.MAX_RADIUS-.16: return false
    var above:float=hurdle.limit+.04 if hurdle.active and hurdle.raised else .12
    grade.clear()
    var ground:Dictionary
    if allow_grade and not hurdle.active and grade.measure(a,dir,distance,approach):
        ground=grade.ground
    else:
        ground=a._ray(landing+Vector3.UP*above,landing-Vector3.UP*(a.links.max_drop+.04))
    if ground.is_empty() or ground.normal.y<.90: return false
    drop=0. if grade.active else a.position.y-ground.position.y
    if hurdle.active and hurdle.raised:
        hurdle.lift=-drop
        if hurdle.lift<hurdle.rise-.038 or ground.position.y-hurdle.TERRAIN.floor_level(a)>hurdle.limit:return false
        drop=0.
    if drop<-.055 or drop>a.links.max_drop or (drop>.12 and not root_curve.is_empty()): return false
    if hurdle.active:
        if absf(drop)>.03:return false
        # Support the heels and toes as well as the capsule centre, and
        # make room for the first step after a running recovery.
        var beside:=dir.cross(Vector3.UP)
        for offset in [dir*.32,-dir*.22,beside*.19,-beside*.19]:
            var foot:Vector3=ground.position+offset*a.fit.factor
            var support:Dictionary=a._ray(foot+Vector3.UP*.12,foot-Vector3.UP*.10)
            if support.is_empty() or support.normal.y<.94 or absf(foot.y-support.position.y)>.035:return false
        if not a._room(ground.position+dir*.34*a.fit.factor,0,a.model.rotation.y):return false
        hurdle.fit_distance(distance)
    drop=maxf(0,drop) if drop>.003 else 0.
    var fall_speed := 4.0*height/(end-start)
    total=end-start+(sqrt(fall_speed*fall_speed+36.0*drop)-fall_speed)/18.0
    var query := PhysicsShapeQueryParameters3D.new()
    var cap := CapsuleShape3D.new()
    # Jolt can resolve a touching contact just inside its recovery margin.
    cap.radius=a.collider.shape.radius+(-a.safe_margin if hurdle.active and approach<0. else (0. if hurdle.active else .025))
    cap.height=a.collider.shape.height+(.19*a.fit.factor if not root_curve.is_empty() else .04)
    query.shape=cap
    query.exclude=[a.get_rid()]
    query.collision_mask=1
    var space := a.get_world_3d().direct_space_state
    var previous_pos := a.position+Vector3.UP*(cap.height*.5+margin)
    var count := maxi(48 if hurdle.active else 32,ceili(distance/.08))
    var extent := duration if not root_curve.is_empty() else start+total
    for i in range(1,count+1):
        var t := lerpf(entry,extent,float(i)/count)
        var point: Vector3=a.position+dir*_distance_at(t)+Vector3.UP*(_height_at(t)+cap.height*.5+margin)
        query.transform=Transform3D(Basis.IDENTITY,previous_pos)
        query.motion=point-previous_pos
        var sweep := space.cast_motion(query)
        if sweep[0]<.9999: return false
        if not space.intersect_shape(query,1).is_empty(): return false
        previous_pos=point
    return a._room(ground.position,0,a.model.rotation.y)

func plan(a: CharacterBody3D,key: StringName,dir: Vector3,first := 1) -> bool:
    hurdle.clear()
    grade.clear()
    allow_grade=key in [&"FrontFlip",&"FrontFlipB",&"BackFlip"]
    var tune=a.tuning
    duration=tune.seconds(key)
    start=duration*tune.get_value(key,"takeoff",0.0)
    end=duration*tune.get_value(key,"touchdown",1.0)
    height=tune.get_value(key,"height",0.0)*a.fit.factor
    root_curve=[]
    var grounded := str(key).begins_with("Cartwheel")
    cart_scale=a.fit.factor if grounded else 0.
    cart_offset=0.
    support_missing=false
    if grounded: root_curve=a.fit.sizing.cartwheel_roots
    if str(key).begins_with("Aerial"): root_curve=a.fit.sizing.aerial_roots
    planned=tune.get_value(key,"distance")*(a.fit.factor if not root_curve.is_empty() else 1.0)
    active=false
    interrupted=false
    entry=duration*(first-1)/36.0
    previous=entry
    parking=[]
    extra=0.0
    # Grounded drive measured at the ball of the support foot. Flight and
    # the approach share the distance budget; the landing stays predictable.
    if key in [&"FrontFlip",&"FrontFlipB"]:
        var marks := [.55,.36,.15,-.04,-.25,-.29,-.31,-.32] if key==&"FrontFlip" else [.21,.15,.06,.01,-.03,-.07,-.10,-.21]
        var span: float=marks[first-1]-marks[-1]
        for j in range(first-1,marks.size()):
            parking.append((marks[first-1]-marks[j])/span)
        extra=span*a.fit.factor
    stride.prepare(a,key,dir,first,self)
    last_v=Vector3.ZERO
    if allow_grade:
        hurdle.inspect(a,dir,key,self)
        if hurdle.attempted and not hurdle.active:
            stride.clear()
            return false
    var tries:=1 if not root_curve.is_empty() else 4
    if hurdle.active and is_equal_approx(hurdle.minimum,hurdle.preferred):tries=1
    for reduction in tries:
        distance=planned*(1.0-a.links.max_shortening*float(reduction)/3.0)
        if hurdle.active:distance=lerpf(hurdle.preferred,hurdle.minimum,float(reduction)/3.)
        if grounded:cart_offset=distance-cart_scale*float(root_curve[-1])
        if not _sweep(a,dir): continue
        if grounded:
            var facing:=dir.cross(Vector3.UP) if key==&"CartwheelLeft" else Vector3.UP.cross(dir)
            var supports:Array[Vector3]=[]
            for ratio in [.22,.42,.617,.84]:
                supports.append(a.position+dir*_distance_at(duration*float(ratio)))
            for first_hand in [true,false]:
                supports.append(a.fit.cart_plant(a.position,dir,facing,first_hand,cart_offset))
            for contact in supports:
                var hit:Dictionary=a._ray(contact+Vector3.UP*.06,contact-Vector3.UP*.06)
                if hit.is_empty() or hit.normal.y<.98 or absf(hit.position.y-a.position.y)>.022:
                    support_missing=true
                    return false
        if stride.active:
            stride.landing_speed=hurdle.last_slope/total if hurdle.active else (distance-approach)/total
            stride.landing_at=start+total
        active=true
        return true
    if hurdle.too_high:
        hurdle.attempted=true
        hurdle.reason="超过%s上限 %.1f 厘米" % ["后翻" if hurdle.backward else "前翻",100.*(hurdle.limit-.00001)]
    elif hurdle.active:
        hurdle.reason="上方或落脚处受阻，换个起跳点"
    hurdle.active=false
    stride.clear()
    return false

func step(a: CharacterBody3D,dt: float,clock: float,dir: Vector3) -> bool:
    var elapsed := clock-start
    var delta := _distance_at(clock)-_distance_at(previous)
    if stride.active and clock>stride.landing_at and previous<stride.landing_at:
        delta+=stride.landing_speed*(clock-stride.landing_at)
    var y := _height_at(clock)-_height_at(previous)
    if grade.active and previous<start+total:
        var actual:Vector3=a.position-grade.origin
        delta=_distance_at(clock)-actual.dot(dir)
        y=_height_at(clock)-actual.y
    previous=clock
    a.velocity=(dir*delta+Vector3.UP*y)/dt
    if cart_scale>0.:
        # Keep contact on the flat floor with a small support bias. The
        # aerial landing bias can sink the body by a centimetre for a tick.
        a.velocity.y=-.045
    elif elapsed>=total or height<=0:
        a.velocity.y=minf(a.velocity.y,-.65)
    var snap := a.floor_snap_length
    if height>0 and elapsed>0: a.floor_snap_length=0
    a.move_and_slide()
    a.floor_snap_length=snap
    last_v=a.velocity
    if a.is_on_wall() or a.is_on_ceiling():
        interrupted=true
        active=false
        # move_and_slide already removed the normal component from velocity.
        return true
    if height>0 and elapsed>total*.52 and a.is_on_floor() and elapsed<total-.035:
        interrupted=true
        active=false
        return true
    if height>0 and elapsed>=total-.001 and not a.is_on_floor():
        a.apply_floor_snap()
        if not a.is_on_floor() and drop>.1:
            active=false
            return true
    return false
