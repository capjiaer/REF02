extends RefCounted
## Ground the supporting feet on a finite platform. Never translate the motor.
## Offsets are relative to the current take so idle variants keep playing.
const Terrain=preload("res://library/links/terrain.gd")
const SOLE:=.004
const STEP_TIME:=.32
var active:=false
var mode:=""
var free_leg:=-1
var over:=[false,false]
var _surface:CollisionShape3D
var _saved_transform:=Transform3D.IDENTITY
var _deck:=Transform3D.IDENTITY
var _half:=Vector3.ZERO
var _low:=[Vector3.ZERO,Vector3.ZERO]
var _on_top:=[Vector3.INF,Vector3.INF]
var _offset:=Vector3.ZERO
var _balance:=Vector3.ZERO
var _timer:=0.
var _lead:=-1
var _pins:Array[Vector3]=[]
var _heading:=Vector3.ZERO
var _walking:=false

func undo(model:Node3D) -> void:
    if not _offset.is_zero_approx():
        model.position-=_offset
        _offset=Vector3.ZERO

func clear() -> void:
    _surface=null
    active=false
    _timer=0.
    _lead=-1
    _pins.clear()
    _balance=Vector3.ZERO
    mode=""
    free_leg=-1

# A vertical ray through the origin can miss a deck while the rounded
# bottom of the capsule is still supported. Use the actual slide contact.
func _floor(a,hit:Dictionary) -> CollisionShape3D:
    if not hit.is_empty() and absf(hit.position.y-a.global_position.y)<.032*a.fit.ratio:
        if hit.normal.y<.99995 or not a.GroundPatch.safe_surface(hit.collider):return null
        return Terrain.box_shape(hit)
    for j in a.get_slide_collision_count():
        var col:KinematicCollision3D=a.get_slide_collision(j)
        for i in col.get_collision_count():
            if col.get_normal(i).y<cos(a.floor_max_angle):continue
            if not a.GroundPatch.safe_surface(col.get_collider(i)):continue
            var shape:=col.get_collider_shape(i) as CollisionShape3D
            if shape and shape.shape is BoxShape3D:return shape
    return null

func prepare(a,hit:Dictionary) -> bool:
    active=false
    mode=""
    free_leg=-1
    if not a.is_on_floor() or a._air_time>.001 or a._pose==a.PRONE:return false
    if a._action!=&"" or a._flight or a._goal>0. or a._takeoff>0. or a._landing>0.:return false
    if a.surfaces.stairs.supported or a.surfaces.active or a.practice.active or a.air_link.active:return false
    var shape:=_floor(a,hit)
    if not shape or shape.disabled or shape.global_basis.y.normalized().y<.99999:return false
    _half=shape.shape.size*shape.global_basis.get_scale().abs()*.5
    _deck=Transform3D(shape.global_basis.orthonormalized(),shape.global_position+Vector3.UP*_half.y)
    var pos:Vector3=_deck.inverse()*a.global_position
    if absf(pos.y)>.11*a.fit.ratio:return false
    var edge:=maxf(absf(pos.x)-_half.x,absf(pos.z)-_half.z)
    if edge<-.58*a.fit.ratio or edge>a._capsule.radius:return false
    _walking=a.speed_mps>.06 or a._links.clip!=&""
    if _walking or _surface!=shape or _heading.dot(a._model.basis.z.normalized())<.975:
        _pins.clear()
    active=true
    _surface=shape
    _saved_transform=shape.global_transform
    return true

func release(a,dt:float) -> void:
    active=false
    free_leg=-1
    mode=""
    _lead=-1
    _pins.clear()
    _timer=0.
    if a.surfaces.active or a.practice.active:
        clear()
        return
    if not _balance.is_zero_approx():
        _balance=_balance.move_toward(Vector3.ZERO,dt*2.35*a.fit.ratio)
        _offset=_balance
        a._model.position+=_offset
    if is_instance_valid(_surface):_last_contact(a)

