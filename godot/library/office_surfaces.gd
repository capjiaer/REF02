extends RefCounted
## Bind REF02's measured routes to the fitted rigs. The same donor solver
## handles a wall of any depth, the end of a staircase and an open lintel.
const Contact=preload("res://library/links/surface_contact.gd")
const Terrain=preload("res://library/links/terrain.gd")
const Path=preload("res://library/links/surface_path.gd")
const CLIPS:={&"StepUp":&"ref_062",&"LedgeUp":&"ref_063",&"ReachUp":&"ref_064",&"Vault":&"ref_034",&"Mantle":&"ref_042"}
var terrain:=Terrain.new()
var grip:=preload("res://library/links/flip_grip.gd").new()
var stairs:=preload("res://library/links/stairs.gd").new()
var active:=false
var air_request:=false
var _data:={}
var _arc:=PackedVector3Array()
var _plane:=0.
var _sample_first:=0
var _clock:=0.
var _cooldown:=0.
var _pending:=0.
var _fall_buffer:=0.
var fall_normal:=Vector3.ZERO
var fall_edge:=Vector3.ZERO
var seeking_wall:=false
var failed_at:=""
var _origin:=Vector3.ZERO
var _from_wall:=false
var _profile:Dictionary
var size_factor:=1.
var _onto:=&""
var _resume:=0.

func bind(player:AnimationPlayer):
    _data.clear()
    for key in CLIPS:
        if player.has_animation(CLIPS[key]):
            _data[key]=player.get_animation(CLIPS[key]).get_meta("ref_settings",{})
    _data[&"Walk"]=player.get_animation(&"ref_002").get_meta("ref_settings",{})

func reset(a):
    terrain.clear()
    stairs.reset(a)
    grip.reset()
    _fall_buffer=0.
    fall_normal=Vector3.ZERO
    seeking_wall=false
    air_request=false
    active=false
    _pending=0.
    _cooldown=0.
    _from_wall=false
    _arc.clear()

func get_value(kind:StringName,key:String,fallback:=0.) -> float:
    var value:=float(_data.get(kind,{}).get(key,fallback))
    return value*size_factor if key=="max_wall" else value

# F can be held through a fall or tapped shortly before contact. Consume
# the request here so it cannot trigger a ground route after landing.
func _fall_input(a,dt:float,held:bool) -> bool:
    _fall_buffer=maxf(0.,_fall_buffer-dt)
    if active or a._action!=&"" or a._takeoff>0. or a._pose!=a.HEIGHT \
            or a.velocity.y>=0. or a.is_on_floor() or stairs.supported \
            or a.air_link.active or grip.pending() or a.practice.recovering:
        _fall_buffer=0.
        return false
    if a._key==KEY_F:_fall_buffer=a.ref_links.RULES.air_grab_buffer
    # A normal jump still owns F on the way down. A jump off a platform
    # becomes a fall once the feet go below the plane it launched from.
    if a.air_link.armed and a.position.y>=a._jump_floor:return false
    if a._key==KEY_F:
        a._key=0
        a._reach_buffer=0.
        if a._next_key==KEY_F:a._next_window=0.
    seeking_wall=held or _fall_buffer>0.
    if seeking_wall:
        _pending=0.
        air_request=false
    elif a.air_link.armed:return false
    var scale:float=a.body_scale
    var facing:Vector3=a._facing
    var from:Vector3=a.position+Vector3.UP*.12*scale
    var hit:Dictionary=a.perception.ray(from,from+facing*1.24*scale)
    if hit.is_empty() and seeking_wall:
        from.y+=.84*scale
        hit=a.perception.ray(from,from+facing*1.24*scale)
    if hit.is_empty() or hit.normal.dot(facing)>-.68 or absf(hit.normal.y)>.01:return seeking_wall
    if not a.GroundPatch.safe_surface(hit.collider):return seeking_wall
    var top:=Terrain.face_top(a,hit,a.position.y)
    if is_finite(top):
        fall_normal=hit.normal
        fall_edge=hit.position
        fall_edge.y=top
    if not seeking_wall or _cooldown>0.:return seeking_wall
    var caught:=false
    if hit.collider.is_in_group(&"ref_climb") and hit.normal.z>.995:
        # A low ray sees the feet first. Verify a reachable, unobstructed
        # hand path to this same face before committing to the grab.
        var chest:Vector3=a.position+Vector3.UP*.92*scale
        var hand:Dictionary=a.perception.ray(chest,chest-hit.normal*1.24*scale)
        if hand.get("rid")==hit.rid and hand.get("shape")==hit.shape:
            caught=a.practice.air_grab(a,hand,a.practice.Catch.FALL)
    elif a.office:
        caught=grip.try_fall(a,self,hit)
    if caught:
        seeking_wall=false
        _fall_buffer=0.
        a._carry_fall=false
        a._blocked=0.
        a._next_window=0.
        a._jump=a.JUMP
    return true

