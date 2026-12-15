extends RefCounted
# A sparse set of contact points in REF02 bone-local metres, measured on the
# bind skin. Evaluate the actual pose, including blends between source keys.
# Heel, ball and toe tips are weighted across two bones, just like the skin.
const SOLE:=[
    [.5371,Vector3(.0003,-.0115,.0753),Vector3(0,.4968,.0354)],
    [.6077,Vector3(.0318,.0069,.0679),Vector3(.0315,.4960,.0156)],
    [.7933,Vector3(.0340,.0264,.0600),Vector3(.0337,.4949,-.0054)]
]
const TOE:=[
    [.8950,Vector3(.0218,.1104,.0255),Vector3(-.0217,-.0271,-.0160)],
    [.5723,Vector3(-.0127,.1300,.0164),Vector3(.0127,-.0055,-.0155)],
    [.0375,Vector3(-.0187,.1706,-.0018),Vector3(.0186,.0390,-.0150)],
    [.0235,Vector3(-.0188,.1800,-.0073),Vector3(.0188,.0498,-.0138)],
    [.0282,Vector3(-.0213,.1833,-.0151),Vector3(.0212,.0560,-.0079)],
    [.0355,Vector3(-.0217,.1823,-.0242),Vector3(.0217,.0587,.0007)]
]
const HEAD:=[Vector3(-.0156,.1829,-.1049),Vector3(-.0145,.1570,-.1119),Vector3(0,.1350,-.1141),Vector3(0,.1171,-.1118)]

static func lowest(points:Array,foot:Transform3D,other:Transform3D,mirror:Vector3) -> float:
    var low:=INF
    for point in points:
        var a:Vector3=foot*(point[1]*mirror)
        var b:Vector3=other*(point[2]*mirror)
        low=minf(low,lerpf(b.y,a.y,point[0]))
    return low

static func apply(sk:Skeleton3D,actor:CharacterBody3D,legs:Array):
    var floor_y:=sk.to_local(actor.position).y
    var low:=INF
    for side in 2:
        var chain:Array=legs[side]
        var foot:=sk.get_bone_global_pose(chain[2])
        var sign_x:=Vector3(1. if side==0 else -1.,1.,1.)
        low=minf(low,lowest(SOLE,foot,sk.get_bone_global_pose(chain[1]),sign_x))
        low=minf(low,lowest(TOE,foot,sk.get_bone_global_pose(chain[3]),sign_x))
    var head:=sk.get_bone_global_pose(sk.find_bone("Head"))
    for p in HEAD:low=minf(low,(head*p).y-.003)
    var lift:=clampf(floor_y+.002-low,0.,.075)
    if lift>.0001:
        var pose:=sk.get_bone_global_pose(actor.fit.pelvis)
        pose.origin.y+=lift
        sk.set_bone_global_pose(actor.fit.pelvis,pose)