# The capsule's origin can be a few millimetres below the lip when its
# rounded end touches the corner. Carry the finite surface through the
# last planted frames. Do not lift an ankle once it has left the deck.
func _last_contact(a) -> void:
    var p:Vector3=_deck.inverse()*a.global_position
    if (_surface.disabled or not _surface.is_inside_tree() or not _surface.shape is BoxShape3D
            or not a.GroundPatch.safe_surface(_surface.get_parent())
            or not _surface.global_transform.is_equal_approx(_saved_transform)
            or not _half.is_equal_approx(_surface.shape.size*_surface.global_basis.get_scale().abs()*.5)
            or p.y<-.11*a.fit.ratio or maxf(absf(p.x)-_half.x,absf(p.z)-_half.z)>a._capsule.radius):
        _surface=null
        return
    # Keep the same candidate for touchdown, but leave the air pose alone.
    if p.y>.11*a.fit.ratio:return
    _sample(a._sole)
    var clearance:=minf(_on_top[0].y,_on_top[1].y)
    if clearance>=SOLE:return
    var lift:=minf(SOLE-clearance,.012*a.fit.ratio)
    a._model.position.y+=lift
    _offset.y+=lift

# Bounds of each blended sole in the deck's own axes, including toe roll.
func _sample(b) -> Array[AABB]:
    var sk:Skeleton3D=b._sk
    var frame:=_deck.inverse()*sk.global_transform
    var bounds:Array[AABB]=[AABB(),AABB()]
    for i in b._leg_bones:
        b._foot_pose[i]=Projection(frame*sk.get_bone_global_pose(b._joints[i]))
    var cursor:=0
    var found:=0
    _on_top.fill(Vector3.INF)
    for sample in b._feet:
        var v:=Vector4.ZERO
        while cursor<b._ends[sample]:
            v+=b._foot_pose[b._indices[cursor]]*b._points[cursor]
            cursor+=1
        var leg:int=b._side[sample]
        var p:=Vector3(v.x,v.y,v.z)
        if absf(p.x)<_half.x-.002 and absf(p.z)<_half.z-.002 and p.y<_on_top[leg].y:
            _on_top[leg]=p
        if (found & (1<<leg))==0:
            bounds[leg]=AABB(p,Vector3.ZERO)
            found|=1<<leg
            _low[leg]=p
        else:
            if p.y<_low[leg].y:_low[leg]=p
            bounds[leg]=bounds[leg].expand(p)
    return bounds

func _under(a,p:Vector3,depth:float) -> Dictionary:
    p.y=0.
    return a.perception.ground(_deck*p,.055*a.fit.ratio,depth,.9)

# Two adjacent boxes can share a walkable seam. A normal stair step
# also owns its foot heights. Only pull back over a real drop.
func _drop(a,b:AABB,axis:int,d:float) -> bool:
    var probe:=b.get_center()
    probe[axis]=b.position[axis] if d>0. else b.end[axis]
    var hit:=_under(a,probe,.22*a.fit.ratio)
    return hit.is_empty() or not a.GroundPatch.safe_surface(hit.collider)