func step(a,dt:float,held:=false):
    fall_normal=Vector3.ZERO
    seeking_wall=false
    _cooldown=maxf(0.,_cooldown-dt)
    _pending=maxf(0.,_pending-dt)
    grip.seek(a,self)
    if grip.frame>=0 or grip.letting_go:return
    if _fall_input(a,dt,held) or not a.office:return
    if not a.air_link.armed:
        air_request=false
    if a._key==KEY_F and not a.air_link.active:
        if a.air_link.armed:
            air_request=true
        elif a._action==&"":
            _pending=.23
    if air_request and a.air_link.armed and not a.is_on_floor() and a._action==&"":
        if consider(a,true):
            a._key=0
            a._next_window=0.
    if a._action!=&"" or a._pose!=a.HEIGHT:
        stairs.supported=false
    stairs.smooth_body(a,dt)

func _mount_from_wall(a) -> bool:
    var box:AABB=a.practice.box
    var grip:=Vector3(a.position.x,box.end.y,box.end.z)
    var end:Vector3=grip-Vector3.BACK*.69*a.body_scale+Vector3.UP*.004
    if not Terrain.supported(a,end,Vector3.FORWARD):return false
    terrain.clear()
    terrain.surface=a.practice.wall
    terrain.contacts=a.practice.contacts.duplicate()
    terrain.normal=Vector3.BACK
    terrain.side=Vector3.LEFT
    terrain.scale=a.body_scale
    terrain.origin=a.position
    terrain.kind=&"Mantle"
    terrain.edge=grip
    terrain.top=grip
    terrain.base_y=box.position.y
    terrain.depth=box.size.z
    terrain.finish=end
    _from_wall=true
    if not _prepare(a):return false
    var pair:Dictionary=a.ref_links.pair(a._anim,&"Mantle")
    var previous:Vector3=a.practice._retreat
    a.practice.clear()
    a.practice._retreat=previous
    _begin(a,pair)
    return true

func crest(a) -> bool:
    if a.office and not active:
        return _mount_from_wall(a)
    return false

func consider(a,air:=false) -> bool:
    if not a.office or _cooldown>0. or active:return false
    var heading:Vector3=a._facing
    var hit:=Terrain.forward_hit(a,heading,air)
    if hit.is_empty():return false
    var body:Node=hit.collider
    if not a.GroundPatch.safe_surface(body):return false
    # A dedicated route owns an interaction only when it accepts that
    # contact. Other faces of the same solid can expose ordinary ledges.
    if air and body.is_in_group(&"ref_climb") and a.practice.air_grab(a,hit):return true
    if not air:
        if a.hint=="":
            a.hint="F  攀上台面或翻越     空格后按 F  空中接入"
            if a.mountain:
                var top_y:float=Terrain.face_top(a,hit,a.position.y)
                var court:bool=a.choices.chained and a.choices.selected.jump=="company"
                var ceiling:float=Terrain.air_reach(a)+a.jump_apex(a.JUMP,court)
                if is_finite(top_y) and top_y-a.position.y>ceiling+.01:
                    a.hint="前方墙沿超出跳抓高度     A / D + X  试侧翻"
        if _pending<=0. and a._key!=KEY_F and a._reach_buffer<=0.:return false
    _from_wall=false
    if not terrain.inspect(a,hit,air):
        if not air:a.hint=terrain.reason
        return false
    for route in terrain.routes:
        terrain.choose(route)
        if not _prepare(a):continue
        var handoff:Dictionary=a.ref_links.pair(a._anim,terrain.kind)
        _begin(a,handoff)
        return true
    if not air:a.hint="落脚或头顶空间不足"
    return false

