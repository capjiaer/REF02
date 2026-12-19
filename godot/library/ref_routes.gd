extends RefCounted
## REF02 character.gd / terrain.gd. The same one-shot clock drives the
## retargeted animation and the controller. Only the measured faces of the
## practice obstacles can trigger these states, never a nearby guard rail.
const MotionPath = preload("res://library/motion_path.gd")
const START := {6:Vector3(31,0,.69),7:Vector3(39.08,0,.84),8:Vector3(36.92,0,.84),9:Vector3(45,0,.76)}
const GRAB := &"ref_036"
const LET_GO := &"ref_037"
const CLING := &"ref_035"
const STEP := &"ref_062"
const RUN := [&"ref_049",&"ref_050"]
const KICK := [&"ref_051",&"ref_052"]
const CLIMB := [&"ref_038",&"ref_039",&"ref_040",&"ref_041"]
const CLIMB_GAP := .412
const RUN_GAP := .835
const STEP_GAP := .51
var active:=false
var recovering:=false
var _retreat:=Vector3.ZERO
var wall:Node3D
var contacts:Dictionary={}
var box:AABB
var normal:=Vector3.ZERO
var along:=Vector3.ZERO
var _left:=false
var _base:=Vector3.ZERO
var _begin:=Vector3.ZERO
var _lead:=0.
var _airborne_grip:=false
var _approach:=0.
var _fall:=Vector3.ZERO
var _tread:=PackedVector3Array()
var _cool:=0.
var _release:Dictionary={}
var _kicked:=false
enum Catch { JUMP, FALL, REGRAB }
var _arrival:=Catch.JUMP
var _catch_time:=0.

func clear() -> void:
    _release={}
    _arrival=Catch.JUMP
    _kicked=false
    active=false
    recovering=false
    _retreat=Vector3.ZERO
    wall=null
    contacts.clear()
    _tread=PackedVector3Array()
    _cool=0.
    _lead=0.
    _airborne_grip=false
    _approach=0.

func cool(dt:float) -> void:
    _cool=maxf(0.,_cool-dt)

func _ray(a,offset:Vector3,length:Vector3) -> Dictionary:
    var p:Vector3=a.global_position+offset
    return a.perception.ray(p,p+length)

func _measure(a,hit:Dictionary,group:StringName) -> bool:
    if hit.is_empty() or not hit.collider.is_in_group(group) or hit.collider not in a._panels:
        return false
    var n:Vector3=hit.normal
    if absf(n.y)>.01:
        return false
    wall=hit.collider
    contacts={[hit.rid,hit.shape]:wall}
    box=a._panels[wall]
    normal=n
    if absf(a.global_position.y-box.position.y)>.045:
        return false
    # The wall course is made from axis-aligned static box shapes.
    if group==&"ref_run":
        along=a._facing.slide(n).normalized()
        if absf(n.x)<.999 or absf(n.dot(a._facing))>.34:
            return false
        var end_z:float=box.position.z if along.z<0. else box.end.z
        return absf(a.global_position.z-end_z)>2.45
    along=-n
    return n.z>.999 and a._facing.dot(along)>.88 and absf(a.global_position.x-box.get_center().x)<box.size.x*.5-.72

func _space(a,p:Vector3,against:=contacts) -> bool:
    var height:float=a.fit.standing(a.HEIGHT)
    return a.perception.capsule_clear(p+Vector3.UP*(height*.5+.012),
            (a.RADIUS-.008)*a.fit.ratio,height-.034,against)

func _step_ready(a) -> bool:
    if absf(box.size.y-.50)>.002 or box.size.z<2.3:
        return false
    _tread=a._anim.get_animation(STEP).get_meta("trajectory",PackedVector3Array())
    if _tread.size()<2:
        return false
    # The front half of the capsule may overlap the tread only on a
    # verified step. Test every baked sample against all other objects.
    for offset:Vector3 in _tread:
        if not _space(a,_base+along*offset.z+Vector3.UP*offset.y):
            return false
    var exit:Vector3=_base+along*_tread[-1].z+Vector3.UP*box.size.y
    for side in [-1,1]:
        var check:=_ray(a,exit-a.global_position+Vector3(side*.30,.12,0),Vector3.DOWN*.24)
        if check.is_empty() or check.collider!=wall or check.normal.y<.995:
            return false
    return true

