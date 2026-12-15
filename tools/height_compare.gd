extends SceneTree
## Motion.ps1 heights. Five isolated physics worlds use the same controller
## tick, lens and commands. The camera and fill light are only for review.

enum { WALL, CATCH, FLIP, STEP, ROOF }
const HEAD:=["贴墙起跳","空中抓墙","助跑前翻","跨上台阶","绿色通道"]
const SUB:=[
    "白龙娘    ·    3 号蓝墙   /   贴墙后按住方向起跳",
    "男性    ·    3 号蓝墙   /   跳起后抓墙，接着向上攀爬",
    "女性    ·    1 号直道   /   团身前翻，续跑后松开方向",
    "白龙娘    ·    F10   /   同一级 60 厘米台阶，观察支撑方式",
    "女性    ·    通道外侧（[ 键）   /   起跳后抓沿登顶"]
const BODIES:=[0,2,1,0,1]
const LANES:=[3,3,1,14,16]
const LENGTH:=[142,308,196,108,134]
const TRIGGER:=[40,52,46,12,12]
const RATE:=1./60.
const LEAD:=20
const HEIGHTS:=[1.2,1.35,1.5,1.65,1.8]
const BG:=Color("101e2e")
const TEXT:=Color("f1f6fc")
const SUBTLE:=Color("a4becf")
const LIME:=Color("bcf657")
var views:=[]
var labels:=[]
var cams:=[]
var gaps:=[]
var top:Label
var inputs:Label
var sub:Label
var line:ColorRect
var number:Label
var clock_label:Label
var normal:=SystemFont.new()
var bold:=SystemFont.new()
var out:=""
var frame:=0

func _initialize():
    Engine.physics_ticks_per_second=60
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or "--office" not in args or not DirAccess.dir_exists_absolute(args[0]):
        push_error("Run tools/motion.ps1 heights")
        quit(1)
        return
    out=args[0]
    main.call_deferred()

func bar(x:float,y:float,w:float,h:float,c:Color)->ColorRect:
    var b:=ColorRect.new()
    b.position=Vector2(x,y)
    b.size=Vector2(w,h)
    b.color=c
    b.mouse_filter=Control.MOUSE_FILTER_IGNORE
    root.add_child(b)
    return b

func note(text:String,x:int,y:int,w:int,h:int,pt:int,col:=TEXT,strong:=false,align:=0) -> Label:
    var b:=Label.new()
    b.text=text
    b.position=Vector2(x,y)
    b.size=Vector2(w,h)
    b.add_theme_font_override("font",bold if strong else normal)
    b.add_theme_font_size_override("font_size",pt)
    b.add_theme_color_override("font_color",col)
    b.horizontal_alignment=align
    b.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    b.mouse_filter=Control.MOUSE_FILTER_IGNORE
    root.add_child(b)
    return b