func _base_pos(u:float) -> Vector3:
    if terrain.kind==&"Vault":
        if terrain.entering_from_air:return terrain.air_vault(u)
        return Path.point(&"Vault",terrain.origin,terrain.finish,terrain.top.y,u)
    if terrain.kind==&"Mantle":
        return Path.point(&"Mantle",terrain.origin,terrain.finish,terrain.top.y,u)
    return terrain.position_at(u)

func _height(section:Array,offset:float,gap:=.009) -> float:
    # Local +Z faces the leading edge. Each slice stores the lowest skinned
    # vertex at that depth, including the fingers and toe tips.
    var cell:float=_profile.step_mm
    var start:=maxi(1,1+floori(((-offset-.016)*1000./size_factor-section[0])/cell))
    var end:=mini(section.size()-1,1+floori(((terrain.depth-offset+.016)*1000./size_factor-section[0])/cell))
    var y:float=terrain.base_y
    if start>end:return y
    var bottom:=99999.
    for j in range(start,end+1):bottom=minf(bottom,section[j])
    return maxf(y,terrain.top.y+gap-bottom*.001*size_factor)

# Invert the height test. On the approach a fingertip sometimes reaches a
# higher part of the rim one frame early. Keep the root just outside until
# the same recorded pose can support the height without a vertical snap.
func _approach_depth(section:Array,z:float,ceiling:float) -> float:
    var cell:float=_profile.step_mm*.001*size_factor
    var origin:float=section[0]*.001*size_factor
    var first:=maxi(1,1+floori((-z-.016-origin)/cell))
    for j in range(section.size()-1,first-1,-1):
        if section[j]*.001*size_factor<ceiling:
            return minf(z,-origin-j*cell-.0161)
    return z

