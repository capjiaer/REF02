extends "terrain_sweep.gd"
## Check invariants at the boundary between detection, action and motor.
## No lane identifiers or course geometry enter the policies under test.

func place_here(episode:String):
    start(1,episode,false)
    a.position=Vector3.UP*(BASE+.014)
    a._facing=Vector3.FORWARD
    a._yaw=0.
    a._model.rotation.y=PI
    hold(.21)
    expect(a.is_on_floor(),"测试起点失去支撑")

func compound_body():
    var ground:=StaticBody3D.new()
    ground.position.y=BASE-.25
    add_box(ground,Vector3.ZERO,Vector3(6.,.5,10.))
    var panel:=add_box(ground,Vector3(0.,1.1,-1.),Vector3(4.,1.8,.025))
    scene.add_child(ground)
    solids.append(ground)
    place_here("compound")
    var support:Dictionary=a.perception.ground(a.position,.05,.1)
    expect(not support.is_empty() and support.rid==ground.get_rid(),"必须识别这块地面")
    if support.is_empty():
        clear_shapes()
        return
    var contacts:={[support.rid,support.shape]:ground}
    var foot:Vector3=a.position-Vector3.UP*.11
    expect(not a.perception.standing_room(foot) and a.perception.standing_room(foot,contacts),"只允许指定的支撑形状")
    var before:Vector3=a.position
    var beyond:=before+Vector3.FORWARD*2.
    expect(a.perception.standing_room(beyond,contacts),"终点应有净空")
    expect(not a.perception.standing_room(before+Vector3.FORWARD,contacts),"同一个刚体的另一面必须拦住身体")
    expect(not a.motor.transfer(beyond,contacts) and a.position==before,"终点虽空，但不能穿过同一刚体的薄墙")
    panel.free()
    expect(a.motor.transfer(beyond,contacts) and a.position.is_equal_approx(beyond),"移开薄墙后可以通过")
    clear_shapes()

func lose_grip(free_wall:bool):
    shape(Vector3.UP*(BASE-.25),Vector3(6.,.5,10.))
    var wall:=shape(Vector3(0.,BASE+.8,-3.14),Vector3(4.,1.6,4.))
    place_here("remove_wall" if free_wall else "move_wall")
    tick(KEY_Q)
    hold(1.25)
    expect(a.surfaces.grip.holding,"预期先抓住沿")
    if free_wall:solids.pop_back().free()
    else:
        wall.position.z-=2.
        wall.force_update_transform()
    tick()
    expect(not a.surfaces.active and not a.surfaces.grip.holding and a.velocity.y<0.,"失去支撑应松手并开始下落")
    hold(1.55)
    expect(a.is_on_floor() and absf(a.position.y-BASE)<.025,"松手后应回到实际地面")
    clear_shapes()

func obstacle(size:Vector3,pos:Vector3,kind:int):
    if kind==0:return shape(pos,size)
    var obj:=StaticBody3D.new()
    obj.position=pos
    var collider:=CollisionShape3D.new()
    var mesh:=BoxMesh.new()
    mesh.size=size
    if kind==1:collider.shape=mesh.create_convex_shape()
    else:collider.shape=mesh.create_trimesh_shape()
    obj.add_child(collider)
    scene.add_child(obj)
    solids.append(obj)
    return obj

# Equivalent solids must lead to the same decision and landing.
func equivalent_surfaces():
    for case in ["low","climb","flush","rise"]:
        var reference:=Vector3.ZERO
        for kind in 3:
            shape(Vector3.UP*(BASE-.25),Vector3(8.,.5,16.))
            var height:=.8 if case in ["low","rise"] else 1.60
            var d:=.65 if case=="low" else 3.6
            var at:float=1.05 if case!="flush" else a._capsule.radius+.005
            obstacle(Vector3(4.,height,d),Vector3(0.,BASE+height*.5,-at-d*.5),kind)
            place_here(case+"_"+str(kind))
            tick(KEY_E if case=="flush" else KEY_Q)
            var start_clip:String=a._anim.current_animation
            hold(1.32)
            var caught:bool=a.surfaces.grip.holding
            if caught:tick(KEY_F)
            hold(1.4)
            var expected_clip:String={"climb":"ref_017","flush":"ref_044"}.get(case,"ref_043")
            var expected_y:=BASE+(height if case in ["climb","rise"] else 0.)
            var moved:bool=a.position.z>.55 if case=="flush" else a.position.z< -at-.26
            expect(start_clip==expected_clip and caught==(case=="climb") and moved and
                    a.is_on_floor() and absf(a.position.y-expected_y)<.02,"不同形状应支持同一个动作")
            if kind==0:reference=a.position
            else:expect(a.position.distance_to(reference)<.015,"相同几何应得到同一落脚位置")
            clear_shapes()

