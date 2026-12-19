extends RefCounted
# Raise the physics capsule only after an upward sweep, a horizontal sweep
# and a surface test. Keep the visible body and camera continuous at the lip.
var supported:=false
var lip:=Vector3.ZERO
var towards:=Vector3.ZERO
var visual:=0.
var last_rise:=0.
var lower_floor:=0.
var count:=0
var _stride:=Vector3.ZERO
var _heading:=Vector3.ZERO
var _apex:=0.

func reset(a:CharacterBody3D):
    prepare_jump(0.)
    supported=false
    visual=0.
    count=0
    last_rise=0.
    a._model.position.y=0.

func walk_limit(a:CharacterBody3D,gait:=&"Walk") -> float:
    return a.surfaces.get_value(gait,"step_height",.26)

# A wall can require the compact takeoff even when a walk jump has enough
# range to land on its top. Retain the walking take's horizontal speed
# budget, provided the player continues pressing into a reachable tread.
func prepare_jump(apex:float) -> void:
    _apex=apex
    _heading=Vector3.ZERO
    _stride=Vector3.ZERO

func _plan_jump(a:CharacterBody3D,direction:Vector3,apex:float,pace:float) -> void:
    _heading=direction
    _stride=Vector3.ZERO
    if direction.is_zero_approx():return
    var origin:=a.global_position
    var gravity:float=a.jump_gravity()
    var up:=sqrt(2.*apex/gravity)
    var span:=2.*up*pace
    var pad:float=a._capsule.radius*.5
    # Measure the first riser relative to this takeoff. A high wall can
    # present a low step to a character approaching it from higher ground.
    var probe:=origin+Vector3.UP*.033
    var face:Dictionary=a.perception.ray(probe,probe+direction*span)
    if face.is_empty() or absf(face.normal.y)>.14 or not a.GroundPatch.safe_surface(face.collider):return
    var gap:=probe.distance_to(face.position)
    var target:=origin+direction*(gap+pad)
    var tread:Dictionary=a.perception.ground(target,apex+.01,.0)
    if tread.is_empty() or tread.rid!=face.rid or tread.shape!=face.shape:return
    var rise:float=tread.position.y-origin.y
    if rise<=.03 or rise+.004>apex:return
    var time:=up+sqrt(2.*(apex-rise)/gravity)
    _stride=direction*minf(pace,(gap+pad)/time)

func jump_pace(a:CharacterBody3D,direction:Vector3,pace:float) -> float:
    # Space and W can arrive in either order during the push-off.
    # Re-evaluate only a changed input, never redirect the body mid-air.
    if a._takeoff>0. and not _heading.is_equal_approx(direction):
        _plan_jump(a,direction,_apex,pace)
    var speed:=direction.dot(_stride)
    if speed<=0.:_stride=Vector3.ZERO
    return maxf(0.,speed)

# A raised landing can intercept a jump while R018 still has tucked
# knees. Project only to actual higher treads under the falling arc.
func landing_time(a:CharacterBody3D,dt:float) -> float:
    var gravity:float=a.jump_gravity()
    var down:float=-a.velocity.y+gravity*dt*.5
    if down<0.:return INF
    var pos:=a.global_position
    var window:=.115
    var depth:=down*window+.5*gravity*window*window
    var travel:=a.velocity.slide(Vector3.UP)
    # Sample under the projected sole, then confirm that the surface
    # still exists at the calculated impact time, even on a short tread.
    for probe in [pos+travel*window,pos]:
        var surface:Dictionary=a.perception.ground(probe,.015,depth+.004)
        if surface.is_empty() or not a.GroundPatch.safe_surface(surface.collider):continue
        var y:float=surface.position.y
        if y<=a._jump_floor+.03 or y>pos.y:continue
        var t:=(sqrt(down*down+2.*gravity*(pos.y-y))-down)/gravity
        if t>window:continue
        var foot:=pos+travel*t
        foot.y=y
        var hit:Dictionary=a.perception.ground(foot,.016,.016)
        if not hit.is_empty() and a.GroundPatch.safe_surface(hit.collider):return t
    return INF

func smooth_body(a:CharacterBody3D,dt:float):
    if a._action!=&"" or a._pose!=a.HEIGHT:supported=false
    visual=move_toward(visual,0.,dt*maxf(1.8,a.speed_mps*.95))
    a._model.position.y=visual