func make():
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    root.size=Vector2i(1920,1080)
    normal.font_names=PackedStringArray(["Microsoft YaHei","Noto Sans SC","Arial"])
    bold.font_names=normal.font_names
    bold.font_weight=730
    bar(0,0,1920,1080,BG)
    bar(44,38,7,84,LIME)
    number=note("",73,29,300,38,23,LIME,true)
    top=note("",72,65,265,66,49,TEXT,true)
    sub=note("",347,71,1010,60,29,SUBTLE)
    note("REF02     /     公司庭院",1445,34,430,46,28,TEXT,true,2)
    note("同步输入     ·     等比例侧视     ·     60 Hz",1295,82,580,42,23,SUBTLE,false,2)
    for j in HEIGHTS.size():
        var x:=44+369*j
        bar(x,162,356,767,Color("20344b"))
        note("%d"%roundi(HEIGHTS[j]*100.),x+18,169,100,57,36,TEXT,true)
        note("cm",x+96,179,62,43,23,SUBTLE)
        var v:=SubViewport.new()
        v.own_world_3d=true
        v.size=Vector2i(356,630)
        v.msaa_3d=Viewport.MSAA_4X
        v.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        root.add_child(v)
        var game=load("res://main.tscn").instantiate()
        v.add_child(game)
        game.get_node("HUD").visible=false
        var a=game.get_node("Runner")
        a.set_physics_process(false)
        a.set_process(false)
        # SceneTree groups span all viewports. Keep only this court.
        for b in a._panels.keys():
            if not game.is_ancestor_of(b):a._panels.erase(b)
        a.choices.company()
        a.footwork.enabled=true
        views.append(game)
        var camera:=Camera3D.new()
        camera.projection=Camera3D.PROJECTION_ORTHOGONAL
        camera.size=4.22
        camera.near=.03
        v.add_child(camera)
        camera.make_current()
        cams.append(camera)
        var key:=DirectionalLight3D.new()
        key.light_energy=1.38
        key.light_color=Color("fff7ea")
        key.light_cull_mask=1<<15
        v.add_child(key)
        key.look_at(Vector3(-1.,-1.,.53))
        var surface:=TextureRect.new()
        surface.position=Vector2(x,236)
        surface.size=Vector2(356,630)
        surface.texture=v.get_texture()
        root.add_child(surface)
        labels.append(note("",x+112,177,224,43,22,LIME,true,2))
        gaps.append(note("",x+16,869,325,57,24,TEXT,false,1))
    note("按键",44,956,95,66,26,SUBTLE)
    inputs=note("",152,951,1105,72,34,TEXT,true)
    clock_label=note("",1390,958,477,60,27,LIME,true,2)
    bar(44,1031,1832,5,Color("34485f"))
    line=bar(44,1031,1,5,LIME)

func movie_shot() -> void:
    await process_frame
    await RenderingServer.frame_post_draw
    var err:=root.get_texture().get_image().save_jpg(out.path_join("%05d.jpg"%frame),.97)
    if err!=OK:
        push_error("Cannot write frame %d"%frame)
        quit(1)
        return
    frame+=1

func prepare(section:int) -> bool:
    for j in views.size():
        var g=views[j]
        var a=g.get_node("Runner")
        if g.profile!=BODIES[section]:g.choose(BODIES[section])
        for m in g.body.find_children("*","MeshInstance3D",true,false):m.layers=1<<15
        a.choices.company()
        # Only change height in the open, then return to the same station.
        a.reset_player(1)
        for n in 18:a._drive(RATE,0,0,false)
        if not a.fit.set_at_rest(a,HEIGHTS[j]):return false
        a.reset_player(LANES[section])
        if section==FLIP:a.position.z=10.
        for n in 18:a._drive(RATE,0,0,false)
    return true

func follow(cam:Camera3D,section:int,p:Vector3):
    var look:=Vector3(p.x,1.71,p.z-.13)
    var offset:=Vector3(1.95,.135,.05)
    if section==CATCH:
        look.y+=maxf(0.,p.y-.71)
        look.z+=.15*smoothstep(2.28,3.65,p.y)
    elif section==FLIP:
        look.z=p.z-.095
    elif section in [STEP,ROOF]:
        look=Vector3(p.x+.16,2.04,p.z)
        offset=Vector3(.04,.18,2.08)
    cam.position=look+offset
    cam.look_at(look)

func commands(section:int,i:int) -> Dictionary:
    var t:int=i-TRIGGER[section]
    var intent:=i>=0 and section in [WALL,CATCH,FLIP]
    var run:=intent
    var button:=0
    var hint:=""
    match section:
        WALL, CATCH:
            if t==0:button=KEY_SPACE
            if t>=0 and t<22:hint="空格    起跳"
            if section==CATCH and t>=22:
                run=false
                intent=t>=80 and i<286
                if t==22:button=KEY_F
                if t<61:hint="F    抓墙"
        FLIP:
            if t==0:button=KEY_Q
            if t>=0 and t<42:hint="Q    前空翻"
            if t>91:
                run=false
                intent=false
        STEP:
            if t==0:button=KEY_F
            if t>=0 and t<48:hint="F    登阶"
        ROOF:
            if t==0:button=KEY_SPACE
            if t==17:button=KEY_F
            if t>=0 and t<17:hint="空格    起跳"
            if t>=17 and t<69:hint="F    攀上顶板"
    var keys:="Shift + W" if run else "W    上攀" if intent else ""
    if not hint.is_empty():keys+=("      +      " if intent else "")+hint
    if keys.is_empty():keys="站定" if i<0 or section in [STEP,ROOF] and t<0 else "松开方向"
    return {"button":button,"axis":-int(intent),"sprint":run,"keys":keys}

