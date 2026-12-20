extends RefCounted
## Drive an independently chosen body pose from the carrier's existing
## clock. Only the original motor may move the capsule or initiate contact.
const Sampler=preload("res://library/cells/pose_sampler.gd")
const Grade=preload("res://library/links/grade.gd")
const Parts=preload("res://library/cells/part_library.gd")
const BLEND_SECONDS:=.145
const ARRIVAL_SECONDS:=.125
var queue:Array=[]
var decision:Dictionary={}
var current:Dictionary={}
var _bank:={}
var _touch:={}
var _support:Dictionary={}
var _previous:=""
var _last_clip:=""
var _replaced:=false
var _age:=0.
var _available:=0.

func clear(rebind:=false):
    queue=[]
    decision={}
    current={}
    _previous=""
    _touch={}
    _support={}
    _last_clip=""
    _replaced=false
    _age=0.
    if rebind:_bank.clear()

func _fallback(reason:String):
    queue=[]
    current={}
    decision.fallback=reason

func _clear(a,span:float,low:=0.,high:=0.) -> bool:
    # Additional clearance for the alternate pose. Only the measured
    # continuous terrain grid can intersect this auxiliary volume. The
    # carrier retains all its normal checks and the motor still collides.
    var scale:float=a.fit.ratio
    var facing:Vector3=a._facing
    var margin:=1.26*scale
    var height:float=a.fit.height+1.85+high-low
    var origin:Vector3=a.global_position+Vector3.UP*(.024+height*.5+low)+facing*span*.5
    var basis:=Basis(Vector3.UP,atan2(facing.x,facing.z))
    return a.perception.box_clear(Transform3D(basis,origin),Vector3(2.*margin,height,span+2.*margin),_support)

func _footing(a,pos:Vector3) -> bool:
    if _support.is_empty():return a.GroundPatch.supported(a,pos,a._facing,a.fit.ratio,true)
    var hit:Dictionary=a.perception.ground(pos,.125,.145,Grade.MIN_UP)
    return not hit.is_empty() and _support.has([hit.rid,hit.shape]) and a.GroundPatch.stance(a,hit,a._facing,a.fit.ratio,Grade.MIN_UP)

func _room(a,span:float) -> bool:
    var pos:Vector3=a.global_position
    var start:Dictionary=a.perception.ground(pos,.125,.145,Grade.MIN_UP)
    if a.GroundPatch.continuous_grid(start):
        _support[[start.rid,start.shape]]=true
    if not _footing(a,pos):return false
    if span<=.01:return _clear(a,0.)
    if not _support.is_empty():
        var grade:=Grade.new()
        if grade.measure(a,a._facing,span,0.):
            for contact in grade.contacts:
                if not _support.has(contact):return false
            var lo:=0.
            var hi:=0.
            for y in grade.heights:
                lo=minf(lo,y)
                hi=maxf(hi,y)
            return _clear(a,span,lo,hi)
    # A deck, or a flat stretch of a continuous grid.
    var steps:=ceili(span/.115)
    for i in range(1,steps+1):
        if not _footing(a,pos+a._facing*(i*span/steps)):return false
    return _clear(a,span)

func begin(a,action:String,clips:Array) -> Array:
    clear()
    var cells=a.choices.cells
    if cells.sources.is_empty() or not cells.library.groups.has(action):return clips
    var request:={}
    for key in cells.actions[action].chain:
        var id:String=action+"/"+key
        if cells.sources.has(id):request[key]=cells.sources[id]
    if request.is_empty():return clips
    var plan:=Parts.compose(cells,action,clips)
    decision={"action":action,"requested":request,"carrier":clips.duplicate(),"parts":[]}
    if plan.has("error"):
        _fallback(plan.error)
        return clips
    for item in plan.queue:decision.parts.append(item.part.id)
    if not plan.changed:return clips
    if a._ground_speed()>.1 or not a._held.is_zero_approx() or a._landing>0.:
        _fallback("移动或连续起跳保留原片")
        return clips
    # A launch includes its recorded step. Its matching take supplies the
    # physical path, impulse, support foot and clock for the rest of the move.
    var carrier:Array=[]
    for take in cells.actions[action].takes:
        if take[0]==plan.queue[0].part.clip:carrier=take
    if carrier.is_empty():
        _fallback("起跳片源没有对应轨迹")
        return clips
    var span:=0.
    if action=="frontflip":
        if not a._anim.has_animation(carrier[0]):
            _fallback("没有可用的起跳片源")
            return clips
        var path:PackedVector3Array=a._anim.get_animation(carrier[0]).get_meta("trajectory",PackedVector3Array())
        if path.is_empty():
            _fallback("缺少位移轨迹")
            return clips
        span=path[-1].z
    if not _room(a,span):
        _fallback("替换段净空或支撑不足")
        return clips
    var modified:=false
    for i in plan.queue.size():
        var item:Dictionary=plan.queue[i]
        var name:String=item.part.clip
        var driver:String=carrier[0] if carrier.size()==1 else carrier[i]
        item.base=Parts.source(cells,driver,item.part.cell)
        if item.base.is_empty():
            _fallback("未找到同类基础单元")
            return clips
        modified=modified or driver!=name
        if not _bank.has(name):
            var reader:=Sampler.new()
            if not reader.bind(a._anim,name):
                _fallback("角色缺少对应骨骼轨道")
                return clips
            _bank[name]=reader
    if action=="frontflip" and plan.queue[1].part.clip!=plan.queue[2].part.clip:
        var turn:Dictionary=plan.queue[1].part
        _touch=_bank[turn.clip].seam(_bank[plan.queue[2].part.clip],turn.limit)
        if _touch.is_empty():
            _fallback("落地接口骨骼不匹配")
            return clips
    decision.carrier=carrier.duplicate()
    if modified:queue=plan.queue
    return carrier

