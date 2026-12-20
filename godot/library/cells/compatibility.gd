extends RefCounted
## Use on an isolated rig. For each real source pair, sample both boundary
## poses, then exercise the original take or the standard pose bridge.
## This is a kinematic screening pass, never a permission to launch.
const Measure=preload("res://library/cells/rig_measure.gd")
const Reader=preload("res://library/cells/pose_sampler.gd")
const Bridge=preload("res://library/pose_bridge.gd")
const FRAMES:=6
var bank:={}
var endpoints:={}
var query:Measure
var player:AnimationPlayer
var sole
var sk:Skeleton3D

func _init(animation:AnimationPlayer,foot_support):
    player=animation
    sk=player.get_parent() as Skeleton3D
    sole=foot_support
    query=Measure.new(sk,sole,60)

func _origin(part:Dictionary,frame:int) -> Vector3:
    var clip:Animation=player.get_animation(part.clip)
    if clip.has_meta("trajectory"):
        var path:PackedVector3Array=clip.get_meta("trajectory")
        return path[frame]
    if part.cell=="stride":return Vector3.BACK*(float(clip.get_meta("speed_mps",0.))*frame/60.)
    return Vector3.ZERO

func _point(part:Dictionary,frame:int) -> Dictionary:
    bank[part.clip].sample(part,frame)
    return query.read(Transform3D(Basis.IDENTITY,_origin(part,frame)))

func measure_part(part:Dictionary) -> Dictionary:
    if not bank.has(part.clip):
        var reader:=Reader.new()
        if not reader.bind(player,part.clip):return {}
        bank[part.clip]=reader
    var first:int=part.first
    var last:int=part.limit-1
    if last<=first or first<0:return {}
    var p:=_point(part,first)
    var q:=_point(part,first+1)
    var r:=_point(part,last-1)
    var s:=_point(part,last)
    endpoints[part.id]=[p,s]
    return {"entry":query.port(p,q,true,part["in"].state,60.*part.rate),
        "exit":query.port(r,s,false,part.out.state,60.*part.rate)}

func join(left:Dictionary,right:Dictionary) -> Dictionary:
    var audit:=Measure.new(sk,sole,60)
    var contiguous:bool=left.clip==right.clip and left.limit==right.first
    var on_ground:bool=left.out.state=="ground"
    var end:Dictionary=endpoints[left.id][1]
    var src:=_origin(left,left.limit-1)
    var dst:=_origin(right,right.first)
    # Rebase both roots. Velocity is retained inside each source segment.
    var offset:=Vector3.ZERO if contiguous else src-dst
    var next:Dictionary=endpoints[right.id][0]
    var before:=Measure.distance(end,next)
    var bridge:=Bridge.new()
    if not contiguous:
        bank[left.clip].sample(left,left.limit-1)
        bridge.capture(player,FRAMES/60.,false,on_ground)
    audit.observe(end,on_ground,src.y)
    for i in FRAMES:
        var f:int=right.first+i
        bank[right.clip].sample(right,f)
        if not contiguous:bridge.apply(1./60.)
        var p:=_origin(right,f)+offset
        var pose:Dictionary=audit.read(Transform3D(Basis.IDENTITY,p))
        audit.observe(pose,on_ground,src.y)
    var row:=audit.summary()
    row.raw_deg=snappedf(before.angle,.01)
    row.raw_limb_mm=snappedf((next.pos[3]+offset-end.pos[3]).length()*1000.,.01)
    for bone in [4,5,6]:
        row.raw_limb_mm=maxf(row.raw_limb_mm,snappedf((next.pos[bone]+offset-end.pos[bone]).length()*1000.,.01))
    row.raw_pelvis_mm=snappedf((next.pos[0]+offset-end.pos[0]).length()*1000.,.01)
    row.mode="continuous" if contiguous else "bridge"
    var limits:=[]
    if audit.peak_deg>50.:limits.append("角度")
    if audit.peak_mps>16.:limits.append("骨盆速度")
    if on_ground:
        if audit.minimum<-.003:limits.append("低于支撑平面")
        if not audit.loaded:limits.append("未测到连续承重")
        elif audit.slide_m>.025:limits.append("支撑脚偏移")
    else:
        # No synthetic floor is introduced into an airborne connection.
        row.surface_mm=null
    row.flags=limits
    return row