func _prepare(a) -> bool:
    failed_at=""
    var clip:StringName=CLIPS[terrain.kind]
    var take:Animation=a._anim.get_animation(clip)
    if not take or not take.has_meta("obstacle_profile"):return false
    _profile=take.get_meta("obstacle_profile")
    var raw:Array=_profile.frames
    _sample_first=mini(raw.size()-2,roundi((raw.size()-1)*terrain.entry_phase))
    var contact:=Contact.new()
    var duration:=get_value(terrain.kind,"duration",take.length)
    var assisted:=contact.prepare(terrain,_profile,size_factor,_sample_first,duration)
    if assisted:_sample_first=contact.entry
    var count:=raw.size()-_sample_first
    var heading:=-terrain.normal
    if not Terrain.supported(a,terrain.finish,heading,.03,Vector3.UP if terrain.across else terrain.top_up):return false
    # A held catch has already checked both soles and the two-hand
    # patch. Allow a shorter stopping stance than a running dismount.
    if not terrain.across and grip.frame<0 and terrain.depth<.56*a.body_scale:return false
    var offset:=PackedFloat32Array()
    offset.resize(count)
    _arc.clear()
    var grade:=terrain.graded_mount()
    var lead:=grade and not terrain.entering_from_air
    var step_y:=.061 if assisted else .042
    var plant_z:=0.
    if lead and assisted:
        var span:=maxi(1,contact.first-_sample_first)
        var anchor:=contact.point(contact.first)
        plant_z=(anchor-terrain.top).dot(heading)
        step_y=maxf(step_y,(anchor.y-terrain.origin.y)/span+.002)
    var high_side:=absf(terrain.top_up.dot(terrain.side))*.265*terrain.scale/terrain.top_up.y
    for i in count:
        var u:=i/float(count-1)
        var p:=contact.point(_sample_first+i) if assisted else _base_pos(u)
        if grip.frame>=0:p=grip.point(_sample_first+i,p)
        var section:Array=raw[_sample_first+i]
        var z:float=(p-terrain.top).dot(heading)
        var lift:=maxf(0.,_height(section,z)-p.y)
        var score:=lift*lift
        var ds:=0.
        # Sample zero is still the outgoing standing pose. On an incline
        # find room for the approaching hand along the normal before
        # computing the height envelope. The real first point stays fixed.
        if score>.0001 and (i>0 or lead) and i<count-1:
            # Move a knee back from the leading face before lifting the
            # entire root. On exit the trailing heel needs room in front.
            var sign_step:=1. if terrain.across and u>.53 else -1.
            for j in range(1,23):
                var delta:=j*.018*sign_step
                if 1.1*delta*delta>score:break
                var h:=maxf(0.,_height(section,z+delta)-p.y)
                var cost:=1.1*delta*delta+h*h
                if cost<score:
                    score=cost
                    ds=delta
        _arc.append(p)
        offset[i]=ds
    for k in 3:
        var copy:=offset.duplicate()
        for i in range(1,count-1):
            offset[i]=(copy[i-1]+2.*copy[i]+copy[i+1])*.25
    for i in count:
        var p:=_arc[i]+heading*offset[i]
        var z:float=(p-terrain.top).dot(heading)
        # Test both supports. A trailing foot can still be close to the
        # ground while the leading hand is already above the far surface.
        var floor_y:float=terrain.base_y+.004-float(raw[_sample_first+i].slice(1).min())*.001*size_factor
        var frame:=_sample_first+i
        var gripping:=assisted and contact.near_support(frame)
        var gap:=.003 if gripping else .009
        if grade:
            # Meet a known palm or toe at its measured level. A two-hand
            # reach needs the higher side of the support patch.
            if assisted and frame<=contact.last+1:gap+=contact.support_delta
            elif not assisted:gap+=high_side*(1.-smoothstep(.53,.83,i/float(count-1)))
        if lead and i>0 and i<count-1 and (not assisted or frame<contact.first):
            var low:=terrain.top.y+gap-terrain.origin.y-step_y*i
            if low>0.:
                var adjusted:=_approach_depth(raw[frame],z,low)
                for j in [frame-1,frame+1]:
                    adjusted=_approach_depth(raw[j],adjusted,low-.020)
                if assisted:
                    # Keep the hand's first bearing point reachable. Start
                    # lifting earlier instead of rushing into the last key.
                    var reachable:=plant_z-.066*terrain.scale*(contact.first-frame)
                    adjusted=maxf(adjusted,minf(z,reachable))
                adjusted=maxf(z-offset[i]-.396,adjusted)
                p+=heading*(adjusted-z)
                z=adjusted
        var required:=maxf(floor_y,_height(raw[frame],z,gap))
        # During support the supporting limb's vertical velocity cancels the root's.
        if i>0 and i<count-1:
            for n in [frame-1,frame+1]:
                var travel:=.020
                if gripping:travel=maxf(travel,contact.support_travel(frame,n))
                required=maxf(required,_height(raw[n],z,gap)-travel)
        if lead:
            # Sample zero is the outgoing stand. The live skin is measured
            # again after blending each frame in the movement controller.
            var blend:=smoothstep(0.,.09,i*duration/float(raw.size()-1))
            required=lerpf(p.y,required,blend)
            p=_arc[i].lerp(p,blend)
        p.y=maxf(p.y,required)
        _arc[i]=p
    if lead and assisted:
        for i in range(1,contact.first-_sample_first+1):
            step_y=maxf(step_y,minf(.10,(_arc[i].y-terrain.origin.y)/i))
    # A bounded envelope smooths the support switch without cutting corners
    # through the physical edge. Only lift a sample, never push it downward.
    for k in 2:
        for j in range(count-1):
            var i:=count-1-j if k else j
            var neighbour:=i-1 if k else i+1
            if grade:
                # Propagate a required rise across the whole approach.
                _arc[neighbour].y=maxf(_arc[neighbour].y,_arc[i].y-step_y)
            else:
                _arc[i].y=maxf(_arc[i].y,_arc[neighbour].y-.080)
    for k in 2:
        var copy:=_arc.duplicate()
        for i in range(1,count-1):
            # The stored support path already cancels the moving sole
            # or palm. A second low-pass filter lifts it off the surface.
            var f:=_sample_first+i
            var weight:=.06 if assisted and f>=contact.first and f<=contact.last else .25
            _arc[i].y+=maxf(0.,copy[i-1].y+copy[i+1].y-2.*copy[i].y)*weight
    # Frame from the verified two-palm bank. The conservative clearance
    # margin for a free swing would leave the fingertips in the air here.
    if grip.frame>=0:
        var held:=grip.frame-_sample_first
        if held<=0 or held>=count-1:return false
        _arc[held]=grip.point(grip.frame,_arc[held])
        if grip.from_fall:
            grip.brake(a,self)
            count=_arc.size()
    if _arc[0].distance_to(terrain.origin)>.18 or _arc[-1].distance_to(terrain.finish)>.065:
        failed_at="落脚高差 %s / %s"%[_arc[0]-terrain.origin,_arc[-1]-terrain.finish]
        return false
    _arc[0]=terrain.origin
    _arc[-1]=terrain.finish
    # Check the approach, the highest pose, the support and the finish.
    # During playback the motor sweeps each actual displacement.
    var peak:=0
    for i in range(1,count):
        if _arc[i].y>_arc[peak].y:peak=i
    for i in [0,peak,clampi(grip.frame-_sample_first if grip.frame>=0 else count/2,0,count-1),count-1]:
        var p:=_arc[i]
        if not terrain.has_headroom(a,p) or not a.perception.standing_room(p,terrain.contacts):
            failed_at="净空 %d / %s"%[i,p]
            return false
    return true

