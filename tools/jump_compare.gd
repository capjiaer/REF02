extends "height_compare.gd"
## Three independent courts. Compare an ordinary jump, an early flying
## tuck and a late request, followed by side flips and wall glances.
const LATE:=Color("ffbe86")
const SKY:=Color("a3dbfc")
const COLOURS:=[SKY,LIME,LATE]
const RIM:=0
const EDGE:=1
const BAR:=2
const DASH:=3
const LATERAL:=4
const ALONG:=5
const BODIES_CM:=[165,120,180,0,0,0]
const DELAYS:=[[0,9,25],[0,9,25],[0,3,30],[0,3,30]]
const LEADS:=[0,42,18,40]
var headers:Array[Label]=[]
var sample_only:=false
var distance:=[.0,.0,.0]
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
        headers.append(note("",x+25,184,248,61,33,TEXT,true))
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
        var person:=section if section<=BAR else 0
        if game.profile!=person and not game.choose(person):return false
        for m in game.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
        a.choices.company()
        a.reset_player(1)
        for n in 18:a._drive(RATE,0,0,false)
        if not a.fit.set_at_rest(a,BODIES_CM[section]*.01):return false
        # A non-colliding screen hides neighbouring lanes. In side view the
        # taller rail behind this one would otherwise cover the plotted arc.
        var court=game.get_node("Arena/REF02")
        if section==DASH:
            court._box(Vector3(-2.5,1.8,1.8),Vector3(.02,7.,24.),Color("375768"))
        elif section==LATERAL:
            if j==1:court._box(Vector3(2.5,1.8,6.5),Vector3(.02,7.,12.),Color("375768"))
            else:court._box(Vector3(.0,1.8,4.7),Vector3(12.,7.,.02),Color("375768"))
        elif section==RIM:
            court._box(Vector3(-9.55,4.3,-12.10),Vector3(6.,6.,.02),Color("375768"))
        elif section==BAR:
            court._box(Vector3(-11.06,1.3,-1.),Vector3(.02,6.,24.),Color("375768"))
        a.reset_player(1 if section>=DASH else (2 if section==BAR else a.Office.SUMMIT))
        if section==ALONG:
            # Leave the same high face visible throughout each turn.
            var yaw:=deg_to_rad([-108.,114.,68.][j])
            a.position=[Vector3(-4.65,.001,-7.65),Vector3(-7.34,.001,-7.52),Vector3(-5.38,.001,-7.18)][j]
            a._yaw=yaw-PI
            a._facing=Vector3.BACK.rotated(Vector3.UP,yaw)
            a._model.rotation.y=yaw
            headers[j].text=["向左前翻","向右前翻","后空翻"][j]
            badges[j].text=["Q   /   与墙夹角 18°","Q   /   与墙夹角 24°","E   /   与墙夹角 22°"][j]
        elif section==LATERAL:
            headers[j].text=["向左侧翻","后空翻","向右侧翻"][j]
            badges[j].text=["A + X    /    R058","E    /    R044","D + X    /    R059"][j]
        else:
            headers[j].text=["普通跳","及时接翻","延后接翻"][j]
            badges[j].text="只按空格" if j==0 else "空格后 %.2f 秒按 Q"%(DELAYS[section][j]*RATE)
        for n in 18:a._drive(RATE,0,0,false)
        traces[j].clear()
        trails[j].clear_points()
        distance[j]=0.
    return true