func consider(a) -> bool:
    if _cool>0. or not a._anim.has_animation(GRAB):
        return false
    var request:bool=a._key==KEY_F or a._reach_buffer>0.
    var facing:Vector3=a._facing
    var hit:=_ray(a,Vector3.UP*.26,facing*1.16)
    var key:StringName
    var gap:=0.
    if _measure(a,hit,&"ref_climb"):
        a.hint="F  抓墙     W S  上下攀爬     A D  横移"
        key=GRAB
        gap=CLIMB_GAP
    elif _measure(a,hit,&"ref_step"):
        a.hint="F  迈上低台"
        key=STEP
        gap=STEP_GAP
    else:
        var right:=facing.cross(Vector3.UP)
        for sign_side in [-1,1]:
            hit=_ray(a,Vector3.UP*.85,right*1.18*sign_side)
            if _measure(a,hit,&"ref_run"):
                _left=sign_side<0
                key=RUN[0 if _left else 1]
                gap=RUN_GAP
                break
        if key==&"":
            return false
        if not a._is_running() or a._held.dot(along)<.65:
            # An F pressed at rest is only a hint. Do not turn a subsequent
            # sprint into a premature start, followed by a second F release.
            if a._held.dot(along)<.65 and a._key==KEY_F:
                a._reach_buffer=0.
                a._key=0
            a.hint="沿墙按 Shift + W 冲刺，再按 F 踏墙"
            return false
        a.hint="F  踏墙跑     上墙后按空格蹬离"
    if not request or a._jump_buffer>0. or not a._anim.has_animation(key):
        return false
    _begin=a.global_position
    var distance:float=(_begin-Vector3(hit.position)).dot(normal)
    _base=_begin+normal*(gap*a.body_scale-distance)
    _base.y=box.position.y+.003
    if not _space(a,_base) or (key==STEP and not _step_ready(a)):
        a._blocked=.62
        a._reach_buffer=0.
        a._key=0
        return true
    _airborne_grip=false
    _lead=clampf(_base.distance_to(_begin)/3.1,.0,.28)
    _approach=_lead
    a._links.cancel()
    a.air_link.clear()
    a._route.clear()
    a._blocked=0.
    a._reach_buffer=0.
    a._landing=0.
    a._jump_buffer=0.
    a._next_window=0.
    a._jump=a.JUMP
    a._key=0
    a._facing=along
    a.velocity=Vector3.ZERO
    active=true
    _switch(a,key)
    return true

# Only a voluntary release leaves a second grab available, and only on
# the same face. Never queue this F for the ground or for another ledge.
func regrip_input(a) -> void:
    if _release.is_empty() and not _kicked:return
    var releasing:bool=active and a._action==LET_GO
    if not releasing and (not recovering or a.is_on_floor()):
        _release={}
        _kicked=false
        return
    var requested:bool=a._key==KEY_F
    if requested:
        a._key=0
        a._reach_buffer=0.
        a._next_window=0.
    if _kicked:
        a.hint="已蹬离，落地后可再抓"
        return
    var target:=_release.body.get_ref() as StaticBody3D
    if not is_instance_valid(target) or not target.is_inside_tree() or not target.is_in_group(&"ref_climb"):return
    if a.position.y<=box.position.y+.05 or a._facing.dot(-normal)<.68:return
    var reach:float=1.24*a.body_scale
    var hit:=_ray(a,Vector3.UP*.92*a.body_scale,-normal*reach)
    if hit.is_empty() or hit.collider!=target or hit.shape!=_release.shape or hit.normal.dot(normal)<.995:return
    if not requested:
        a.hint="F  重新抓墙"
        return
    if air_grab(a,hit,Catch.REGRAB):
        _release={}
        recovering=false
        _cool=0.

# Feedback reports state changes, including a catch short enough to be
# missed by a later screenshot. It does not collect keyboard events.
func climb_state(a) -> String:
    if _kicked and recovering:return "蹬离"
    if not _release.is_empty() and (active or recovering):return "松手下落"
    if not active:return ""
    if a._action==GRAB:
        if _arrival==Catch.FALL:return "下落抓墙"
        return "重新抓墙" if _arrival==Catch.REGRAB else "抓墙"
    if a._action==CLING:return "悬停"
    if a._action in CLIMB:return "攀爬"
    return ""

