extends "height_compare.gd"
## Independent controller instances at the same tick and lens. Show facts
## measured on each step. Refuse to publish if any requested pose is missing.
const Command=preload("../tests/terrain_input.gd")
const TINT:=[Color("9ad6fc"),LIME,Color("ffd19c")]
const TITLE:=["站定前翻","原地起跳","跳接前翻"]
const INTRO:=["同一个 Q，比较团身和剪式","同一次空格，比较离地时机","空中按 Q，保留本次起跳"]
const BODY:=["白龙娘","男灰模","女灰模"]
const PERSON:=[0,2,1]
const KIND:=[["公司团身","只换翻转","整套剪式"],["公司跳跃","只换腾空","整套动捕"],["普通跳","接前翻","接前翻再换落地"]]
const TAKES:=[
    [["R043","R043","R043"],["R043","R061","R043"],["R061","R061","R061"]],
    [["R017","R018","R019"],["R017","A051","R019"],["A050","A051","A052"]],
    [["R017","R018","R019"],["R017","R043","R019"],["R017","R043","A052"]]]
const SHOWN:=[
    ["起跳","向前翻转","落地"],
    ["起跳","腾空","落地"],
    ["起跳","向前翻转","落地"]]
const TICKS:=[88,116,84]
const LEFT:=46
const WIDTH:=596
const COLUMN_STEP:=616
var titles:=[]
var sources:=[]
var bars:=[]
var stage_text:=[]
var metric:=[]
var starts:=[]
var states:=[]
var tapes:=[]
var samples_only:=false
var note_right:Label

func make():
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    root.size=Vector2i(1920,1080)
    normal.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    bold.font_names=normal.font_names
    bold.font_weight=710
    bar(0,0,1920,1080,BG)
    bar(LEFT,41,7,84,LIME)
    number=note("",77,29,806,42,22,LIME,true)
    top=note("",74,61,267,75,48,TEXT,true)
    sub=note("",338,68,886,68,30,SUBTLE)
    note("REF02    /    子动作装配",1330,31,544,45,28,TEXT,true,2)
    note_right=note("",1220,80,654,45,23,SUBTLE,false,2)
    for j in 3:
        var x:int=LEFT+j*COLUMN_STEP
        bar(x,162,WIDTH,767,Color("1e3249"))
        bar(x,162,WIDTH,5,TINT[j])
        titles.append(note("",x+25,178,294,63,31,TEXT,true))
        metric.append(note("",x+288,179,WIDTH-310,62,24,TINT[j],true,2))
        create_view(Rect2i(x,248,WIDTH,555))
        var strips:=[]
        var heading:=[]
        var numbers:=[]
        for n in 3:
            var x0:=x+13+190*n
            strips.append(bar(x0,818,186,96,Color("253b52")))
            heading.append(note("",x0,822,186,39,21,SUBTLE,false,1))
            numbers.append(note("",x0,858,186,52,30,TEXT,true,1))
        bars.append(strips)
        stage_text.append(heading)
        sources.append(numbers)
    inputs=note("",LEFT,949,960,64,27,TEXT,true)
    clock_label=note("",1050,950,824,63,25,SUBTLE,false,2)
    bar(LEFT,1030,1828,5,Color("34485f"))
    line=bar(LEFT,1030,1,5,LIME)

