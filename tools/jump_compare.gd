extends "height_compare.gd"
## Three independent courts. Only the timing of Q varies. Every recorded
## physics tick must agree on controller position and the landing event.
const LATE:=Color("ffbe86")
const SKY:=Color("a3dbfc")
const COLOURS:=[SKY,LIME,LATE]
const RIM:=0
const EDGE:=1
const BAR:=2
const BODIES_CM:=[165,120,180]
const DELAYS:=[[0,9,25],[0,9,25],[0,3,30]]
const LEADS:=[0,42,18]
const WIDTH:=596
const TOP:=261
const DEPTH:=589
var notes:Array[Label]=[]
var badges:Array[Label]=[]
var trails:Array[Line2D]=[]
var traces:Array[PackedVector3Array]=[]
var status:Label

func make():
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    root.size=Vector2i(1920,1080)
    normal.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    bold.font_names=normal.font_names
    bold.font_weight=730
    bar(0,0,1920,1080,BG)
    bar(46,40,7,85,LIME)
    number=note("",76,32,500,38,23,LIME,true)
    top=note("",74,66,410,67,48,TEXT,true)
    sub=note("",456,73,812,58,28,SUBTLE)
    note("REF02     /     公司庭院",1320,32,552,45,28,TEXT,true,2)
    note("60 Hz    ·    1/3 速回放    ·    同步侧视",1290,81,583,43,23,SUBTLE,false,2)
    for j in 3:
        var x:=46+616*j
        bar(x,165,WIDTH,766,Color("20344b"))
        bar(x,165,WIDTH,4,COLOURS[j])
        note(["普通跳","及时接翻","延后接翻"][j],x+25,184,248,61,33,TEXT,true)
        badges.append(note("",x+203,187,WIDTH-229,57,26,COLOURS[j],true,2))
        create_view(Rect2i(x,TOP,WIDTH,DEPTH))
        var trail:=Line2D.new()
        trail.width=3.
        trail.default_color=COLOURS[j]
        trail.antialiased=true
        trail.begin_cap_mode=Line2D.LINE_CAP_ROUND
        trail.end_cap_mode=Line2D.LINE_CAP_ROUND
        root.add_child(trail)
        trails.append(trail)
        traces.append(PackedVector3Array())
        notes.append(note("",x+23,858,310,62,28,TEXT,true))
        labels.append(note("",x+313,858,WIDTH-337,62,24,COLOURS[j],false,2))
    inputs=note("",46,952,678,60,29,TEXT,true)
    status=note("",686,953,789,60,26,SUBTLE,false,1)
    clock_label=note("",1468,954,407,59,27,LIME,true,2)
    bar(46,1032,1828,5,Color("34485f"))
    line=bar(46,1032,1,5,LIME)

func prepare(section:int) -> bool:
    for j in views.size():
        var game=views[j]
        var a=game.get_node("Runner")
        if game.profile!=section and not game.choose(section):return false
        for m in game.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
        a.choices.company()
        a.reset_player(1)
        for n in 18:a._drive(RATE,0,0,false)
        if not a.fit.set_at_rest(a,BODIES_CM[section]*.01):return false
        # A non-colliding screen hides neighbouring lanes. In side view the
        # taller rail behind this one would otherwise cover the plotted arc.
        var court=game.get_node("Arena/REF02")
        if section==RIM:
            court._box(Vector3(-9.55,4.3,-12.10),Vector3(6.,6.,.02),Color("375768"))
        elif section==BAR:
            court._box(Vector3(-11.06,1.3,-1.),Vector3(.02,6.,24.),Color("375768"))
        a.reset_player(2 if section==BAR else a.Office.SUMMIT)
        for n in 18:a._drive(RATE,0,0,false)
        badges[j].text="只按空格" if j==0 else "空格后 %.2f 秒按 Q"%(DELAYS[section][j]*RATE)
        traces[j].clear()
    return true