func air_grab(a,hit:Dictionary,mode:=Catch.JUMP) -> bool:
    var brake:=mode!=Catch.JUMP
    if (_cool>0. and mode!=Catch.REGRAB) or hit.collider not in a._panels or hit.normal.z<.995:return false
    var target:AABB=a._panels[hit.collider]
    var edge:=.69 if brake else .72
    if absf(a.position.x-target.get_center().x)>target.size.x*.5-edge+.00001:return false
    var stand:float=a.position.z-target.end.z
    var overhead:float=(1.49 if brake and a.office else 1.86)*a.body_scale
    var near:float=.24*a.body_scale if brake else .24
    var far:float=1.24*a.body_scale if brake else 1.24
    if stand<near or stand>far or a.position.y>target.end.y-overhead+.00001:return false
    var goal:Vector3=a.position
    goal.z=target.end.z+CLIMB_GAP*a.body_scale
    var lead:=clampf(goal.distance_to(a.position)/3.9,.0,.22)
    var support:={[hit.rid,hit.shape]:hit.collider}
    if brake:
        if a.position.y<=target.position.y+.05:return false
        # Stop the release's fall over a short braking interval. Resuming
        # must never yield the nine centimetres of a fresh upward grab.
        var speed:float=maxf(0.,a._elapsed-.10)*a.GRAVITY if active else maxf(0.,-a.velocity.y)
        lead=maxf(.115,lead)
        goal.y=maxf(target.position.y+.046,goal.y-speed*lead*.5)
        if absf(hit.position.z-target.end.z)>.01 or not a.perception.clear_transfer(goal,support):return false
    # Do not mutate an in-progress release unless the entire catch fits.
    if not _space(a,goal,support):return false
    normal=Vector3.BACK
    wall=hit.collider
    contacts=support
    box=target
    _base=goal
    _begin=a.position
    _airborne_grip=true
    _lead=lead
    _arrival=mode
    _catch_time=0.
    _approach=0.
    a._links.cancel()
    a._route.clear()
    var pair:Dictionary=a.ref_links.FLOW.REGRAB if brake else a.ref_links.pair(a._anim,&"Grab")
    if mode==Catch.FALL:
        pair=pair.duplicate()
        pair.source="fall"
    if not pair.has("entry"):
        pair=a.ref_links.RULES.window(&"Jump" if a.velocity.y>0. else &"Fall",&"Grab",0.,21,false)
    a.air_link.clear()
    a._reach_buffer=0.
    a._jump_buffer=0.
    a._takeoff=0.
    a._air_time=0.
    a.velocity=Vector3.ZERO
    a._facing=Vector3.FORWARD
    active=true
    _switch(a,GRAB)
    if brake or a.choices.chained:
        var offset:float=(int(pair.entry)-1)/a.ref_links.RULES.fps
        a._elapsed=offset/a._action_rate
        a._anim.seek(offset,false)
        a.ref_links.last_entry=pair.duplicate()
        a.ref_links.last_entry.clip="ref_036"
    return true

func _switch(a,key:StringName,phase:=0.) -> void:
    var clip:Animation=a._anim.get_animation(key)
    a._action=key
    a._start=a.global_position
    a._elapsed=0.
    a._duration=float(clip.get_meta("ref_settings",{}).get("duration",clip.length))
    # Give the hands time to unroll. The original 1.47 s source played
    # at .32 s rotated some wrists by 40 degrees in one 120 Hz interval.
    if key==GRAB or key==LET_GO:
        a._duration=.60 if key==GRAB else .54
    a._action_rate=1.
    if key not in RUN and clip.loop_mode==Animation.LOOP_NONE:
        a._action_rate=clip.length/a._duration
    if _approach>0.:
        return
    var ease:=.18 if key==GRAB else (.13 if key in CLIMB or key in RUN else .09)
    if _arrival!=Catch.JUMP and key==GRAB:ease=a.ref_links.FLOW.REGRAB.blend
    a._bridge.capture(a._anim,ease,false)
    a._play(key,clip.get_meta("title"),0.,a._action_rate)
    if phase>0.:
        a._anim.seek(phase*clip.length,false)

