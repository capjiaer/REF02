extends "terrain_sweep.gd"
## A tap only buys a small lead. A held key must not turn into a second
## automatic climb request once the hands have arrested the fall.
var caught:=0
var denied:=0
var climbed:=0
var cm:=0

func attempt(place:String,mode:String):
    var blue:=place!="block"
    var walk:=mode=="walk"
    var jumping:=mode in ["jump","jump_tap","jump_free"]
    var expected:=mode in ["walk","tap","hold","carry","jump","jump_tap"]
    var tag:="fall%d_%s_%s"%[cm,place,mode]
    start(1,tag,false)
    if a.office:
        key(KEY_6 if blue else KEY_7,true)
        expect(a.station==(a.Office.FALL_WALL if blue else a.Office.FALL_LEDGE),"抓取定位键")
    else:
        a.position=Vector3(31.,5.01,-.61)
        a._facing=Vector3.FORWARD
        a._yaw=0.
        a._model.rotation.y=PI
    hold(.23)
    var origin:Vector3=a.position
    expect(a.is_on_floor(),"离台前必须站稳")
    var scale:float=a.body_scale
    var edge:=0. if not a.office else -8.30 if blue else -10.50
    if jumping:tick(KEY_SPACE)
    elif not walk:
        a.position.z=edge+(1. if blue else -1.)*(1.50 if mode=="far" else .60)*scale
        a.motor.slide(0.)
        # Low initial speed keeps the rim out of reach past the whole
        # buffer even on the shortest rig. A fast fall can reach it in time.
        a.velocity=Vector3.DOWN*(.45 if mode=="expired" else 2.4)
        a._air_time=.10
        if mode=="carry":a._leave_flip(a.velocity,true)
        if mode=="away":
            a._yaw+=PI
            a._facing=-a._facing
            a._model.rotation.y=a._yaw+PI
    if walk and save and a.office:capture(tag)
    var sent:=false
    var off:=not walk and not jumping
    var rose:=false
    var cleared:=false
    var touch:=-1
    var lowest:=origin.y
    var bounce:=0.
    var press:=-1
    var entry:=1.41 if not a.office else .95
    for i in 2*hz:
        if jumping:
            # Leave the high platform through normal input. Hold F at
            # the apex or tap it just before entering reach below the lip.
            rose=rose or a.position.y>origin.y+.04
            off=off or (rose and a.velocity.y<.0)
        else:off=off or not a.is_on_floor()
        var held:=off and mode in ["hold","walk","carry","far","away","jump"]
        var tap:=mode=="tap" or (mode=="jump_tap" and off)
        var request:bool=not sent and (held or mode=="expired" or (tap and a.position.y<origin.y-entry*scale))
        if request:
            sent=true
            press=i
        var gap:float=(a.position.z-edge)*(1. if blue else -1.)
        var retreat:bool=(walk and not off) or (jumping and touch<0 and gap<a._capsule.radius+.04*scale)
        tick(KEY_F if request else 0,int(retreat),false,0,held)
        a.recent.record(a,dt)
        if touch<0 and (a.practice.active or a.surfaces.active):touch=i
        lowest=minf(lowest,a.position.y)
        if not jumping or a.position.y<origin.y:bounce=maxf(bounce,a.position.y-lowest)
        # A capsule may briefly brush the rim while S is still held.
        # Only a landing below that rim ends a jump from the platform.
        cleared=cleared or a.position.y<origin.y-.50*scale
        if off and a.is_on_floor() and touch<0 and (not jumping or cleared):break
    stop()
    if jumping:expect(rose and cleared,"未能从平台跳离")
    var latched:bool=(a.practice.active and a._action==a.practice.CLING) if blue else a.surfaces.grip.holding
    if not expected:
        denied+=1
        expect(touch<0 and not latched and a.is_on_floor(),"无请求、已过期或够不到时误抓")
        return
    expect(latched and touch>=press and press>=0,"未能挂稳")
    if not latched:return
    expect(bounce<.033 and not a._carry_fall,"抓取时向上弹跳")
    if mode in ["tap","jump_tap"]:expect((touch-press)*dt<=a.ref_links.RULES.air_grab_buffer+dt,"提前量失效")
    var chain:Array=a.recent.wall_sequence()
    if blue:expect(not chain.is_empty() and chain[-1].state=="悬停","未记录悬停")
    caught+=1
    if not walk:return
    if blue:
        var y:float=a.position.y
        hold(.68,-1)
        expect(a.position.y>y+.03,"抓墙后不能继续爬")
    else:
        tick(KEY_F)
        hold(1.60)
        expect(a.is_on_floor() and a.position.y>origin.y-.03 and not a.surfaces.active,"再次 F 未登顶")
    climbed+=1

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    for level in [0.,1.20,1.35,1.50,1.65,1.80]:
        start(1,"size",false)
        expect(a.fit.set_at_rest(a,level),"设定身高")
        cm=roundi(100.*level)
        for place in ["blue","block"]:
            for mode in ["walk","hold","carry","tap","free","expired","far","away","jump","jump_tap","jump_free"]:
                attempt(place,mode)
    a.fit.apply(a,0.)
    scene.switch_course()
    cm=0
    for mode in ["walk","hold","carry","tap","free","expired","far","away","jump","jump_tap","jump_free"]:
        attempt("local",mode)
    scene.switch_course()
    a.footwork.enabled=true
    print("FALL_GRABS ",id," hz=",hz," caught=",caught," guards=",denied," up=",climbed," errors=",errors)