func draw_path(section:int,j:int,a):
    var cam:Camera3D=cams[j]
    var look:=Vector3(-9.53,4.31,-10.)
    var offset:=Vector3(.0,.023,2.65)
    if section==BAR:
        look=Vector3(a.position.x,1.30,a.position.z-.16)
        offset=Vector3(2.61,.025,.0)
    cam.size=3.57 if section==RIM else (3.16 if section==EDGE else 3.84)
    cam.position=look+offset
    cam.look_at(look)
    var path:=PackedVector2Array()
    for p in traces[j]:
        var point:=cam.unproject_position(p)
        if point.x>=0. and point.x<WIDTH:path.append(point+Vector2(46+616*j,TOP))
    trails[j].points=path

func main():
    make()
    await physics_frame
    await physics_frame
    for section in 3:
        top.text=["白阶跳上绿顶","贴边再起跳","冲刺越栏"][section]
        number.text="跳跃对照     /     %02d"%(section+1)
        sub.text=["白龙娘    ·    165 cm      /      台面高差 68 cm","女性    ·    120 cm      /      贴近台沿后起跳","男性    ·    180 cm      /      跨过 80 cm 矮栏"][section]
        print("CHAPTER ",section+1," ",frame," ",top.text)
        if not prepare(section):
            push_error("Cannot prepare jump review")
            quit(1)
            return
        var touch:=[-1,-1,-1]
        var launched:=[false,false,false]
        var turns:=[false,false,false]
        var refused:=[false,false,false]
        var inverted:=false
        var error:=0.
        var lead:int=LEADS[section]
        var end:=76 if section!=BAR else 91
        await physics_frame
        for i in range(-lead-14,end):
            var forward:bool=i>=-lead and (touch[0]<0 or i<=touch[0]+3)
            var run:bool=forward and section==BAR
            var base:Vector3
            for j in 3:
                var a=views[j].get_node("Runner")
                a._key=KEY_SPACE if i==0 else (KEY_Q if j and i==DELAYS[section][j] else 0)
                a._drive(RATE,0,-1 if forward else 0,run)
                if i>=0 and touch[j]<0:
                    traces[j].append(a.global_position)
                    if not a.is_on_floor():launched[j]=true
                    elif launched[j]:touch[j]=i
                    if j==0:base=a.position
                    else:error=maxf(error,base.distance_to(a.position))
                if a.air_link.active:
                    turns[j]=true
                    var sk:Skeleton3D=a._anim.get_parent()
                    if j==1 and sk.get_bone_global_pose(sk.find_bone("head")).origin.y<sk.get_bone_global_pose(sk.find_bone("pelvis")).origin.y-.15:inverted=true
                if not a.air_link.reason.is_empty():refused[j]=true
                draw_path(section,j,a)
                var state:=("助跑" if run else "走近台沿") if forward else "准备"
                if i>=0:state="腾空" if launched[j] else "蹬地"
                if a.air_link.active:state="空中前翻"
                if refused[j]:state="时间不足，继续跳"
                if touch[j]>=0:state=["普通落地","前翻落地","保留普通跳"][j]
                notes[j].text=state
                labels[j].text="落地   %.2f s"%(touch[j]*RATE) if touch[j]>=0 else "高度   %.2f m"%maxf(0.,a.position.y)
            var keys:="Shift + W" if section==BAR else "W"
            inputs.text=keys+"    +    空格起跳" if i>=0 else ("按住    "+keys if forward else "从同一位置出发")
            if touch[0]>=0 and not forward:inputs.text="松开方向，落地收步"
            status.text="轨迹线记录碰撞体底部" if touch[0]<0 else "三组在同一帧着地    ·    最大位置差 %.2f mm"%(1000.*error)
            clock_label.text="按空格后   %.2f s"%(maxi(0,i)*RATE) if i>=0 else "准备起跳"
            line.size.x=1828.*(i+lead+15)/(end+lead+14)
            for repeat in (3 if i>=0 else 1):await movie_shot()
        var result:bool=touch[0]>0 and touch[0]==touch[1] and touch[0]==touch[2] and error<.003
        for game in views:
            var actor=game.get_node("Runner")
            if not actor.is_on_floor() or absf(actor.position.y-(0. if section==BAR else 3.68))>.02:result=false
        print("JUMP_REVIEW ",section," touch=",touch," turns=",turns," refused=",refused," drift=",error)
        if not result or not inverted or turns!=[false,true,false] or refused!=[false,false,true]:
            push_error("Unexpected trajectory or animation")
            quit(1)
            return
    print("FILM_OK frames=",frame)
    quit()