func _detach(a,v:Vector3,land:=false) -> void:
    var prior:=_retreat
    clear()
    _retreat=prior
    _cool=.32
    a._finish_action()
    a._next_window=0.
    a._key=0
    a._launch_plane=box.position.y
    if land:
        a.motor.settle()
        a._air_time=0.
        if a.is_on_floor():
            a.velocity=v.slide(Vector3.UP)
            return
    a.velocity=v
    recovering=true
    a._air_time=.11
    a._bridge.capture(a._anim,.145,false)
    a._play(a.JUMP[1],"离墙下落",.12)
    # move_and_collide does not refresh the stored floor flag. Let the
    # next input see the actual takeoff, even at a coarse physics rate.
    a.motor.slide()

func align_surface(a,dt:float,faces:Array[Dictionary]=[]) -> void:
    # Evaluate the skinned finger, knuckle, knee and shoe support *after*
    # mixing clips. Two clear end poses can still intersect in between.
    var contact:bool=a.surfaces.active and (a.surfaces.grip.from_fall or a.surfaces._from_wall)
    var crossing:bool=a.surfaces.grip.letting_go or (contact and a._bridge.busy())
    var taking_off:bool=a._flight!=null and a._flight.terrain.active and a._flight.phase(a._elapsed)<.36
    var approaching:bool=taking_off and (a._flight.terrain.hurdle.active or not a._flight.terrain.rear_hit.is_empty())
    var grade:bool=a.surfaces.active and a.surfaces.terrain.graded_mount()
    var delta:Vector3=a.air_link.wall_offset(a,_retreat,dt)
    if not a.surfaces.fall_normal.is_zero_approx() and not active and not crossing:
        var normal_out:Vector3=a.surfaces.fall_normal
        delta=normal_out*a._sole.clear_edge(normal_out,a.surfaces.fall_edge+_retreat,.016,Vector3.UP,.16*a.body_scale)
    if faces.is_empty() and not active and not crossing and not approaching and not grade and _retreat==Vector3.ZERO and delta==Vector3.ZERO:
        return
    if approaching:
        var route=a._flight.terrain
        var obstacle=route.hurdle
        var hit:Dictionary=obstacle.contact if obstacle.active else route.rear_hit
        var away:Vector3=hit.normal
        var edge:Vector3=hit.position
        edge.y=a._start.y+(obstacle.rise if obstacle.active else route._behind_top)
        delta=away*a._sole.clear_edge(away,edge+_retreat,.022)
        if obstacle.active and not route.rear_hit.is_empty():
            # The opposite wall may be nearer a swinging hand than either
            # shoe. Test the blended pose even if the motor has ample room.
            var rear:Vector3=route.rear_hit.normal
            var lip:Vector3=route.rear_hit.position
            lip.y=a._start.y+route._behind_top
            var back:float=a._sole.clear_edge(rear,lip+_retreat,.012)
            if back>0. and delta.is_zero_approx():delta=rear*back
    elif grade:
        # Let low hanging fingertips approach the vertical face before
        # raising them onto the plane. Never lift a whole body for a toe.
        var shelf=a.surfaces.terrain
        var n:Vector3=shelf.normal
        delta=n*a._sole.clear_edge(n,shelf.top+_retreat,.003,shelf.top_up)
    elif crossing:
        var n:Vector3=a.surfaces.terrain.normal
        var pad:=.010
        var lead:=0.
        var grip=a.surfaces.grip
        if grip.from_fall and grip.frame>a.surfaces._sample_first:
            # The forehead can reach the corner while the released pose
            # is still blending. Ease out the allowance before palm contact.
            var phase:float=(a._elapsed*60.-a.surfaces._sample_first)/(grip.frame-a.surfaces._sample_first)
            var early:=1.-smoothstep(.04,.65,phase)
            pad+=.024*early
            lead=.095*early*a.body_scale
        delta=n*a._sole.clear_edge(n,a.surfaces.terrain.top+_retreat,pad,Vector3.UP,lead)
    elif active and a._action!=STEP:
        var axis:Vector3=a._anim.get_parent().global_basis.transposed()*normal
        var face:=box.get_center()+normal*box.size*.5
        var distance:float=(a.global_position-face).dot(normal)
        if distance<1.40:
            var minimum:float=a._sole.lowest(true,axis)
            delta=normal*maxf(0.,(.012 if a.office else .006)-distance-minimum)
    if faces.is_empty() and delta.length_squared()>_retreat.length_squared():
        _retreat=delta
    else:
        # Relax in the free direction. Keep the other component when
        # one wall comes closer as its perpendicular neighbour recedes.
        var speed:=2.55 if a.air_link.active else 1.12
        var next:=_retreat.move_toward(delta,dt*speed)
        for face in faces:
            var n:Vector3=face.normal
            next+=n*maxf(0.,(delta-next).dot(n))
        _retreat=panel_offset(a,faces,next)
    a._model.position.x=_retreat.x
    a._model.position.z=_retreat.z