func draw_path(section:int,j:int,a):
    var cam:Camera3D=cams[j]
    var look:=Vector3(-9.53,4.31,-10.)
    var offset:=Vector3(.0,.023,2.65)
    if section==BAR:
        look=Vector3(a.position.x,1.30,a.position.z-.16)
        offset=Vector3(2.61,.025,.0)
    if section==DASH:
        look=Vector3(0.,1.41,maxf(.81,a.position.z-2.35))
        offset=Vector3(2.61,.08,0.)
    if section==LATERAL:
        look=Vector3((j-1)*1.04,1.34,6.5+(.64 if j==1 else .0))
        if j==1:offset=Vector3(-2.15,.025,0.)
    if section==ALONG:
        look=Vector3(-6.,1.40,-7.55)
        offset=Vector3(0.,1.30,3.3)
    cam.size=[3.83,3.25,3.84,6.43,3.65,4.15][section]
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
    sample_only="--samples" in OS.get_cmdline_user_args()
    var chapter:=0
    for section in [DASH,RIM,EDGE,BAR,LATERAL,ALONG]:
        chapter+=1
        top.text=["白阶跳上绿顶","贴边再起跳","冲刺越栏","平地飞跃","侧翻与后翻","沿墙翻转"][section]
        number.text="跳跃对照     /     %02d"%chapter
        sub.text=["白龙娘    ·    165 cm      /      台面高差 68 cm","女性    ·    120 cm      /      贴近台沿后起跳","男性    ·    180 cm      /      跨过 80 cm 矮栏","白龙娘    ·    原身高      /      比较同速起跳的水平距离","白龙娘    ·    原身高      /      腾空距离相同，侧翻另有垫步和收步","白龙娘    ·    原身高      /      沿墙移动，保留起跳和落地节奏"][section]
        print("CHAPTER ",chapter," ",frame," ",top.text)
        if not prepare(section):
            push_error("Cannot prepare jump review")
            quit(1)
            return
        if section==ALONG:
            if not await compare_wall():
                push_error("Wall turn drifted, stopped or left the ground unsupported")
                quit(1)
                return
            continue
        if section==LATERAL:
            if not await compare_sides():
                push_error("Side flip and back flip did not agree")
                quit(1)
                return
            continue
        var starts:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO,Vector3.ZERO]
        var touch:=[-1,-1,-1]
        var launched:=[false,false,false]
        var turns:=[false,false,false]
        var refused:=[false,false,false]
        var inverted:=false
        var error:=0.
        var lead:int=LEADS[section]
        var end:=91 if section>=BAR else 76
        await physics_frame
        for i in range(-lead-14,end):
            var forward:bool=i>=-lead and (touch[0]<0 or i<=touch[0]+3)
            var run:bool=forward and section>=BAR
            var base:Vector3
            for j in 3:
                var a=views[j].get_node("Runner")
                if i==0:
                    starts[j]=a.position
                    traces[j].append(a.position)
                a._key=KEY_SPACE if i==0 else (KEY_Q if j and i==DELAYS[section][j] else 0)
                a._drive(RATE,0,-1 if forward else 0,run)
                if i>=0 and touch[j]<0:
                    traces[j].append(a.global_position)
                    if not a.is_on_floor():launched[j]=true
                    elif launched[j]:touch[j]=i
                    if j==0:base=a.position
                    elif j==2:error=maxf(error,base.distance_to(a.position))
                    else:error=maxf(error,absf(base.y-a.position.y))
                    distance[j]=(a.position-starts[j]).slide(Vector3.UP).length()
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
                labels[j].text="水平   %.2f m"%distance[j]
            var keys:="Shift + W" if section>=BAR else "W"
            inputs.text=keys+"    +    空格起跳" if i>=0 else ("按住    "+keys if forward else "从同一位置出发")
            if touch[0]>=0 and not forward:inputs.text="松开方向，落地收步"
            status.text="从按空格到落地，记录碰撞体底部" if touch[0]<0 else "及时接翻多飞 %.2f 米    /    三组同帧着地"%(distance[1]-distance[0])
            clock_label.text="按空格后   %.2f s"%(maxi(0,i)*RATE) if i>=0 else "准备起跳"
            line.size.x=1828.*(i+lead+15)/(end+lead+14)
            await output_frame(i)
        var result:bool=touch[0]>0 and touch[0]==touch[1] and touch[0]==touch[2] and error<.003
        if distance[1]-distance[0]<.06:result=false
        if section==DASH and absf(distance[1]-1.20*distance[0])>.003:result=false
        for game in views:
            var actor=game.get_node("Runner")
            if not actor.is_on_floor() or absf(actor.position.y-(0. if section>=BAR else 3.68))>.02:result=false
        print("JUMP_REVIEW ",section," touch=",touch," turns=",turns," refused=",refused," drift=",error," metres=",distance)
        if not result or not inverted or turns!=[false,true,false] or refused!=[false,false,true]:
            push_error("Unexpected trajectory or animation")
            quit(1)
            return
    print("FILM_OK frames=",frame)
    quit()

