extends "height_compare.gd"
## One copy of the game, two cameras and the same contact readings as F1.
const SHOTS:=[
    [3, "横切山腰", "3    /    W", "看左右脚如何适应不同高度", 132],
    [4, "斜穿浅沟", "4    /    C  →  W", "先半蹲，随后向前穿过浅沟", 132],
    [25, "贴墙侧翻", "Shift + 4    /    D + X", "右侧有墙，翻完回到起点", 106],
    [21, "斜对内角", "Shift + 7    /    空格 → Q", "迎着两面墙，在坡上起跳接前翻", 90],
    [2, "下坡侧翻", "2    /    A + X", "在开阔坡面向左翻，观察落脚", 106],
    [32, "台沿收脚", "Shift + ]    /    W", "右脚落回台面，再沿边缘向前走", 114],
    [28, "背角滑铲", "Shift + 0    /    N", "背对两面墙，沿原方向滑出内角", 96]
]
const NEAR_WALL:=2
const CORNER:=3
const RIM:=5
const SLIDE:=6
const X2:=1206
const ALT:=Color("ffb479")
var course
var actor
var home:Vector3
var readouts:=[]
var travel:Label
var position_label:Label
var detail:Label

func make():
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    root.size=Vector2i(1920,1080)
    normal.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    bold.font_names=normal.font_names
    bold.font_weight=720
    bar(0,0,1920,1080,BG)
    bar(46,35,7,86,LIME)
    number=note("",74,27,802,37,23,LIME,true)
    top=note("",71,58,364,72,52,TEXT,true)
    sub=note("",354,69,750,58,30,SUBTLE)
    inputs=note("",1180,32,692,58,33,TEXT,true,2)
    clock_label=note("",1160,91,712,41,22,SUBTLE,false,2)
    create_view(Rect2i(46,158,1142,696))
    actor=views[0].get_node("Runner")
    course=actor.mountain
    for m in views[0].body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
    var v:=SubViewport.new()
    v.size=Vector2i(668,696)
    v.msaa_3d=Viewport.MSAA_4X
    v.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    v.world_3d=cams[0].get_viewport().find_world_3d()
    root.add_child(v)
    var camera:=Camera3D.new()
    camera.near=.03
    v.add_child(camera)
    camera.make_current()
    cams.append(camera)
    var texture:=TextureRect.new()
    texture.position=Vector2(X2,158)
    texture.size=v.size
    texture.texture=v.get_texture()
    root.add_child(texture)
    for cam in cams:
        cam.projection=Camera3D.PROJECTION_PERSPECTIVE
        cam.fov=39.
    bar(46,854,1828,5,Color("38536a"))
    line=bar(46,854,1,5,LIME)
    position_label=note("",47,890,800,55,36,TEXT,true)
    travel=note("",47,955,944,55,27,SUBTLE)
    detail=note("",X2,881,668,44,23,SUBTLE)
    for j in 2:
        readouts.append(note("",X2+j*342,934,337,72,35,TEXT,true))

func place(cam:Camera3D,at:Vector3,angle:float,range_m:float,elevation:float):
    var eye:=at+Vector3.BACK.rotated(Vector3.UP,angle)*range_m
    eye.y=maxf(at.y+elevation,course.level(eye.x,eye.z)+.22)
    cam.global_position=eye
    cam.look_at(at)