# Project the actual skin against finite panels. A correction at the
# end of the first wall can put the tip of the shoe inside its neighbour.
# Revisit that face with the corrected point, without extending the wall.
func panel_offset(a,faces:Array[Dictionary],candidate:Vector3) -> Vector3:
    if faces.is_empty():return candidate
    var prone:bool=a._pose==a.PRONE or a._goal==a.PRONE
    var bound:float=a.fit.height*(.50 if prone else .36)
    for pass_id in mini(2,faces.size()):
        var unchanged:=candidate
        for face in faces:
            var n:Vector3=face.normal
            var need:float=a._sole.clear_panel(n,face.top+_retreat-candidate,face.span,face.depth)
            if need<=.0001:continue
            var limit:=bound
            for other in faces:
                var against:float=-other.normal.dot(n)
                if against<.01:continue
                var distance:float=(a.global_position-other.top).dot(other.normal)
                limit=minf(limit,maxf(0.,distance-a._capsule.radius)/against)
            candidate+=n*maxf(0.,minf(limit-candidate.dot(n),need))
        if candidate.is_equal_approx(unchanged):break
    return candidate

func _climb(a,dt:float,x:int,z:int) -> void:
    a.hint="W S  上下     A D  横移     空格  蹬离     F  松手"
    if a._key in [KEY_F,KEY_C]:
        _release={"body":weakref(wall),"shape":contacts.keys()[0][1]}
        _switch(a,LET_GO)
        return
    if a._key==KEY_SPACE:
        _detach(a,normal*3.25+Vector3.UP*4.9)
        _kicked=recovering
        return
    var old:Vector3=a.global_position
    var goal:=old
    var vertical:float=a._anim.get_animation(CLIMB[0 if z<0 else 1]).get_meta("speed_mps")
    var lateral:float=a._anim.get_animation(CLIMB[2 if x<0 else 3]).get_meta("speed_mps")
    var speed:=Vector2(x,-z).normalized()*Vector2(lateral,vertical)
    var overhead:float=(1.49 if a.office else 1.89)*a.body_scale
    goal.x=clampf(old.x+speed.x*dt,box.position.x+.69,box.end.x-.69)
    goal.y=clampf(old.y+speed.y*dt,box.position.y+.046,box.end.y-overhead)
    goal.z=box.end.z+CLIMB_GAP*a.body_scale
    if z>0 and goal.y<=box.position.y+.047:
        _switch(a,LET_GO)
        return
    a.motor.move(goal-old)
    var delta:Vector3=a.global_position-old
    var move:=CLING
    if absf(delta.x)>.0001 or absf(delta.y)>.0001:
        if absf(delta.x)>absf(delta.y):
            move=CLIMB[2 if delta.x<0. else 3]
        else:
            move=CLIMB[0 if delta.y>0. else 1]
    if move!=a._action:
        var phase:=0.
        if a._action in CLIMB and move in CLIMB:
            phase=a._anim.current_animation_position/a._anim.current_animation_length
            if (move in [CLIMB[0],CLIMB[1]])==(a._action in [CLIMB[0],CLIMB[1]]):
                phase=fposmod(1.-phase,1.)
        _switch(a,move,phase)
    if goal.y>=box.end.y-overhead-.005:
        if a.office and z<0 and a.surfaces.crest(a):return
        a.hint="已到攀爬区上沿     A D  横移     S  下攀     空格  蹬离"