func _slot(name:String,frame:float) -> Dictionary:
    for slot in queue:
        var base:Dictionary=slot.base
        if base.clip==name and frame+.0001>=base.first and frame+.0001<base.limit:return slot
    return {}

func prepare(a,tick:float):
    var name:String=a._anim.current_animation
    var frame:float=(a._anim.current_animation_position+tick*a._anim.speed_scale)*Sampler.HZ
    var slot:=_slot(name,frame)
    if slot.is_empty():
        _previous=""
        _last_clip=""
        _replaced=false
        if not a.air_link.active and not a.air_link.armed and a._landing<=0.:clear()
        return
    var part:Dictionary=slot.part
    # A newly arrived wall can invalidate an optional pose even if the
    # capsule can still follow its path. Restore the current carrier only.
    if not _clear(a,0.):
        if _replaced and not a._bridge.starting():a._bridge.capture(a._anim,BLEND_SECONDS,false)
        _fallback("运动中出现新遮挡，恢复基础姿势")
        return
    if part.id==_previous:return
    _previous=part.id
    _age=0.
    if part.cell=="land" and decision.action=="jump" and not _footing(a,a.global_position):
        _fallback("实际落点需要原片支撑")
        return
    if part.cell=="flight" and part.clip!=name:
        var g:float=a.jump_gravity()
        var v:float=a.velocity.y
        _available=clampf((v+sqrt(maxf(0.,v*v+2.*g*(a.global_position.y-a._jump_floor))))/g,.12,.85)
    var matched:bool=part.cell=="land" and not _touch.is_empty()
    if not matched and _last_clip!=part.clip and not a._bridge.starting() and (part.clip!=name or _replaced):
        a._bridge.capture(a._anim,BLEND_SECONDS,false)
    _last_clip=part.clip
    _replaced=part.clip!=name

func apply(a,dt:float):
    current={}
    var name:String=a._anim.current_animation
    var frame:float=a._anim.current_animation_position*Sampler.HZ
    var slot:=_slot(name,frame)
    if slot.is_empty():return
    var part:Dictionary=slot.part
    var base:Dictionary=slot.base
    var u:=clampf((frame-base.first)/maxf(1.,base.limit-base.first-1),0.,1.)
    if part.cell=="flight" and part.clip!=name and _available>0.:
        u=clampf(_age/_available,0.,1.)
    var donor:float=part.first+u*(part.limit-part.first-1)
    if part.clip!=name:_bank[part.clip].sample(part,donor)
    if part.cell=="turn_front" and not _touch.is_empty():
        _bank[part.clip].align(_touch,smoothstep(part.limit-12.,part.limit,frame))
    current={"id":part.id,"cell":part.cell,"clip":part.clip,"source_frame":donor,
        "weight":1.,"bridge":a._bridge.busy(),"carrier":base.clip,"carrier_frame":frame}
    # A confirmed landing needs its stance at contact. Finish matching
    # in the descending part of the current flight, while the feet are
    # still free, instead of pulling a planted foot across the ground.
    if part.cell=="flight" and a.velocity.y<0. and not a.air_link.active:
        var arrival:Dictionary=queue[-1].part
        var ahead:=_approach(a)
        if ahead>0.:
            _bank[arrival.clip].sample(arrival,arrival.first,ahead,true)
            current.arrival=arrival.id
            current.arrival_weight=ahead
    _age+=dt

func _approach(a) -> float:
    var t:=ARRIVAL_SECONDS
    var g:float=a.jump_gravity()
    var v:float=-a.velocity.y
    var reach:float=v*t+.5*g*t*t
    var hit:Dictionary=a.perception.ground(a.global_position,.015,reach+.02,Grade.MIN_UP)
    if hit.is_empty() or not a.GroundPatch.safe_surface(hit.collider):return 0.
    var drop:float=maxf(0.,a.global_position.y-hit.position.y)
    var remaining:float=(sqrt(v*v+2.*g*drop)-v)/g
    return 1.-smoothstep(0.,t,remaining)
