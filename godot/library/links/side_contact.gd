extends RefCounted
const RigPose=preload("res://library/links/rig_pose.gd")
## Pose-only contact on a vertical face next to a flip. The motor owns root
## displacement. The donor animation and the foot solver own the ankles.
const Terrain=preload("res://library/links/terrain.gd")
const SIDE:=["l","r"]
const FINGERS:=["middle_03_","pinky_03_","thumb_03_"]
const RADII:=[.101,.049,.092,.071,.071,.071]
const KNEE_RADIUS:=.094
const ARM_REACH:=.88
const SIDE_LOOK:=.70
const EDGE_BLEND:=.14
# Finish folding before the wrist reaches the rim. The bend itself can
# lower a reaching fingertip. Distances are in unscaled rig metres.
const RIM_CLEAR:=.21
const RIM_LEAD:=.54
const ARM_TURN:=19. # Max change of the bend direction, rad/s.
var arm:=[0.,0.]
var knee:=[0.,0.]
var lift:=[0.,0.]
var planes:=[Vector3.ZERO,Vector3.ZERO]
var arm_axis:=[Vector3.ZERO,Vector3.ZERO]

func adjusted() -> bool:
    return not (is_zero_approx(arm[0]) and is_zero_approx(arm[1]) and
        is_zero_approx(lift[0]) and is_zero_approx(lift[1]) and is_zero_approx(knee[0]) and is_zero_approx(knee[1]))

func apply(a:CharacterBody3D,dt:float,plane:float) -> void:
    var sk:=a._anim.get_parent() as Skeleton3D
    var support:float=sk.to_local(a.global_position+Vector3.UP*plane).y if is_finite(plane) else -INF
    var ratio:float=a.fit.ratio
    var forward:Vector3=a._axis
    var right:=Vector3.UP.cross(forward)
    var origin:=a.position+Vector3.UP*.09*ratio
    for i in 2:
        var out:=right if i==0 else -right
        # Measure alongside the actual knee. A wall beyond the toes can be
        # beside a reaching hand, yet completely clear of the supporting leg.
        var joint:=sk.get_bone_global_pose(sk.find_bone("calf_"+SIDE[i])).origin
        var near:=origin+forward*(sk.to_global(joint)-origin).dot(forward)
        var leg:=_face(a,sk,near,out,.60*ratio)
        if not leg.is_empty() or not is_zero_approx(knee[i]):
            _fold_leg(sk,i,joint,leg,dt)
        var face:Dictionary={}
        var reach:=ARM_REACH*ratio
        for shift:float in [0.,SIDE_LOOK*.5,-SIDE_LOOK*.5,SIDE_LOOK,-SIDE_LOOK]:
            var hit:=_face(a,sk,origin+forward*shift*ratio,out,reach)
            if not hit.is_empty():
                face=hit
                reach=hit.gap
        if not face.is_empty():_bound_edge(a,sk,face)
        if not face.is_empty() or not is_zero_approx(arm[i]) or not is_zero_approx(lift[i]):
            _fold_arm(sk,i,face,a._flight._along.z>0.,dt,support)

func _face(a:CharacterBody3D,sk:Skeleton3D,src:Vector3,out:Vector3,gap:float) -> Dictionary:
    var hit:Dictionary=a.perception.ray(src,src+out*gap)
    if hit.is_empty() or absf(hit.normal.y)>.04 or hit.normal.dot(out)>-.86:return {}
    # The top of a joined support can be a metre above the original ray.
    var depth:=src.distance_to(hit.position)
    hit=Terrain.joined_face(a,hit)
    var top:=Terrain.face_top(a,hit,a.position.y)
    if not is_finite(top):return {}
    var normal:Vector3=(sk.global_basis.transposed()*hit.normal).normalized()
    return {"gap":depth,"normal":normal,"hit":hit,
        "rise":(top-a._start.y)/sk.global_basis.y.length(),
        "edge":sk.to_local(Vector3(hit.position.x,top,hit.position.z))}