func fit_feet(a:CharacterBody3D,dt:float) -> void:
    if a._action!=&"" or a._pose!=a.HEIGHT or a.surfaces.active or a.practice.active or a.air_link.active:return
    var pos:=a.global_position
    var scale:float=a.fit.ratio
    var lead:=.13*scale+minf(.38,a.speed_mps*.085)
    var reach:=.70*scale+lead
    var limit:=walk_limit(a)
    var correction:=Vector2.ZERO
    for panel in a._panels:
        var box:AABB=a._panels[panel]
        var rise:=box.end.y-pos.y
        # During a step-to-jump the capsule has already risen but the
        # visible foot can still be pushing off the edge below it.
        if rise<minf(0.,visual)-.20*scale or rise>limit+.01:continue
        if pos.x<box.position.x-reach or pos.x>box.end.x+reach or pos.z<box.position.z-reach or pos.z>box.end.z+reach:continue
        # The sloping side of the capsule can lose floor contact while
        # a trailing foot is still on a raised edge.
        if not panel.is_in_group(&"office_tread") and (rise>.22*scale or not a.GroundPatch.safe_surface(panel)):continue
        if a._air_time>0. and not a.air_link.armed and rise>=0.:
            # Keep the trailing sole above the side clearance during a
            # walk-off. Otherwise 3 mm of sole clearance can cause the
            # 16 mm lateral guard to eject the entire pose sideways.
            box.position.y+=.018*scale
        correction=correction.max(a._sole.step_lift(box,lead))
    a.ref_links.plant.clear_tread(a,correction,dt)

# In a running approach the pelvis starts rising before the capsule
# reaches the vertical face. Use distance to the next actual tread.
func _approach_lift(a:CharacterBody3D,dir:Vector3,speed:float,limit:float) -> float:
    if speed<2.2:return 0.
    var radius:float=a._capsule.radius
    var advance:=speed*.15
    var at:=a.position+Vector3.UP*.033
    var hit:Dictionary=a.perception.ray(at,at+dir*(radius+advance))
    if hit.is_empty() or not hit.collider.is_in_group(&"office_tread") or -hit.normal.dot(dir)<.7:return 0.
    var top:AABB=a._panels[hit.collider]
    var rise:=top.end.y-a.position.y
    if rise<.03 or rise>limit+.001:return 0.
    var gap:=maxf(0.,at.distance_to(hit.position)-radius)
    return rise*.40*(1.-smoothstep(0.,advance,gap))

func _start(a:CharacterBody3D,dir:Vector3,travel:float,height:float) -> bool:
    var r:float=a._shape.shape.radius
    var at:=a.position+Vector3.UP*.033
    var face:Dictionary=a.perception.ray(at,at+dir*(travel+r+.020))
    if face.is_empty() or face.normal.y>.18 or face.normal.dot(dir)>-.43:return false
    if not face.collider is StaticBody3D or face.collider.is_in_group("no_traversal"):return false
    var offset:Vector3=face.position-face.normal*.057
    offset.y=a.position.y
    var top:Dictionary=a.perception.ray(offset+Vector3.UP*(height+.018),offset+Vector3.UP*.022)
    if top.is_empty() or top.normal.y<.94:return false
    var rise:float=top.position.y-a.position.y
    if rise<.029 or rise>height+.001:return false
    var perpendicular:=dir.cross(Vector3.UP)
    for k in [-1.,0.,1.]:
        var toe:Vector3=top.position+dir*(r*.50)+perpendicular*r*.51*float(k)
        var support:Dictionary=a.perception.ray(toe+Vector3.UP*.056,toe-Vector3.UP*.052)
        if support.is_empty() or support.normal.y<.94 or absf(support.position.y-toe.y)>.021:return false
    var lift:=Vector3.UP*(rise+.003)
    if not a.perception.standing_room(top.position+dir*r*.42):return false
    if not a.motor.step(lift,dir*(travel+.015)):return false
    # Preserve the visible pose for this tick; the body follows over
    # several frames instead of jumping the entire riser in 1/60 s.
    lower_floor=at.y-.033
    visual-=lift.y
    last_rise=rise
    lip=top.position
    towards=-face.normal
    count+=1
    supported=true
    return true

func walk(a:CharacterBody3D,dt:float,gait:StringName):
    var delta:=a.velocity.slide(Vector3.UP)*dt
    var limit:=walk_limit(a,gait)
    if supported:
        var test:Dictionary=a.perception.ray(lip+Vector3.UP*.04,lip-Vector3.UP*.05)
        if test.is_empty() or delta.dot(towards)<-.00001 or delta.length_squared()<.00000001:
            supported=false
    if not supported and delta.length_squared()>.00000001 and a.is_on_floor():
        var dir:=delta.normalized()
        if not _start(a,dir,delta.length(),limit):
            visual=maxf(visual,_approach_lift(a,dir,delta.length()/dt,limit))
    var snap:=a.floor_snap_length
    var old:=a.position
    if supported:a.velocity.y=0.
    a.motor.slide(0. if supported else maxf(snap,limit+.013))
    if supported:
        var foot:Dictionary=a.perception.ray(a.position+Vector3.UP*.018,a.position-Vector3.UP*.024)
        if not foot.is_empty() or a.is_on_wall() or a.is_on_ceiling():
            supported=false
            a.motor.snap_to_floor()
    var descent:=old.y-a.position.y
    if not supported and a.is_on_floor() and descent>.042 and descent<limit+.04:
        visual=minf(.31,visual+descent)
    a._model.position.y=visual