# Place the platform edge at the measured footfall, independent of body
# scale, recorded travel, courtyard coordinates and physics rate.
func landing_edge():
    shape(Vector3.UP*(BASE-.25),Vector3(6.,.5,14.))
    place_here("measure")
    tick(KEY_E)
    expect(a._flight!=null,"从平地量取后翻着地距离")
    if not a._flight:
        clear_shapes()
        return
    var reach:float=a._flight.sample(a._flight.touch).length()
    clear_shapes()
    for offset:float in [-.035,-.000015,0.,.000015]:
        var rim:=reach+offset
        shape(Vector3(0.,BASE-.5,rim-3.),Vector3(6.,1.,6.))
        shape(Vector3(0.,BASE-1.25,rim+4.),Vector3(6.,.5,8.))
        place_here("edge_"+str(offset))
        var on_top:bool=offset>=-a.safe_margin
        var at:=Vector3(0.,BASE+.001,reach)
        var predicted:bool=a.perception.drop_at(at,6.,.1)<.1
        expect(predicted==on_top and a.perception.has_floor(at)==on_top,"预判和触地应使用同一支撑容差")
        tick(KEY_E)
        hold(2.1)
        var floor_y:=BASE if on_top else BASE-1.
        expect(seen.has("ref_044") and a.is_on_floor() and absf(a.position.y-floor_y)<.01 and
                a.position.z>=reach-.01,"踩在台沿应站住，真正越过边沿则落到低处")
        clear_shapes()

func air_shapes():
    for kind in 3:
        for sibling in [false,true]:
            shape(Vector3.UP*(BASE-.25),Vector3(8.,.5,16.))
            var slab:StaticBody3D=obstacle(Vector3(4.,.68,4.),Vector3(0.,BASE+.34,-3.08),kind)
            # A side wall can belong to the same body as the landing.
            # The capsule fits, but the first swing of the arms does not.
            if sibling:add_box(slab,Vector3(.55,.94,2.65),Vector3(.09,1.86,.78))
            place_here("air_%d_%s"%[kind,sibling])
            tick(KEY_SPACE,-1)
            var linked:=false
            var reason:=""
            for n in hz:
                tick(KEY_Q if n==roundi(.115*hz) else 0,-1)
                linked=linked or a.air_link.active
                if a.air_link.reason!="":reason=a.air_link.reason
            expect(linked!=sibling and ("空间不足" in reason if sibling else reason=="") and a.is_on_floor() and absf(a.position.y-BASE-.68)<.02,"接翻应只避开实际支撑面")
            clear_shapes()

# The broad test may skip forward rays only when the whole fan is empty.
# Place a 12 mm probe near either end of the outer and central rays.
func ray_volume():
    var at:=Vector3.UP*(BASE+1.)
    for kind in 3:
        for yaw in [0.,.27]:
            var dir:=Vector3.FORWARD.rotated(Vector3.UP,yaw)
            var side:Vector3=Vector3.UP.cross(dir)*a._route.PROBE_OFFSET
            var travel:=dir*1.12
            for lift in [.20,1.32]:
                for index in [-1,0,1]:
                    var origin:Vector3=at+Vector3.UP*lift+side*index
                    for fraction in [.008,.999]:
                        var empty:bool=a.perception.rays_clear(at,travel,side,.20,1.32)
                        obstacle(Vector3.ONE*.012,origin+travel*fraction,kind)
                        var hit:Dictionary=a.perception.ray(origin,origin+travel)
                        expect(empty and not hit.is_empty() and not a.perception.rays_clear(at,travel,side,.20,1.32),"净空粗查必须包含射线两端和侧边")
                        clear_shapes()