func _bound_edge(a:CharacterBody3D,sk:Skeleton3D,face:Dictionary) -> void:
    # A probe ahead of the shoulder can see the side of a post long before
    # the hand reaches its front edge. Keep the *finite* extent of that face
    # in rig space, including the orientation of a rotated collision box.
    var tangent:=Vector3.UP.cross(face.normal).normalized()
    face.tangent=tangent
    var box:=Terrain.box_shape(face.hit)
    if box:
        var axes:=sk.global_basis.inverse()*box.global_basis
        face.centre=sk.to_local(box.global_position).dot(tangent)
        face.half=(axes.transposed()*tangent).abs().dot(box.shape.size)*.5
        return
    # A mesh can contain several separated ledges. Sample only this rim,
    # slightly inside the top face to avoid hitting the triangle seam.
    var edge:Vector3=sk.to_global(face.edge)-face.hit.normal*.026
    var axis:=sk.global_basis*tangent
    var scale:=axis.length()
    var middle:float=face.edge.dot(tangent)
    var limit:=(ARM_REACH+SIDE_LOOK+EDGE_BLEND)*scale
    var left:=Terrain.top_depth(a,edge,-axis.normalized(),limit)/scale
    var right:=Terrain.top_depth(a,edge,axis.normalized(),limit)/scale
    face.centre=middle+(right-left)*.5
    face.half=(right+left)*.5

# A shoulder correction rotates around this tangent. It cannot change
# how far a point lies beyond the end of a ledge.
func _coverage(face:Dictionary,point:Vector3,radius:float) -> float:
    var gap:float=absf(point.dot(face.tangent)-face.centre)-face.half-radius
    return 1.-smoothstep(0.,EDGE_BLEND,gap)

# Rotate the bent leg about its hip-to-ankle line, keeping both anchors fixed.
func _fold_leg(sk:Skeleton3D,i:int,joint:Vector3,face:Dictionary,dt:float) -> void:
    var thigh:=sk.find_bone("thigh_"+SIDE[i])
    var ankle:=sk.find_bone("foot_"+SIDE[i])
    var hip:=sk.get_bone_global_pose(thigh)
    var foot:=sk.get_bone_global_pose(ankle)
    var axis:=(foot.origin-hip.origin).normalized()
    var goal:=0.
    if not face.is_empty() and joint.y<face.edge.y+.15:
        var normal:Vector3=face.normal
        var centre:=hip.origin+axis*(joint-hip.origin).dot(axis)
        var v:=joint-centre
        var offset:float=(centre-face.edge).dot(normal)
        var x:=v.dot(normal)
        var y:=axis.cross(v).dot(normal)
        var span:=Vector2(x,y).length()
        if span>.01 and x+offset<KNEE_RADIUS:
            var angle:=atan2(y,x)
            var limit:=acos(clampf((KNEE_RADIUS-offset)/span,-1.,1.))
            goal=clampf(angle-signf(angle)*limit,-1.35,1.35)
            goal*=smoothstep(-.15,-.09,face.edge.y-joint.y)
    knee[i]=_release(knee[i],goal,dt)
    if not is_zero_approx(knee[i]) and not axis.is_zero_approx():
        hip.basis=hip.basis.rotated(axis,knee[i])
        RigPose.rotate_joint(sk,thigh,hip.basis)
        RigPose.rotate_joint(sk,ankle,foot.basis)

# A hand can approach a low rim from below during the load and from
# above during recovery. Fold along the arm's projection on the wall.
# Carry the previous bend plane through a nearly straight outward reach.
func _bend_direction(i:int,wrist:Vector3,normal:Vector3,dt:float) -> Vector3:
    var tangent:=wrist.slide(normal).normalized()
    var last:Vector3=normal.cross(arm_axis[i]).normalized()
    if tangent.is_zero_approx():return last if not last.is_zero_approx() else Vector3.DOWN
    if last.is_zero_approx() or is_zero_approx(arm[i]):return tangent
    var limit:=dt*ARM_TURN
    return last.rotated(normal,clampf(last.signed_angle_to(tangent,normal),-limit,limit))