func sample(section:int,j:int,a,cmd:Dictionary,state:Dictionary):
    var p:Vector3=a.position
    follow(cams[j],section,p)
    var name:String=a._anim.current_animation
    state.peak=maxf(state.peak,p.y)
    state.clips[name]=true
    labels[j].text="高度  %.2f m"%maxf(p.y,0.)
    var text:=""
    match section:
        WALL:
            text="最高  %.2f m"%state.peak
        CATCH:
            if a.practice.active:state.started=true
            if a.surfaces.active:text="翻上墙顶"
            elif p.y>3.65:text="到达墙顶"
            elif a.practice.active:text="向上攀爬" if cmd.axis!=0 else "双手抓住"
            else:text="离地" if p.y>.02 else "地面"
        FLIP:
            labels[j].text="%.2f m/s"%a.speed_mps
            if a._action.begins_with("ref_043_flow"):state.started=true
            if state.started and name=="ref_010" and a.speed_mps>4. and a.is_on_floor():
                state.resumed=true
            if name=="ref_012":text="收步"
            elif name=="ref_001":text="待机"
            elif name=="ref_011":text="起跑"
            elif name.begins_with("ref_043"):text="团身前翻"
            else:text="落地续跑" if state.resumed else "冲刺"
        STEP:
            if "ref_062" in state.clips:text="迈上台阶"
            elif "ref_063" in state.clips:text="扶沿登台"
            else:text="准备登阶"
        ROOF:
            if a.surfaces.active:text="空中接入"
            elif a.is_on_floor() and p.y>1.39:text="到达顶板"
            else:text="离地" if p.y>.02 else "通道外侧"
    gaps[j].text=text

func completed(section:int,j:int,state:Dictionary) -> bool:
    var a=views[j].get_node("Runner")
    if not a.is_on_floor() or absf(a.fit.height-HEIGHTS[j])>.0001:return false
    var y:float=a.position.y
    match section:
        WALL:
            var expected:float=a.COURT_IMPULSE*a.COURT_IMPULSE*a.body_scale/(2.*a.COURT_GRAVITY)
            return absf(state.peak-expected)<.025 and absf(y)<.02
        CATCH:return state.started and absf(y-3.68)<.025
        FLIP:return state.started and state.resumed and not a.ref_links.last_exit.is_empty() and a.speed_mps<.04
        STEP:
            var expected:="ref_062" if .60<=.64*a.fit.ratio else "ref_063"
            return expected in state.clips and absf(y-1.2)<.025
        ROOF:return "ref_017" in state.clips and absf(y-1.42)<.025
    return false

func main():
    make()
    await physics_frame
    await physics_frame
    for section in HEAD.size():
        print("CHAPTER ",section+1," ",frame," ",HEAD[section])
        number.text="身高对照     /     %02d"%[section+1]
        top.text=HEAD[section]
        sub.text=SUB[section]
        if not prepare(section):
            push_error("Height blocked")
            quit(1)
            return
        var states:=[]
        for j in views.size():states.append({"peak":0.,"started":false,"resumed":false,"clips":{}})
        await physics_frame
        for i in range(-LEAD,LENGTH[section]):
            var cmd:=commands(section,i)
            for j in views.size():
                var a=views[j].get_node("Runner")
                a._key=cmd.button
                a._drive(RATE,0,cmd.axis,cmd.sprint)
                sample(section,j,a,cmd,states[j])
            inputs.text=cmd["keys"]
            clock_label.text="%.2f s    /    %.2f s"%[maxi(i+1,0)*RATE,LENGTH[section]*RATE]
            line.size.x=1832.*(i+LEAD+1)/(LENGTH[section]+LEAD)
            await movie_shot()
        for j in views.size():
            if not completed(section,j,states[j]):
                push_error("%s / %.0f cm 未完成 %s"%[HEAD[section],HEIGHTS[j]*100.,states[j]])
                quit(1)
                return
    print("FILM_OK frames=",frame)
    quit()