func prepare(section:int) -> bool:
    number.text="0%d  /  03     ·     公司庭院     /     %s"%[section+1,BODY[section]]
    top.text=TITLE[section]
    sub.text=INTRO[section]
    note_right.text="原身高    ·    60 Hz    ·    1/3 速同步回放"
    starts.clear()
    states.clear()
    tapes.clear()
    for j in 3:
        var game=views[j]
        if game.profile!=PERSON[section] and not game.choose(PERSON[section]):return false
        var a=game.get_node("Runner")
        for m in game.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
        a.choices.company()
        var c=a.choices.cells
        if j==1 and section<2:
            if section==0:c.set_source("frontflip","turn_front","scissor")
            else:c.set_source("jump","flight","local")
        if j==2:
            if section==0:a.choices.set_one("front","scissor")
            elif section==1:a.choices.set_one("jump","local")
            else:c.set_source("jump","land","local")
        a.reset_player(1)
        for i in 18:a._drive(RATE,0,0,false)
        starts.append(a.global_position)
        states.append([])
        tapes.append(Command.new("front" if not section else ("air_q" if section==2 and j else "jump"),60))
        titles[j].text=KIND[section][j]
        for slot in 3:
            sources[j][slot].text=TAKES[section][j][slot]
            stage_text[j][slot].text=SHOWN[1 if j==0 and section==2 else section][slot]
        # Coloured marks are uncollidable drawing helpers behind the lane.
        if section==0:
            var court=game.get_node("Arena/REF02")
            var origin:Vector3=starts[j]
            court._box(origin+Vector3(-1.9,1.72,-1.2),Vector3(.03,5.4,17.),Color("253e51"))
            for row in range(-4,9):
                court._box(origin+Vector3(-1.866,1.7,-row),Vector3(.01,4.,.008),Color("334e60"))
                court._box(origin+Vector3(.0,.001,-row),Vector3(3.6,.002,.013),Color("6292a4"))
    return true

func record_pose(section:int,j:int,i:int) -> bool:
    var a=views[j].get_node("Runner")
    a._key=tapes[j]._press(a,i) if i>=0 else 0
    a._drive(RATE,0,0,false)
    var base:String=a._anim.current_animation
    var cell:Dictionary=a.choices.cells.at(base,a._anim.current_animation_position)
    var slot:=-1
    if not cell.is_empty() and cell.cell!="whole":
        var role:String=cell.cell
        slot=0 if role=="takeoff" else (2 if role=="land" else 1)
        var uid:String=a.choices.cells.library.per_clip[base][role]
        if not a.assembly.current.is_empty():uid=a.assembly.current.id
        var code:=uid.get_slice("/",0)
        if code!=TAKES[section][j][slot] or a.assembly.decision.has("fallback"):
            push_error("Unexpected source %d %d %d %s"%[section,j,i,uid])
            return false
        if states[j].is_empty() or states[j].back()[0]!=slot:states[j].append([slot,i,uid])
    for n in 3:
        var on:bool=n==slot
        bars[j][n].color=TINT[j] if on else Color("253b52")
        sources[j][n].add_theme_color_override("font_color",BG if on else TEXT)
        stage_text[j][n].add_theme_color_override("font_color",BG if on else SUBTLE)
    var p:Vector3=a.global_position-starts[j]
    metric[j].text="水平   %.2f m"%p.slide(Vector3.UP).length() if section!=1 else "升高   %.2f m"%maxf(0.,p.y)
    var cam:Camera3D=cams[j]
    var target:Vector3=a.global_position
    target.y=1.47 if section==1 else 1.32
    cam.size=3.55 if section==1 else 3.2
    cam.position=target+Vector3(2.83,.19,.59 if section!=1 else -1.14)
    cam.look_at(target)
    return true

func main():
    make()
    samples_only="--samples" in OS.get_cmdline_user_args()
    await physics_frame
    await physics_frame
    for section in 3:
        if not prepare(section):
            push_error("Unable to prepare comparison")
            quit(1)
            return
        await physics_frame
        print("CHAPTER ",section+1," ",frame," ",TITLE[section])
        for i in range(-12,TICKS[section]):
            for j in 3:
                if not record_pose(section,j,i):
                    quit(1)
                    return
            inputs.text=["Q    /    中间一栏仅替换第 14–51 帧的身体姿势","空格    /    左、中两栏的离地时刻和跳高保持一致",
                "空格 → Q    /    右栏触地时改用 A052 落地"][section]
            clock_label.text="亮色表示当前片段     ·     操作第 %d 帧"%i if i>=0 else "亮色表示当前片段     ·     等待输入"
            line.size.x=1828.*(i+13)/(TICKS[section]+12)
            if samples_only:
                if i in [-1,7,18,32,44,53,64,80]:await movie_shot()
            else:
                for repeat in 3:await movie_shot()
        for j in 3:
            var a=views[j].get_node("Runner")
            print("ASSEMBLED ",section," ",j," ",states[j])
            if not a.is_on_floor() or a._action!=&"" or states[j].size()!=3:
                push_error("Incomplete controller sequence")
                quit(1)
                return
    print("FILM_OK frames=",frame)
    quit()