# Sweep the arm over a low side ledge, or pull a hanging arm toward the body.
func _fold_arm(sk:Skeleton3D,i:int,face:Dictionary,forward:bool,dt:float,support:float) -> void:
    var upper:=sk.find_bone("upperarm_"+SIDE[i])
    var shoulder:=sk.get_bone_global_pose(upper)
    var required:=0.
    var samples:Array[Vector3]=[]
    if not face.is_empty():
        var normal:Vector3=face.normal
        var base:=shoulder.origin
        var step:float=face.edge.y-base.y
        var room:float=(base-face.edge).dot(normal)
        var elbow:=sk.get_bone_global_pose(sk.find_bone("lowerarm_"+SIDE[i])).origin-base
        var wrist:=sk.get_bone_global_pose(sk.find_bone("hand_"+SIDE[i])).origin-base
        # A hanging arm beside a high face can tuck inward without a long
        # rotation over the rim. Keep an ongoing upward sweep.
        var high_face:bool=step>=-float(RADII[2]) and arm[i]<=0.
        var tuck:=high_face or (forward and room>.13)
        # The animated shoulder crosses the rim during inversion. Use the
        # standing shoulder to classify the face throughout the jump.
        var low:bool=not forward and face.rise<sk.get_bone_global_rest(upper).origin.y
        var tangent:=_bend_direction(i,wrist,normal,dt) if low else Vector3.UP
        arm_axis[i]=tangent.cross(normal).normalized()
        planes[i]=normal
        # The rim can meet the middle of the forearm while both joints clear it.
        var points:Array[Vector3]=[elbow,elbow.lerp(wrist,.5),wrist]
        for part:String in FINGERS:
            points.append(sk.get_bone_global_pose(sk.find_bone(part+SIDE[i])).origin-base)
        if low:samples=points
        for slot in points.size():
            var p:=points[slot]
            var r:float=RADII[slot]
            var weight:=_coverage(face,base+p,r)
            if weight<=0.:continue
            var outward:=-p.dot(normal)
            var limit:=room-r
            if low:
                var along:=p.dot(tangent)
                var reach:=Vector2(outward,along).length()
                if outward>limit and reach>.001:
                    var angle:=acos(clampf(limit/reach,-1.,1.))-atan2(along,outward)
                    var clearance:=p.y-step-r
                    required=maxf(required,angle*weight*(1.-smoothstep(RIM_CLEAR,RIM_CLEAR+RIM_LEAD,clearance)))
                continue
            var radial:=Vector2(outward,p.y).length()
            if radial<=.001 or radial<limit or step+r < -radial:continue
            var arc:=atan2(p.y,outward)
            if arc<0. and outward<0.:continue
            var height:=asin(clampf((step+r)/radial,-1.,1.))
            var across:=acos(clampf(limit/radial,-1.,1.))
            if tuck:
                if p.y<=step+r+.06 and arc<=0.:required=minf(required,(-across-arc)*weight)
                continue
            var turn:=minf(height,across)-arc
            var sweep:=radial*cos(clampf(0.,arc,arc+maxf(0.,arm[i])))
            if turn>0. and sweep>=limit-.13:required=maxf(required,weight*turn*smoothstep(limit-.13,limit,sweep))
    var target:=clampf(required,-1.35,1.80)
    # Crossing the horizontal can turn an overhead reach into a tuck in
    # one sample. On a tall side wall there is no lip to sweep over.
    if not face.is_empty() and face.edge.y-shoulder.origin.y>ARM_REACH:
        arm[i]=move_toward(arm[i],target,dt*11.)
    else:
        arm[i]=_release(arm[i],target,dt)
    if is_zero_approx(arm[i]) and is_zero_approx(lift[i]):return
    var bend:=Basis(arm_axis[i],arm[i])
    var need:=_clear_floor(i,bend,samples,support-shoulder.origin.y)
    lift[i]=_release(lift[i],need,dt)
    RigPose.rotate_joint(sk,upper,Basis(planes[i],lift[i])*bend*shoulder.basis)

# The first rotation keeps the forearm outside the side wall but can
# lower the fingers into the floor. Rotate about the wall normal so
# lifting the hand preserves its clearance from the vertical face.
func _clear_floor(i:int,bend:Basis,samples:Array[Vector3],floor_y:float) -> float:
    if samples.is_empty() or not is_finite(floor_y):return 0.
    var need:=0.
    var normal:Vector3=planes[i]
    var sign_dir:=signf(lift[i]) if not is_zero_approx(lift[i]) else signf(normal.cross(bend*samples[2]).y)
    if sign_dir==0.:sign_dir=1.
    for slot in samples.size():
        var p:=bend*samples[slot]
        var aim:float=floor_y+RADII[slot]
        var side:=normal.cross(p).y*sign_dir
        if p.y>=aim:continue
        var dist:=Vector2(side,p.y).length()
        if dist<.001:continue
        var correction:=acos(clampf(-aim/dist,-1.,1.))-atan2(side,-p.y)
        need=maxf(need,correction)
    return sign_dir*minf(need,1.5)

func _release(current:float,needed:float,dt:float) -> float:
    return needed if absf(needed)>=absf(current) else move_toward(current,needed,dt*9.0)
