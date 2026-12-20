extends RefCounted
## Measure consecutive poses on a fitted skeleton. Same representation
## for source-boundary screening and for real, post-correction frames.
const BONES:=[&"pelvis",&"spine_03",&"head",&"hand_l",&"hand_r",&"foot_l",&"foot_r",
    &"ball_l",&"ball_r",&"thigh_l",&"thigh_r",&"calf_l",&"calf_r",
    &"upperarm_l",&"upperarm_r",&"lowerarm_l",&"lowerarm_r"]
var _indices:=PackedInt32Array()
var rig:Skeleton3D
var sole
var hz:int
var peak_deg:=0.
var peak_mps:=0.
var delta_mps:=0.
var slide_m:=0.
var samples:=0
var loaded:=0
var minimum:=INF
var _last:Dictionary={}
var _speed:=Vector3.ZERO
var _prior_speed:=false
var _planted:=[false,false]

func _init(sk:Skeleton3D,foot,rate:int):
    rig=sk
    sole=foot
    hz=rate
    for k in BONES:
        var idx:=rig.find_bone(k)
        assert(idx>=0,"缺少测量关节 "+String(k))
        _indices.append(idx)

static func vector(v:Vector3) -> Array:
    return [v.x,v.y,v.z]

static func turn(q:Quaternion) -> Vector3:
    if q.w<0.:q=-q
    var v:=Vector3(q.x,q.y,q.z)
    return v.normalized()*rad_to_deg(2.*atan2(v.length(),q.w))

func read(space:Transform3D) -> Dictionary:
    var p:=PackedVector3Array()
    var q:Array[Quaternion]=[]
    for idx in _indices:
        var t:=space*rig.get_bone_global_pose(idx)
        p.append(t.origin)
        q.append(t.basis.orthonormalized().get_rotation_quaternion().normalized())
    var scale:=space.basis.y.length()
    var low:float=sole.lowest(true,Vector3.UP,true)*scale+space.origin.y
    var gap:Vector2=sole.per_foot*scale+Vector2.ONE*space.origin.y
    return {"pos":p,"rot":q,"gap":gap,"low":low}

func port(first:Dictionary,second:Dictionary,entry:bool,mode:String,speed:float) -> Dictionary:
    var end:=first if entry else second
    var facing:Vector3=end.rot[0]*Vector3.BACK
    var pose:={}
    for j in 9:
        var a:Quaternion=first.rot[j]
        var b:Quaternion=second.rot[j]
        var q:Quaternion=end.rot[j]
        pose[String(BONES[j])]={"p":vector(end.pos[j]),"q":[q.x,q.y,q.z,q.w],
            "v":vector((second.pos[j]-first.pos[j])*speed),
            "omega":vector(turn(b*a.inverse())*speed)}
    # Ground-side candidates are relative to the lower measured sole.
    # A kinematic marker alone never certifies physical support.
    var g:Vector2=end.gap
    var support:="air"
    if mode=="ground":
        support="both" if absf(g.x-g.y)<.024 else "left" if g.x<g.y else "right"
    return {"state":mode,"support_hint":support,"sole_m":[g.x,g.y],
        "yaw_deg":rad_to_deg(atan2(facing.x,facing.z)),"pose":pose}

static func distance(before:Dictionary,after:Dictionary) -> Dictionary:
    var maximum:=0.
    var limb:=0.
    for j in BONES.size():
        var a:Quaternion=before.rot[j]
        maximum=maxf(maximum,turn(after.rot[j]*a.inverse()).length())
        if j in [3,4,5,6]:limb=maxf(limb,after.pos[j].distance_to(before.pos[j]))
    return {"angle":maximum,"pelvis":before.pos[0].distance_to(after.pos[0]),"limb":limb}

func observe(now:Dictionary,on_support:bool,plane:=0.) -> Dictionary:
    var reading:Dictionary={}
    if not _last.is_empty():
        var step:=distance(_last,now)
        var velocity:Vector3=(now.pos[0]-_last.pos[0])*hz
        peak_deg=maxf(peak_deg,step.angle)
        peak_mps=maxf(peak_mps,velocity.length())
        reading={"degrees":snappedf(step.angle,.01),"pelvis_mps":snappedf(velocity.length(),.001),
            "limb_mm":snappedf(step.limb*1000.,.01),"surface_mm":snappedf((now.low-plane)*1000.,.01),"slide_mm":null}
        if _prior_speed:
            delta_mps=maxf(delta_mps,velocity.distance_to(_speed))
            reading.delta_mps=snappedf(velocity.distance_to(_speed),.001)
        _speed=velocity
        _prior_speed=true
        samples+=1
    minimum=minf(minimum,now.low-plane)
    for leg in 2:
        var down:bool=on_support and absf(now.gap[leg]-plane)<.016
        if down:
            if _planted[leg]:
                # Heel-to-toe roll is natural. Track the more stationary
                # of the two contact points while a foot remains loaded.
                var motion:=INF
                for index in [5+leg,7+leg]:
                    motion=minf(motion,(now.pos[index]-_last.pos[index]).slide(Vector3.UP).length())
                slide_m=maxf(slide_m,motion)
                reading.slide_mm=snappedf(maxf(float(reading.slide_mm) if reading.slide_mm!=null else 0.,motion*1000.),.01)
                loaded+=1
        _planted[leg]=down
    _last=now
    return reading

func summary() -> Dictionary:
    return {"degrees":snappedf(peak_deg,.01),"pelvis_mps":snappedf(peak_mps,.001),
        "delta_mps":snappedf(delta_mps,.001),"slide_mm":snappedf(slide_m*1000.,.01) if loaded else null,
        "contact_pairs":loaded,"surface_mm":snappedf(minimum*1000.,.01),"intervals":samples}
