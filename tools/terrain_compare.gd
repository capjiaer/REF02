extends "height_compare.gd"
## Render real court input through the five original physics worlds.
enum { LAST, UPSLOPE, CORNER, RAIL, TREAD, GRIP, VANISH }
const PROFILES:=[0,1,0,2,1,0,0]
const STARTS:=[10,6,10,2,14,11,1]
const HEIGHT_VIEW:=[2.91,2.32,2.75,1.54,2.18,1.77,4.21]
const DROP_HEIGHT:=6.55
const REMOVE_AT:=37
var platforms:Array[Node3D]=[]

func _initialize():
    headings=["坡顶起跳","沿坡前翻","坡边后翻","越栏折返","前翻登阶","抓沿停留","落点消失"]
    captions=[
        "白龙娘    ·    F6 最后一级   /   从 1.26 m 跳上 1.60 m 平台",
        "女性    ·    6 号坡道   /   顺着上坡方向团身前翻",
        "白龙娘    ·    坡顶横站   /   靠近边缘，向身后的台阶落地",
        "男性    ·    80 cm 矮栏   /   前翻越过，再后翻回到原侧",
        "女性    ·    F10   /   贴近 60 cm 台阶前翻上台",
        "白龙娘    ·    F7   /   面向 1.60 m 高台，双手抓沿后再登顶",
        "白龙娘    ·    临时平台   /   腾空后撤走橙色落点，落差 6.55 m"]
    lengths=[108,108,105,196,104,188,156]
    book="地形衔接"
    super()

func prepare(section:int) -> bool:
    for j in views.size():
        var scene=views[j]
        var a=scene.get_node("Runner")
        if scene.profile!=PROFILES[section]:scene.choose(PROFILES[section])
        for m in scene.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
        a.choices.company()
        a.reset_player(1)
        for n in 18:a._drive(RATE,0,0,false)
        if not a.fit.set_at_rest(a,HEIGHTS[j]):return false
        a.reset_player(STARTS[section])
        match section:
            LAST:a.position=Vector3(9.95,1.261,-8.50)
            UPSLOPE:a.position=Vector3(7.,.84,-4.)
            CORNER:a.position=Vector3(7.60,1.61,-6.55)
            RAIL:a.position=Vector3(-9.2,.01,.45)
            VANISH:
                # Only the five recording worlds get these two platforms.
                var court=scene.get_node("Arena/REF02")
                var h:=DROP_HEIGHT
                # Flat metre grid for the review camera. Untitled boxes
                # are visual only and cannot become targets or supports.
                court._box(Vector3(-1.6,5.,1.),Vector3(.08,10.,14.),Color("213f55"))
                for line_id in range(-5,8):
                    court._box(Vector3(-1.55,5.,float(line_id)),Vector3(.012,10.,.018),Color("396075"))
                for metre in range(1,10):
                    court._box(Vector3(-1.54,float(metre),1.),Vector3(.012,.018,14.),Color("396075"))
                court._box(Vector3(-1.53,h,1.),Vector3(.012,.033,14.),Color("d9933b"))
                court._box(Vector3(0.,h*.5,5.3),Vector3(2.,h,4.),Color("168778"),"Takeoff")
                platforms.append(court._box(Vector3(0.,h-.10,-.7),Vector3(2.,.2,8.),Color("f28b24"),"Landing"))
                a.position=Vector3(0.,h+.015,4.)
        for n in 18:a._drive(RATE,0,0,false)
    return true