func output_frame(i:int):
    if sample_only:
        if i in [0,16,26,39,59,72]:await movie_shot()
        return
    for repeat in (3 if i>=0 else 1):await movie_shot()

func compare_sides() -> bool:
    var start:Vector3=views[0].get_node("Runner").position
    var peak:=[0.,0.,0.]
    var span:=[0.,0.,0.]
    var lift:=[0,0,0]
    var done:=[false,false,false]
    await physics_frame
    for i in range(-16,104):
        for j in 3:
            var a=views[j].get_node("Runner")
            a._key=(KEY_E if j==1 else KEY_X) if i==0 else 0
            a._drive(RATE,j-1 if i==0 else 0,0,false)
            var pose:Vector3=a.position-start
            var state:="站定"
            if i>=0 and not done[j]:
                traces[j].append(a.position)
                distance[j]=pose.slide(Vector3.UP).length()
                peak[j]=maxf(peak[j],pose.y)
                if pose.y>.002 and not lift[j]:lift[j]=roundi((i+1)*RATE*1000.)
                var f=a._flight
                if f:
                    if j!=1 and not f.matched():return false
                    span[j]=f.sample(f.push).distance_to(f.sample(f.touch))
                    state="腾空" if a._elapsed>f.push else "蹬地"
                    if a._elapsed>=f.touch:state="收步"
                else:
                    if span[j]==0. or not a.is_on_floor():return false
                    done[j]=true
            draw_path(LATERAL,j,a)
            notes[j].text="最高   %.2f m"%peak[j] if done[j] else state
            labels[j].text="水平   %.2f m"%distance[j]
        inputs.text="同一帧按键，比较离地时间"
        if lift.min()>0:inputs.text="侧翻 %d 毫秒离地    ·    后翻 %d 毫秒离地"%[lift[0],lift[1]]
        status.text="轨迹线记录碰撞体底部" if i<0 else "三组从离地到触地均移动 %.2f 米"%span[1]
        clock_label.text="按键后   %.2f s"%((i+1)*RATE) if i>=0 else "准备起跳"
        line.size.x=1828.*(i+17)/120.
        await output_frame(i)
    print("SIDE_REVIEW ",span," ",peak," ",distance," lift_ms=",lift)
    for j in [0,2]:
        if absf(span[j]-span[1])>.003 or absf(peak[j]-peak[1])>.003 or distance[j]<=span[j]:return false
    return done.all(func(value):return value)

func compare_wall() -> bool:
    var starts:Array[Vector3]=[]
    for game in views:starts.append(game.get_node("Runner").position)
    var drift:=0.
    await physics_frame
    for i in range(-16,104):
        for j in 3:
            var a=views[j].get_node("Runner")
            a._key=(KEY_E if j==2 else KEY_Q) if i==0 else 0
            a._drive(RATE,0,0,false)
            if i==0 and (not a._flight or a._flight.terrain.glance_heading.is_zero_approx()):return false
            if i>=0:
                traces[j].append(a.position)
                var delta:Vector3=a.position-starts[j]
                drift=maxf(drift,absf(delta.z))
                distance[j]=absf(delta.x)
            if a._carry_fall:return false
            if i==103 and (not a.is_on_floor() or a._action!=&"" or distance[j]<(1.1 if j==2 else 2.4)):return false
            draw_path(ALONG,j,a)
            notes[j].text="距墙   %.2f m"%(a.position.z+8.30)
            labels[j].text="沿墙   %.2f m"%distance[j]
        inputs.text="两次前翻，一次后翻"
        status.text="距墙按碰撞体中心计算"
        clock_label.text="按键后   %.2f s"%((i+1)*RATE) if i>=0 else "准备起跳"
        line.size.x=1828.*(i+17)/120.
        await output_frame(i)
    print("WALL_REVIEW ",distance," drift=",drift)
    return drift<.003