func _places(a,boxes:Array[AABB],scale:float) -> Array[Vector3]:
    var goals:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO]
    var spans:Array[AABB]=[]
    var inset:=.012*scale
    var separate:Vector3=boxes[1].get_center()-boxes[0].get_center()
    separate.y=0.
    var plant=a.ref_links.plant
    var sk:Skeleton3D=a._sole._sk
    plant._bind(sk)
    var ankles:Array[Vector3]=[]
    var single:=false
    for i in 2:
        ankles.append(_deck.inverse()*sk.to_global(sk.get_bone_global_pose(plant._legs[i][2]).origin))
        var lo:Vector3=-_half+Vector3.ONE*inset-boxes[i].position
        var hi:Vector3=_half-Vector3.ONE*inset-boxes[i].end
        for k in [0,2]:
            if lo[k]>hi[k]:
                single=true
                lo[k]=-boxes[i].get_center()[k]
                hi[k]=lo[k]
            var d:=clampf(0.,lo[k],hi[k])
            if d!=0. and _drop(a,boxes[i],k,d):goals[i][k]=d
            else:
                lo[k]=minf(lo[k],0.)
                hi[k]=maxf(hi[k],0.)
            if not _pins.is_empty():
                goals[i][k]=clampf(_pins[i][k]-ankles[i][k],lo[k],hi[k])
        lo.y=0.
        hi.y=0.
        spans.append(AABB(lo,hi-lo))
    if _walking:
        for i in 2:goals[i]=_deck.basis*goals[i]
        return goals
    if goals[0].is_zero_approx() and goals[1].is_zero_approx() and not single:return goals
    # Prefer keeping the loaded foot still. When the feet are already
    # staggered, a narrower stance does not put the ankles on top of
    # each other. Keep the ankles apart in both frontal and side views.
    if _lead<0:_lead=0 if goals[0].length_squared()>goals[1].length_squared() else 1
    var original:=goals.duplicate()
    for k in [0,2]:
        var i:=1 if separate[k]>0. else 0
        var other:=1-i
        var cross_gap:float=absf(separate[2-k]+goals[1][2-k]-goals[0][2-k])
        var apart:=sqrt(maxf(0.,pow(.17*scale,2)-cross_gap*cross_gap))
        var keep:=minf(absf(separate[k]),maxf(.042*scale,apart))
        var missing:=goals[other][k]-goals[i][k]-absf(separate[k])+keep
        if missing<=0.:continue
        var room:=minf(missing,spans[i].end[k]-goals[i][k])
        goals[i][k]+=room
        goals[other][k]=maxf(spans[other].position[k],goals[other][k]-missing+room)
    if single or (separate+goals[1]-goals[0]).length()<.118*scale:
        free_leg=_lead
        goals[1-free_leg]=original[1-free_leg]
        goals[free_leg]=goals[1-free_leg]*.55
    elif _timer>=1. and _pins.is_empty():
        _heading=a._model.basis.z.normalized()
        for i in 2:_pins.append(ankles[i]+goals[i])
    for i in 2:goals[i]=_deck.basis*goals[i]
    return goals

# Both ankles must be reachable from the SAME pelvis. Compute the small
# knee bend first so the IK solve for one leg cannot move the other foot.
func _pose(a,feet:Array[Vector3],shift:Vector3,dt:float) -> void:
    var plant=a.ref_links.plant
    var sk:Skeleton3D=a._sole._sk
    plant._bind(sk)
    var down:=.0
    for i in 2:
        var chain:Array=plant._legs[i]
        var hip:=sk.to_global(sk.get_bone_global_pose(chain[0]).origin)
        var knee:=sk.to_global(sk.get_bone_global_pose(chain[1]).origin)
        var ankle:=sk.to_global(sk.get_bone_global_pose(chain[2]).origin)
        var reach:float=hip.distance_to(knee)+knee.distance_to(ankle)-.006*a.fit.ratio
        var delta:=hip+shift-ankle-feet[i]
        var span:=delta.slide(Vector3.UP).length_squared()
        down=maxf(down,delta.y-sqrt(maxf(.0,reach*reach-span)))
    _offset=shift-Vector3.UP*minf(.15*a.fit.ratio,down)
    a._model.position+=_offset
    for i in 2:
        var step:=feet[i]-_offset
        if step.length_squared()<.00000025:continue
        var leg:Array=plant._legs[i]
        plant._solve(leg,sk.get_bone_global_pose(leg[0]),sk.get_bone_global_pose(leg[1]),
            sk.get_bone_global_pose(leg[2]),sk.global_basis.inverse()*step,1.,dt,true)