# A late K press should still explain a refused launch. Rewinding to before
# the input must not attribute this request to an earlier frame.
func delayed_feedback():
    shape(Vector3.UP*(BASE-.25),Vector3(6.,.5,10.))
    place_here("ceiling")
    shape(Vector3.UP*(BASE+a._capsule.height+.20),Vector3(4.,.12,3.))
    a.recent.record(a,dt)
    for i in hz:
        tick(KEY_Q if i==0 else 0)
        a.recent.record(a,dt)
    var report:Dictionary=a.recent.last_flip()
    expect(a._blocked<=0. and not report.is_empty() and report.result=="起跳上方净空不足" and report.seconds_ago>.9,"提示消失后仍要能找回按键当时的原因 "+str(report))
    a.recent.seek(a._model,hz)
    expect(a.recent.last_flip().is_empty(),"回看不能展示未来的受阻记录")
    a.recent.seek(a._model,0)
    clear_shapes()

# A side probe can see a post that the arm has not reached. Compare the
# entire hand path with the same flip in free space, including a rotated post.
func finite_faces():
    start(1,"reach",false)
    expect(a.fit.set_at_rest(a,1.80),"立柱测试身高")
    var wrist:=sk.find_bone(&"hand_r")
    for yaw:float in [0.,.55]:
        var facing:=Vector3.FORWARD.rotated(Vector3.UP,yaw)
        var reference:Array[Vector3]=[]
        for kind in [-1,0,1,2]:
            shape(Vector3.UP*(BASE-.35),Vector3(16,.7,16))
            if kind>=0:
                var pos:=Vector3.UP*(BASE+.71)+facing*4.70-Vector3.UP.cross(facing)*.45
                var post:StaticBody3D=obstacle(Vector3(.22,1.42,2.4),pos,kind)
                post.rotation.y=yaw
            start(1,"side_reach_%d_%s"%[kind,yaw],false)
            a.position=Vector3.UP*(BASE+.046)
            a._facing=facing
            a._yaw=yaw
            a._model.rotation.y=yaw+PI
            hold(.23)
            var deviation:=0.
            for j in roundi(1.45*hz):
                tick(KEY_Q if j==0 else 0)
                var hand:=sk.to_global(sk.get_bone_global_pose(wrist).origin)
                if kind<0:reference.append(hand)
                else:deviation=maxf(deviation,hand.distance_to(reference[j]))
            expect(seen.has("ref_043") and a.is_on_floor() and deviation<.01,
                "前方立柱不应改变尚未触及柱面的右手轨迹（%.1f mm）"%(deviation*1000.))
            clear_shapes()
    start(1,"restore",false)
    a.fit.apply(a,0.)

# At a convex corner one or both offset rays may hit the box. The capsule
# should lose precisely the inward component in both the plan and the motor.
func round_corner():
    start(1,"corner_slide",false)
    var size:=Vector3(2.,3.,2.)
    var centre:=Vector3(1.,BASE+1.5,-1.)
    var panel:=shape(centre,size)
    a._panels[panel]=AABB(centre-size*.5,size)
    var reach:=.48
    for angle in [20.,35.,45.,60.,70.]:
        var normal:=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(-angle))
        var tangent:=Vector3.UP.cross(normal)
        a.position=Vector3.UP*BASE+normal*reach
        for lateral in [-1.5,-.35,0.,.35,1.5]:
            var expected:Vector3=tangent*lateral
            var request:=expected-normal*1.5
            var before:bool=a._route.braking
            var plan:Vector3=a._route.air_velocity(a.position,request,request,0.,dt,reach)
            expect(a._route.braking==before,"预判修改了刹车状态")
            var actual:Vector3=a._route.guard(request,dt,reach)
            expect(plan.distance_to(actual)<.001 and actual.distance_to(expected)<.001,
                "外角未保留沿墙分量 %s° %s"%[angle,lateral])
    a._panels.erase(panel)
    clear_shapes()
    start(1,"restore",false)