func commands(section:int,i:int) -> Dictionary:
    var button:=0
    var axis:=0
    var keys:="准备"
    if i>=0:
        match section:
            LAST:
                if i==0:button=KEY_SPACE
                if i<67:axis=-1
                keys="W   +   空格     跃上坡顶" if axis else "松开方向"
            CORNER:
                if i==7:button=KEY_E
                keys="E     后空翻" if i>=7 else "准备"
            VANISH:
                if i==7:button=KEY_Q
                if i==REMOVE_AT:
                    for j in views.size():
                        var a=views[j].get_node("Runner")
                        if not a._flight or a._flight.open_end or a._elapsed<=a._flight.push or a._elapsed>=a._flight.touch:
                            push_error("必须在真实起跳后、预计落地前移走落点")
                        platforms[j].free()
                    platforms.clear()
                if i>=7:keys="Q     起跳前翻" if i<REMOVE_AT else "松键     橙色平台消失"
                if i>=65:
                    var actor=views[0].get_node("Runner")
                    keys="不按键     保留向前的速度" if not actor.is_on_floor() else "不按键     落地收势"
            GRIP:
                if i==7:button=KEY_Q
                if i==98:button=KEY_F
                keys="Q     向高台起跳" if i<48 else ("不按键     保持抓沿" if i<98 else "F     撑上台面")
            RAIL:
                if i==7:button=KEY_Q
                if i==102:button=KEY_E
                keys="Q     前空翻" if i<102 else "E     反向越回"
            _:
                if i==7:button=KEY_Q
                keys="Q     前空翻" if i>=7 else "准备"
    if i<7 and section!=LAST:keys="准备"
    return {"button":button,"axis":axis,"sprint":false,"keys":keys}

func sample(section:int,j:int,a,cmd:Dictionary,state:Dictionary):
    var p:Vector3=a.position
    var cam:Camera3D=cams[j]
    var look:=Vector3(p.x,HEIGHT_VIEW[section],p.z)
    var offset:=Vector3(1.98,.28,.08)
    if section in [LAST,CORNER,TREAD]:
        offset=Vector3(.04,.42,-1.96 if section==LAST else 1.96)
        look.x+=(-.08 if section==LAST else .09)
    if section==GRIP:offset=Vector3(-2.05,.18,-.08)
    if section==VANISH:
        # Keep the vertical metre scale fixed. Pan just enough for the run-out.
        look.z=lerpf(1.46,p.z,.38)
        offset=Vector3(3.,.075,0.)
        if a._carry_fall:
            state.started=true
            if a.velocity.z>-.4 or a.velocity.y>-.30 or a.is_on_floor():state.invalid=true
        if a._landing>0. and p.y>.025:state.invalid=true
    cam.position=look+offset
    cam.look_at(look)
    cam.size=4.22 if section not in [UPSLOPE,TREAD] else 4.52
    if section==VANISH:cam.size=9.23
    labels[j].text="位置 Y    %.2f m"%(0. if absf(p.y)<.005 else p.y)
    var name:String=a._anim.current_animation
    state.clips[name]=true
    if a.surfaces.grip.holding:state.started=true
    if a._action.begins_with("ref_043"):state.resumed=true
    var text:="站定"
    if a._carry_fall:text="自由下落    %.1f m/s"%(-a.velocity.y)
    elif a.surfaces.grip.holding:text="双手挂沿"
    elif name=="ref_064":text="撑起" if state.started else "伸手抓沿"
    elif name.begins_with("ref_043"):text="团身前翻"
    elif name.begins_with("ref_044"):text="后空翻"
    elif name=="ref_017":text="起跳"
    elif name=="ref_018":text="腾空"
    elif name=="ref_019":text="着地" if a.is_on_floor() else "准备落地"
    elif cmd.axis!=0:text="向前走"
    gaps[j].text=text

func completed(section:int,j:int,state:Dictionary) -> bool:
    var a=views[j].get_node("Runner")
    if not a.is_on_floor() or a._action!=&"" or absf(a.fit.height-HEIGHTS[j])>.0001:return false
    var y:float=a.position.y
    var back:bool="ref_044" in state.clips or "ref_044_r" in state.clips
    match section:
        LAST:return "ref_017" in state.clips and absf(y-1.6)<.02
        UPSLOPE:return state.resumed and absf(y-1.6)<.02
        CORNER:return back and absf(y-1.26)<.02
        RAIL:return state.resumed and back and y<.02 and a.position.z>-.45
        TREAD:return state.resumed and absf(y-1.20)<.02
        GRIP:return state.started and absf(y-1.6)<.02
        VANISH:
            return state.started and state.resumed and not state.has("invalid") and absf(y)<.02 and a.position.z<1.7
    return false
