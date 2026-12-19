extends RefCounted
## A failed rotation can still reach a ledge. Launch with the normal jump,
## then measure the actual rim again IN FLIGHT. Only freeze a recorded
## two-hand contact, never the player's input or the whole animation tree.
const Terrain=preload("res://library/links/terrain.gd")
var direction:=Vector3.ZERO
var holding:=false
var from_fall:=false
var letting_go:=false
var frame:=-1
var _face:=RID()
var _shape:=-1
var _anchor:=Vector3.ZERO

func reset() -> void:
    direction=Vector3.ZERO
    letting_go=false
    from_fall=false
    _face=RID()
    _shape=-1
    frame=-1
    holding=false

func pending() -> bool:
    return not direction.is_zero_approx()

func try_jump(a:CharacterBody3D,travel:Vector3,hurdle) -> bool:
    if not hurdle.too_high or not a.is_on_floor() or a._action!=&"":return false
    if a._pose!=a.HEIGHT or not a._anim.has_animation(&"ref_064"):return false
    var hit:=Terrain.forward_hit(a,travel)
    if hit.is_empty() or hit.rid!=hurdle.contact.get("rid") or hit.shape!=hurdle.contact.get("shape"):return false
    if not a.GroundPatch.safe_surface(hit.collider):return false
    # Do not arm a hang from the far side of a gap or on an unrelated corner.
    if (hit.position-a.position).dot(travel)>1.55*a.body_scale+.22:return false
    var previous:Vector3=a._facing
    a._reach_buffer=0.
    a.start_jump()
    if a._takeoff<=0.:
        a._facing=previous
        return false
    direction=travel
    _face=hit.rid
    _shape=hit.shape
    a._facing=travel
    a.hint="起跳尝试抓沿"
    return true

func seek(a:CharacterBody3D,s) -> void:
    if letting_go and s._cooldown<=0.:letting_go=false
    if not pending():return
    if not a.air_link.armed or a._action!=&"" or a.air_link.active:
        reset()
        return
    a._facing=direction
    if a.is_on_floor() or a._takeoff>0. or a.position.y<a._jump_floor+.055:return
    var model_axis:Vector3=a._model.global_basis.z.normalized()
    if model_axis.dot(direction)<.96:return
    var hit:=Terrain.forward_hit(a,direction,true)
    if hit.is_empty() or hit.rid!=_face or hit.shape!=_shape:return
    _catch(a,s,hit,false)

func try_fall(a:CharacterBody3D,s,hit:Dictionary) -> bool:
    if not a._anim.has_animation(&"ref_064"):return false
    return _catch(a,s,hit,true)

func _catch(a:CharacterBody3D,s,hit:Dictionary,descending:bool) -> bool:
    var t=s.terrain
    t.clear()
    t.origin=a.position
    t.base_y=a._jump_floor
    if descending:
        # The previous jump floor can be above this ledge, or belong to
        # another jump entirely. Measure the ground under the hang instead.
        var floor_hit:=Terrain.ground(a,a.position,.04,2.*a.body_scale)
        t.base_y=floor_hit.position.y if not floor_hit.is_empty() else a.position.y-2.*a.body_scale
    t.entering_from_air=true
    if not t._measure(a,hit):return false
    if t.top.y-a.position.y>Terrain.air_reach(a) or t.depth<.46*a.fit.ratio:return false
    if (a.position-t.top).dot(t.normal)>1.56*a.body_scale+.14:return false
    if descending:
        var check:=Terrain.ground(a,t.top-t.normal*.05*a.fit.ratio,.04,.055)
        if check.is_empty() or check.rid!=hit.rid or check.shape!=hit.shape or t.top_up.y<.999:return false
    var end:Vector3=t.top-t.normal*minf(.72*t.scale,t.depth*.5)
    if not Terrain.supported(a,end,-t.normal):return false
    t.choose({"kind":&"ReachUp","across":false,"end":end+Vector3.UP*.005})
    s._from_wall=false
    var bank:Dictionary=a._anim.get_animation(&"ref_064").get_meta("obstacle_profile",{})
    var mm:float=a.fit.ratio*.001
    for hand in bank.get("grip_mm",[]):
        _anchor=t.top+t.normal*(hand[1]*mm)+Vector3.UP*(.004-hand[2]*mm)
        if _anchor.y+hand[3]*mm<t.base_y+.008:continue
        if descending:
            var drop:=a.position.y-_anchor.y
            if drop<0. or drop>minf(.63*a.body_scale,-a.velocity.y*.074+.06):continue
            if not a.perception.clear_transfer(_anchor,t.contacts):continue
        frame=int(hand[0])
        from_fall=descending
        if s._prepare(a):
            direction=Vector3.ZERO
            _face=hit.rid
            _shape=hit.shape
            s._begin(a,{})
            return true
        frame=-1
        from_fall=false
    return false

# Reuse the verified two-palm key and the whole pull-up. Only the short
# approach to that key changes. Arrive without bouncing up from a fall.
func brake(a:CharacterBody3D,s) -> void:
    var start:Vector3=a.position
    var lead:=clampi(ceili((start-_anchor).slide(Vector3.UP).length()*16.),12,16)
    var skip:=maxi(0,frame-lead-s._sample_first)
    s._sample_first+=skip
    s._arc=s._arc.slice(skip)
    lead=frame-s._sample_first
    for i in lead:
        var u:=i/float(lead)
        var p:=start.lerp(_anchor,smoothstep(0.,1.,u))
        p.y=lerpf(start.y,_anchor.y,u*(2.-u))
        s._arc[i]=p

func point(frame_index:int,point_world:Vector3) -> Vector3:
    if frame<0:return point_world
    var influence:=1.-smoothstep(.0,10.,absf(frame_index-frame))
    return point_world.lerp(_anchor,influence)

func release(a:CharacterBody3D,s) -> void:
    var away:Vector3=s.terrain.normal
    var base:float=s.terrain.base_y
    reset()
    letting_go=true
    s.active=false
    s._cooldown=.64
    a._finish_action()
    a._next_window=0.
    a._reach_buffer=0.
    a._launch_plane=base
    a._air_peak=a.position.y
    a._air_time=.12
    a._key=0
    a._bridge.capture(a._anim,.13,false)
    a._play(a.JUMP[1],"松手落下",.10)
    a.velocity=away*1.35+Vector3.DOWN*.65
    a.motor.slide()
    a._clip_tick=0.

func pause(a:CharacterBody3D,s) -> bool:
    if not holding:return false
    # A shape can be disabled or translated without freeing its body.
    var rim:Vector3=s.terrain.top-s.terrain.normal*(.05*a.fit.ratio)
    var support:Dictionary=a.perception.ground(rim,.04,.055)
    if support.is_empty() or support.rid!=_face or support.shape!=_shape or not a.GroundPatch.safe_surface(support.collider):
        release(a,s)
        return true
    if a._key==KEY_F:
        a._key=0
        a._next_window=0.
        reset()
        return false
    if a._key in [KEY_C,KEY_SPACE]:
        release(a,s)
        return true
    a.hint="已抓住台沿     F  登顶     空格 / C  松手"
    a._next_window=0.
    a._clip_tick=0.
    return true