const TerrainContact=preload("res://library/links/terrain.gd")

func _target(body:StaticBody3D,index:=0) -> Dictionary:
    return {"rid":body.get_rid(),"shape":index}

func _edge(dir:Vector3,body:StaticBody3D,index:=0) -> Dictionary:
    return TerrainContact.forward_hit(a,dir,false,_target(body,index))

# Two perpendicular faces have exactly the same first intersection. Neither
# insertion order nor an unrelated shape may decide the grip. A one-mm
# offset, on the other hand, is a real blocker and must not be ignored.
func shared_edge(reverse:bool):
    shape(Vector3.UP*(BASE-.25),Vector3(6.,.5,10.))
    var ix:=Vector3(1.15,BASE+2.,0.)
    var iz:=Vector3(0.,BASE+2.,-1.15)
    var sx:=Vector3(.8,4.,6.)
    var sz:=Vector3(6.,4.,.8)
    var east:StaticBody3D
    var north:StaticBody3D
    if reverse:
        north=shape(iz,sz)
        shape(Vector3(50.,BASE,50.),Vector3.ONE)
        east=shape(ix,sx)
    else:
        east=shape(ix,sx)
        north=shape(iz,sz)
    place_here("shared_edge_%d"%int(reverse))
    var dir:=(Vector3.RIGHT+Vector3.FORWARD).normalized()
    for target in [east,north]:
        var hit:=_edge(dir,target)
        expect(hit.get("shared_edge",false) and hit.get("collider")==target,"等距交线没有复核原接触")
    north.add_to_group("no_traversal")
    expect(_edge(dir,east).is_empty() and _edge(dir,north).is_empty(),"禁攀面被共边绕过")
    north.remove_from_group("no_traversal")
    for offset in [-.001,.001]:
        east.position.x=ix.x+offset
        east.force_update_transform()
        var first:=east if offset<0. else north
        var behind:=north if offset<0. else east
        expect(not _edge(dir,first).is_empty(),"近墙被误删")
        expect(_edge(dir,behind).is_empty(),"沿交线穿过了更近的墙")
    east.position=ix
    east.force_update_transform()
    var blocker:=shape(Vector3(0.,BASE+1.,-.4),Vector3(4.,2.,.02))
    expect(_edge(dir,east).is_empty() and _edge(dir,north).is_empty(),"独立薄墙必须遮挡试抓")
    expect(not _edge(dir,blocker).is_empty(),"最近的面没有被测到")
    var pair:=StaticBody3D.new()
    pair.position.y=BASE+1.
    add_box(pair,Vector3(0.,0.,-.31),Vector3(4.,2.,.02))
    add_box(pair,Vector3(0.,0.,-.17),Vector3(4.,2.,.02))
    scene.add_child(pair)
    solids.append(pair)
    expect(_edge(dir,pair).is_empty(),"同刚体的后一个形状被误用")
    expect(not _edge(dir,pair,1).is_empty(),"同刚体最前的形状未被确认")
    clear_shapes()
    start(1,"restore",false)

# A test may add assertions. Record the actual body and section separately
# so the report can detect a missing route even when the total is unchanged.
func _check_section(section:String,exercise:Callable):
    var before:=checks
    exercise.call()
    print("MOVEMENT_SECTION ",id," ",section," checks=",checks-before)

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    _check_section("compound_body",compound_body)
    _check_section("edge_east_first",shared_edge.bind(false))
    _check_section("edge_north_first",shared_edge.bind(true))
    _check_section("ray_volume",ray_volume)
    _check_section("round_corner",round_corner)
    _check_section("delayed_feedback",delayed_feedback)
    _check_section("landing_edge",landing_edge)
    _check_section("equivalent_surfaces",equivalent_surfaces)
    _check_section("air_shapes",air_shapes)
    _check_section("moved_wall",lose_grip.bind(false))
    _check_section("removed_wall",lose_grip.bind(true))
    _check_section("finite_faces",finite_faces)
    if id=="man":print("MOVEMENT_CONTRACT hz=%d checks=%d errors=%d"%[hz,checks,errors])