# When walking along a lip keep the hips inboard, while allowing the
# swing ankle to travel freely. On a step off the platform, release as
# soon as the live motor leaves the surface. Never force a stride to land.
func _stride(a,feet:Array[Vector3],scale:float,dt:float) -> void:
    _lead=-1
    _timer=0.
    free_leg=-1
    var local:Vector3=_deck.inverse()*a.global_position
    var path:Vector3=_deck.basis.transposed()*a.get_real_velocity().slide(Vector3.UP).normalized()
    var inset:=Vector3.ZERO
    for k in [0,2]:
        var room:float=_half[k]-absf(local[k])
        if room>.24*scale:continue
        var test:Vector3=local
        test[k]=signf(local[k])*(_half[k]+.03*scale)
        if not _under(a,test,.22*scale).is_empty():continue
        var weight:=1.-smoothstep(.32,.92,absf(path[k]))
        inset[k]=-signf(local[k])*maxf(0.,.205*scale-room)*weight
    _balance=_balance.move_toward((_deck.basis*inset).limit_length(a._capsule.radius),dt*1.6*scale)
    var pace:bool=a.speed_mps<2.2
    var support:int=0 if _low[0].y<_low[1].y else 1
    for i in 2:
        var h:float=_low[i].y
        var weight:=1.-smoothstep(.022*scale,.11*scale,h)
        if pace and i==support:weight=1.
        var keep:Vector3=_balance
        var want:=_deck.basis.transposed()*feet[i]
        var carry:=_deck.basis.transposed()*_balance
        for k in [0,2]:
            # Leave the trailing leg free when walking onto or off a deck.
            # Its extension is already in the next clip's outgoing pose.
            want[k]*=1.-smoothstep(.32,.92,absf(path[k]))
            if absf(carry[k])>absf(want[k]) and carry[k]*want[k]>=0.:want[k]=carry[k]
        feet[i]=keep+(_deck.basis*want-keep).limit_length(.225*scale)*weight
        feet[i].y=maxf(SOLE-h,(SOLE-h)*weight)

func _settle(a,feet:Array[Vector3],boxes:Array[AABB],scale:float,dt:float) -> void:
    var need:=not feet[0].is_zero_approx() or not feet[1].is_zero_approx() or free_leg>=0
    if need:
        _timer=minf(1.,_timer+dt/STEP_TIME)
    elif _timer>0.:
        _timer=maxf(0.,_timer-dt/STEP_TIME)
    else:_lead=-1
    var weight:=smoothstep(.0,.73,_timer)
    var center:Vector3=(feet[0]+feet[1])*.5
    if free_leg>=0:
        var anchor:Vector3=_deck*boxes[1-free_leg].get_center()+feet[1-free_leg]
        center=(anchor-a.global_position).slide(Vector3.UP)
    _balance=_balance.move_toward((center*weight).limit_length(a._capsule.radius),dt*1.55*scale)
    for i in 2:
        var step:=smoothstep(.15,1.,_timer)
        var lift:=.038*scale*sin(PI*step) if _lead==i else 0.
        if free_leg==i:lift+=.084*scale*step
        feet[i]*=step
        feet[i].y=SOLE-_low[i].y+lift

func apply(a,f,dt:float) -> void:
    var scale:float=a.fit.ratio
    var boxes:=_sample(a._sole)
    var feet:=_places(a,boxes,scale)
    if _walking:_stride(a,feet,scale,dt)
    else:_settle(a,feet,boxes,scale,dt)
    _pose(a,feet,_balance,dt)
    _sample(a._sole)
    f.slope_deg=0.
    f.body_gap=INF
    for i in 2:
        # A shoe wider than the platform can still bear weight on its middle.
        var p:Vector3=_on_top[i] if _on_top[i].is_finite() else _low[i]
        var hit:=_under(a,p,4.*scale)
        var has:=not hit.is_empty()
        var point:Vector3=_deck*p
        f.supports[i]=hit.position if has else point
        f.gap[i]=point.y-hit.position.y if has else INF
        over[i]=not has or f.gap[i]>.024*scale
        f.contact[i]=0. if over[i] or free_leg==i else 1.-smoothstep(.008*scale,.024*scale,f.gap[i])
        f.body_gap=minf(f.body_gap,f.gap[i])
    if _walking:
        mode="台沿迈步"
        if f.contact.x>0. and f.contact.y==0.:mode+=" · 左脚支撑"
        if f.contact.y>0. and f.contact.x==0.:mode+=" · 右脚支撑"
        return
    mode="台沿双脚支撑"
    if free_leg>=0 and not over[1-free_leg]:mode="右脚承重 · 左脚收起" if free_leg==0 else "左脚承重 · 右脚收起"
    elif over[0] or over[1]:mode="台沿收脚" if _timer<1. else "台沿落脚待确认"

func report() -> Dictionary:
    return {"over_edge":over.duplicate(),"support_shift_m":[_balance.x,_balance.z],
        "free_leg":(["left","right"][free_leg] if free_leg>=0 else ""),"phase":snappedf(_timer,.01)}