func watch(section:int,i:int):
    var p:Vector3=actor.global_position
    var walk:=section<NEAR_WALL
    var phase:=clampf((i+19.)/(18.+SHOTS[section][4]),0.,1.)
    var floor_y:float=course.shelf_top if section==RIM else course.level(p.x,p.z)
    var at:=Vector3(p.x,floor_y,p.z)
    var yaw:float=actor._yaw
    if section==RIM:
        var rim:=Vector3(at.x,floor_y,-17.80)
        place(cams[0],rim+Vector3.UP*.87,1.08,3.62,1.21)
        place(cams[1],rim+Vector3(0.,.26,-.12),.50,1.50,.38)
    elif section==SLIDE:
        var focus:=at+Vector3.UP*.82
        place(cams[0],focus,yaw+2.44,4.12,1.22)
        place(cams[1],focus,yaw-2.52,3.32,.32)
    elif walk:
        place(cams[0],at+Vector3.UP*(.88 if section==0 else .67),yaw+1.32,3.68,1.0)
        place(cams[1],at+Vector3.UP*.35,yaw-1.24,1.98,.41)
    else:
        var focus:=home.lerp(at,.65)
        var rotation:=yaw+(-.22 if section==NEAR_WALL else .0)
        place(cams[0],focus+Vector3.UP*1.12,rotation,4.58,1.17)
        var angle:float=yaw+[-1.,-1.,-1.17,.56,.5][section]
        place(cams[1],at+Vector3.UP*(.77+.55*maxf(0.,p.y-floor_y)),angle,3.86,.59)
    position_label.text=actor.action_label
    travel.text="水平位移   %.2f m       地面高差   %+.2f m"%[(p-home).slide(Vector3.UP).length(),floor_y-course.level(home.x,home.z)]
    detail.text="脚底间隙     /     绿色为支撑脚，白色为非支撑脚"
    var gait=actor.footing
    if section==RIM:
        travel.text="控制器水平位移   %.2f m       台面高度   %.2f m"%[(p-home).slide(Vector3.UP).length(),floor_y]
        if gait.rim.active:position_label.text=gait.rim.mode
    if section==SLIDE:detail.text="脚底间隙     /     滑铲时允许抬脚"
    elif gait.contact==Vector2.ZERO:detail.text="脚底间隙     /     腾空及抬脚阶段允许离地"
    for j in 2:
        var mm:float=gait.gap[j]*1000.
        var side:="左" if j==0 else "右"
        var stance:bool=gait.contact[j]>.75
        var tint:=LIME if stance else TEXT
        if not is_finite(mm):
            readouts[j].text=side+"    —"
        else:
            if mm< -3. or (stance and mm>24.):tint=ALT
            readouts[j].text="%s   %.1f mm"%[side,mm]
        readouts[j].add_theme_color_override("font_color",tint)
    line.size.x=1828.*phase
    clock_label.text="60 Hz    /    %s    /    %.2f s"%["原速" if walk else "半速",maxf((i+18 if section==RIM else i)*RATE,0.)]

func main():
    make()
    if not course:
        push_error("Run tools/motion.ps1 mountain-film")
        quit(1)
        return
    await physics_frame
    await physics_frame
    for section in SHOTS.size():
        var spec:Array=SHOTS[section]
        print("CHAPTER ",section+1," ",frame," ",spec[1])
        number.text="REF02    /    山地训练场      %02d  /  %02d"%[section+1,SHOTS.size()]
        top.text=spec[1]
        sub.text=spec[3]
        inputs.text=spec[2]
        actor.reset_player(spec[0])
        # The main player camera is behind a wall at this spawn. The
        # review cameras are on the open side of the corner.
        if section==SLIDE:actor._restore_panels()
        actor.footwork.enabled=section!=RIM
        if section!=RIM:
            for j in 18:actor._drive(RATE,0,0,false)
        if section==1:
            actor._key=KEY_C
            for j in 80:actor._drive(RATE,0,0,false)
        home=actor.global_position
        var inverted:=false
        var sk:Skeleton3D=actor._anim.get_parent()
        var stop_at:int=spec[4]
        await physics_frame
        for i in range(-18,stop_at):
            var walking:bool=section<NEAR_WALL and i>=0 and i<stop_at-18
            var move:=0
            if section==RIM:walking=i>=32 and i<=71
            if i==0 and section==SLIDE:actor._key=KEY_N
            if i==0 and section>=NEAR_WALL and section<RIM:
                actor._key=KEY_SPACE if section==CORNER else KEY_X
                if section!=CORNER:move=1 if section==NEAR_WALL else -1
            if i==8 and section==CORNER:actor._key=KEY_Q
            actor._drive(RATE,move,-1 if walking else 0,false)
            inverted=inverted or sk.get_bone_global_pose(sk.find_bone("head")).origin.y<sk.get_bone_global_pose(sk.find_bone("pelvis")).origin.y-.09
            if section==RIM and i==20 and (actor.footing.contact!=Vector2.ONE or actor.footing.gap.length()>.017):
                push_error("台沿双脚未站稳")
                quit(1)
                return
            watch(section,i)
            for k in (1 if section<NEAR_WALL else 2):await movie_shot()
        var span:float=(actor.global_position-home).slide(Vector3.UP).length()
        print("HILL_SHOT ",spec[1]," shift=",span," inverted=",inverted)
        var failed:bool=section in [NEAR_WALL,CORNER,4] and not inverted
        if section==RIM:failed=span<.9 or absf(actor.position.y-home.y)>.05
        elif section==SLIDE:failed=span<3.4
        elif section==NEAR_WALL:failed=failed or span>.035
        elif section!=CORNER:failed=failed or span<1.6
        if not actor.is_on_floor() or failed:
            push_error("未完成 "+str(spec[1]))
            quit(1)
            return
    print("FILM_OK frames=",frame)
    quit()