func _begin(a,pair:Dictionary) -> void:
    var key:StringName=CLIPS[terrain.kind]
    var take:Animation=a._anim.get_animation(key)
    _onto=key
    _origin=a.position
    _plane=terrain.base_y
    _resume=terrain.launch_speed
    _pending=0.
    _clock=0.
    air_request=false
    active=true
    a._next_window=0.
    a._jump_buffer=0.
    a._reach_buffer=0.
    a._takeoff=0.
    a._landing=0.
    a._air_time=0.
    a._flight=null
    a._facing=-terrain.normal
    a._axis=a._facing
    a._start=a.position
    a._links.cancel()
    a.air_link.clear()
    a._action=key
    a._duration=take.length
    a._elapsed=_sample_first/60.
    a._action_rate=take.length/maxf(.1,get_value(terrain.kind,"duration",take.length))
    a.velocity=Vector3.ZERO
    a.ref_links.opening=pair
    a.ref_links.begin(a,key)
    var blend:=float(pair.get("blend",.105)) if a.choices.chained else .105
    if grip.from_fall:blend=minf(.185,(grip.frame-_sample_first)/(60.*a._action_rate))
    a._bridge.capture(a._anim,blend,false)
    a._play(key,take.get_meta("title").trim_suffix(" · 公司版"),0.,a._action_rate)
    a._anim.seek(a._elapsed,false)
    a._key=0
    a.hint=""

func _lose_support(a:CharacterBody3D) -> void:
    if grip.frame>=0:
        grip.release(a,self)
        return
    active=false
    grip.reset()
    _cooldown=.25
    a._finish_action()

func tick(a,dt:float):
    if not is_instance_valid(terrain.surface):
        _lose_support(a)
        return
    if grip.pause(a,self):return
    var elapsed:float=minf(a._duration,a._elapsed+dt*a._action_rate)
    if grip.frame>=0 and elapsed>=grip.frame/60.:
        elapsed=grip.frame/60.
        a._clip_tick=maxf(0.,elapsed-a._elapsed)/a._action_rate
        grip.holding=true
    var u:float=(elapsed-_sample_first/60.)/(a._duration-_sample_first/60.)
    var target:Vector3=a.MotionPath.sample(_arc,u)
    if not a.motor.transfer(target,terrain.contacts):
        _lose_support(a)
        return
    a._elapsed=elapsed
    if elapsed<a._duration-.00001:return
    var keep:float=a.ref_links.RULES.carry(a.ref_links.family(_onto))
    if _onto==&"ref_062":keep=.72
    a.ref_links.handoff(a)
    a._finish_action()
    active=false
    _cooldown=.20
    a._jump=a.JUMP
    a.motor.settle()
    a.velocity=a._held*(keep*4.9 if a._sprint else 1.65)
    a._exit_pace=a.velocity.length()