func _run(a,dt:float) -> void:
    a.hint="空格  蹬墙跳出     F  离墙"
    if a._key==KEY_SPACE:
        _fall=along*3.9+normal*4.25+Vector3.UP*5.25
        _switch(a,KICK[0 if _left else 1])
        return
    var hit:=_ray(a,Vector3.UP*.85,-normal*1.18)
    var pace:float=a._anim.get_animation(a._action).get_meta("speed_mps")
    var speed:Vector3=along*pace+Vector3.UP*(3.1-4.70*a._elapsed)
    if a._held.dot(along)<.18 or a._key==KEY_F or a._elapsed>=a._duration or hit.is_empty() or hit.collider!=wall:
        _detach(a,speed+normal*.78)
        return
    var distance:float=(a.global_position-Vector3(hit.position)).dot(normal)
    speed+=normal*clampf((RUN_GAP*a.body_scale-distance)*12.,-2.4,2.4)
    if a.motor.move(speed*dt):
        _detach(a,normal*.8+Vector3.DOWN)

func tick(a,dt:float,x:int,z:int) -> void:
    if not is_instance_valid(wall) or not wall.is_inside_tree():
        _detach(a,Vector3.DOWN)
        return
    if _approach>0.:
        _approach=maxf(0.,_approach-dt)
        var dest:=_begin.lerp(_base,1.-_approach/_lead)
        if a.motor.move(dest-a.global_position):
            _detach(a,Vector3.ZERO,true)
            return
        if _approach<=0.:
            _switch(a,a._action)
            a._clip_tick=0.
        else:
            a._play(&"walk","靠近支撑面",.055)
        return
    a._elapsed+=dt
    var t:=clampf(a._elapsed/a._duration,0.,1.)
    var key:StringName=a._action
    if key==GRAB:
        var brake:=_arrival!=Catch.JUMP
        var steering:=brake and _catch_time>=_lead and (x!=0 or z!=0)
        if steering or ((brake or t>=.30) and a._key in [KEY_F,KEY_C,KEY_SPACE]):
            _climb(a,dt,x,z)
            return
        var dest:=_base+Vector3.UP*.09*smoothstep(.24,.74,t)
        if brake:
            _catch_time+=dt
            var u:=minf(1.,_catch_time/_lead)
            dest=_begin.lerp(_base,smoothstep(0.,1.,u))
            dest.y=lerpf(_begin.y,_base.y,u*(2.-u))
        elif _airborne_grip and _lead>0.:dest=_begin.lerp(dest,smoothstep(0.,_lead,a._elapsed))
        if a.motor.move(dest-a.global_position):
            _detach(a,Vector3.DOWN)
        elif t>=1.:
            _switch(a,CLING)
    elif key==LET_GO:
        var destination:Vector3=a._start+normal*(.29*smoothstep(.31,1.,t))
        var drop:float=maxf(0.,a._elapsed-.10)
        destination.y=maxf(box.position.y+.003,a._start.y-.5*a.GRAVITY*drop*drop)
        a.motor.move(destination-a.global_position)
        if t>=1.:
            var available:=_release
            _detach(a,normal*1.15+Vector3.DOWN*(drop*a.GRAVITY),destination.y<box.position.y+.018)
            if recovering and not a.is_on_floor():_release=available
    elif key==STEP:
        var offset:=MotionPath.sample(_tread,t)
        var position:=_base+along*offset.z+Vector3.UP*offset.y
        if not a.motor.transfer(position,contacts):
            _detach(a,Vector3.DOWN)
            return
        if t>=1.:
            _detach(a,along*1.62 if a._held.dot(along)>.5 else Vector3.ZERO,true)
    elif key in RUN:
        _run(a,dt)
    elif key in KICK:
        _fall.y-=a.GRAVITY*dt
        if a.motor.move(_fall*dt):
            _detach(a,Vector3.DOWN)
        elif t>=1.:
            _detach(a,_fall)
    else:
        _climb(a,dt,x,z)
