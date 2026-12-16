extends "height_compare.gd"
## Three independent instances of the playable courtyard on a fixed scale.
const TAGS:=["步行","潜行","匍匐"]
const KEYS:=["W","C  +  W","Z  +  W"]
const TINT:=[Color("9ed9f6"),LIME,Color("ffc08a")]
const X0:=381
const WIDTH:=1487
const HP:=245
const BASE_Y:=186
const LENS:=2.27
const PX:=HP/LENS
const START:=X0+WIDTH*.5-5.*PX
const SECS:=6.
const COUNT:=360
var origin:=[]
var dist:=[]
var values:=[]
var ticks:=[]
var tags:=[]
var markers:=[]
const LEGENDS:=["ref_002","ref_023","ref_028"]

func make():
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    root.size=Vector2i(1920,1080)
    normal.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    bold.font_names=normal.font_names
    bold.font_weight=720
    bar(0,0,1920,1080,BG)
    bar(52,38,7,84,LIME)
    note("REF02     /     公司庭院     /     同步实测",80,28,658,39,22,LIME,true)
    note("步行、潜行与匍匐",77,63,506,71,48,TEXT,true)
    note("白龙娘    ·    原身高    ·    实时侧视",562,76,721,55,26,SUBTLE)
    clock_label=note("",1311,33,555,82,50,TEXT,true,2)
    note("向前移动",77,141,298,37,21,SUBTLE)
    for i in 11:
        note("%d m"%i,roundi(START+PX*i)-42,140,84,36,20,SUBTLE,false,1)
    for j in 3:
        var y:=BASE_Y+267*j
        bar(52,y,X0-52,HP,Color("1d3046"))
        bar(52,y,6,HP,TINT[j])
        note(TAGS[j],81,y+11,168,60,37,TEXT,true)
        tags.append(note("",211,y+15,137,55,30,TINT[j],true,2))
        note("%s    /    R%03d"%[KEYS[j],[2,23,28][j]],83,y+72,277,38,22,SUBTLE)
        bar(81,y+122,267,1,Color("3e536b"))
        values.append(note("",80,y+132,279,57,32,TEXT,true))
        dist.append(note("",82,y+185,277,48,26,TINT[j]))
        create_view(Rect2i(X0,y,WIDTH,HP))
        for k in 21:
            var x:=roundi(START+PX*k*.5)
            bar(x,y,2,12 if k%2==0 else 7,Color("90b2c6"))
        bar(START,y+HP-4,PX*10.,4,Color("435a6e"))
        ticks.append(bar(START,y+HP-4,1,4,TINT[j]))
        markers.append(bar(START,y+HP-13,5,13,TINT[j]))
    note("三组进入稳定速度后同时计时，刻度显示角色控制器的前进距离。",52,991,1400,48,24,SUBTLE)
    note("原速播放    /    60 Hz",1368,991,500,48,24,TEXT,true,2)

func start_lane(j:int):
    var g=views[j]
    var a=g.get_node("Runner")
    for m in g.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
    a.choices.company()
    a.footwork.enabled=false
    a.reset_player(1)
    for i in 15:a._drive(RATE,0,0,false)
    a._key=[0,KEY_C,KEY_Z][j]
    for i in 97:a._drive(RATE,0,0,false)
    for i in 38:a._drive(RATE,0,-1,false)
    origin.append(a.position.z)
    var court=g.get_node("Arena/REF02")
    var z:float=origin[j]
    # Visual measuring marks, no new bodies, triggers or collisions.
    court._box(Vector3(-1.38,2.22,z-5.),Vector3(.03,4.55,16.),Color("284250"))
    for i in range(-2,13):
        var mark:Color=Color("385460") if i%5 else Color("4c6b75")
        court._box(Vector3(-1.35,1.12,z-i),Vector3(.02,2.24,.012),mark)
        court._box(Vector3(0.,.003,z-i),Vector3(2.66,.004,.018),Color("79959a"))
    var cam:Camera3D=cams[j]
    cam.size=LENS
    var target:=Vector3(0.,.86,z-5.)
    cam.position=target+Vector3(2.17,.23,0.)
    cam.look_at(target)
    var rate:float=a.speed_mps
    values[j].text="%.3f  m/s"%rate
    tags[j].text="%d%%"%roundi(100.*rate/views[0].get_node("Runner").speed_mps)
    print("LANE ",j," ",a._anim.current_animation," ",rate," animation=",a._anim.speed_scale)

func main():
    make()
    await physics_frame
    await physics_frame
    for j in 3:start_lane(j)
    await physics_frame
    print("CHAPTER 1 0 步行、潜行与匍匐")
    for i in range(COUNT+1):
        for j in 3:
            var a=views[j].get_node("Runner")
            if i:a._drive(RATE,0,-1,false)
            var metres:float=origin[j]-a.position.z
            if a._anim.current_animation!=LEGENDS[j] or absf(metres-i*RATE*[1.65,1.32,1.155][j])>.001:
                push_error("Unexpected pace %d / %d / %.5f / %s"%[j,i,metres,a._anim.current_animation])
                quit(1)
                return
            dist[j].text="前进   %.2f m"%metres
            ticks[j].size.x=PX*metres
            markers[j].position.x=START+PX*metres-2.5
        clock_label.text="%.2f    /    %.2f s"%[i*RATE,SECS]
        for k in (28 if i==0 else (67 if i==COUNT else 1)):await movie_shot()
    print("FILM_OK frames=",frame)
    quit()
