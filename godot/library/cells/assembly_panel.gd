extends RefCounted
## Only the draft book is edited. Changes reach a running player on Apply.
const Parts=preload("res://library/cells/part_library.gd")
const FAMILIES:=["frontflip","jump"]
const KEYS:={"frontflip":"Q","jump":"空格"}
const ROWS:=6
var book
var section:=0
var focus:=1
var kind:=0
var cursor:=0
var solo:=false

func action() -> String:
    return FAMILIES[mini(section,1)]

func family() -> String:
    return book.actions[action()].preview

func browse() -> bool:
    return section==2

func roles() -> Array:
    return book.actions[action()].chain

func items() -> Array:
    return book.library.by_type[book.units.keys()[kind]]

func selected(draft:Dictionary) -> Dictionary:
    if browse():return book.library.parts[items()[cursor]]
    return for_role(draft,roles()[focus])

# Standing preview and its labels must use the same take. A later row
# may be a mirrored run-up, even when it has the same option name.
func for_role(draft:Dictionary,role:String) -> Dictionary:
    var group:Dictionary=book.library.groups[action()]
    var choice:String=book.sources.get(action()+"/"+role,draft[family()])
    for row in group.matches:
        if row.has(choice):
            var part:=Parts.source(book,row[choice],role)
            if not part.is_empty():return part
    if action()=="frontflip" and choice=="local":return Parts.source(book,&"frontflip",role)
    return {}

func choose(which:int):
    section=which
    solo=browse()

func _switch(slot:int,option:String):
    focus=slot
    book.set_source(action(),roles()[slot],option)

func click(cmd:Array):
    match cmd[0]:
        "part_tab":choose(cmd[1])
        "part_source":_switch(cmd[1],cmd[2])
        "part_focus":
            focus=cmd[1]
            solo=true
        "part_type":
            kind=cmd[1]
            cursor=0
        "part_view":solo=cmd[1]
        "part_browse":cursor=cmd[1]
        "part_restore":
            for role in roles():book.set_source(action(),role,"")

func key(code:int) -> bool:
    if code==KEY_B:
        choose((section+1)%3)
    elif code==KEY_V:
        if not browse():solo=not solo
    elif code in [KEY_UP,KEY_DOWN]:
        var change:=1 if code==KEY_DOWN else -1
        if browse():cursor=posmod(cursor+change,items().size())
        else:focus=posmod(focus+change,roles().size())
    elif code in [KEY_LEFT,KEY_RIGHT]:
        var change:=1 if code==KEY_RIGHT else -1
        if browse():
            kind=posmod(kind+change,book.units.size())
            cursor=0
        else:
            var options:=[""]+Array(book.library.groups[action()].options.keys())
            var value:String=book.sources.get(action()+"/"+roles()[focus],"")
            _switch(focus,options[posmod(options.find(value)+change,options.size())])
    else:return false
    return true

func signature(draft:Dictionary) -> Array:
    return [section,focus,kind,cursor,solo,draft.duplicate(),book.disabled.duplicate(),book.sources.duplicate()]

func sync(preview,draft:Dictionary):
    var part:=selected(draft)
    if solo and not part.is_empty():preview.isolate(part)
    else:preview.select(family(),draft,0)

func paint(menu):
    var names:=["前翻装配","原地跳装配","片库  ·  %d 段"%book.library.parts.size()]
    for i in names.size():
        menu._button(Rect2(32+i*194,142,183,42),names[i],["part_tab",i],section==i)
    menu._text(646,169,"B  切换分组",15,menu.SOFT)
    if browse():_catalog(menu)
    else:_editor(menu)

func _editor(menu):
    var group:Dictionary=book.library.groups[action()]
    var opts:=[""]+Array(group.options.keys())
    var base:String=menu.draft[family()]
    menu._text(44,220,KEYS[action()]+"   /   各阶段片源",18,menu.WHITE,true)
    menu._button(Rect2(641,195,162,36),"恢复跟随搭配",["part_restore"],false)
    for i in roles().size():
        var unit:String=roles()[i]
        var pick:String=book.sources.get(action()+"/"+unit,"")
        var y:=244.+70.*i
        if i==focus:menu._box(Rect2(30,y-5,779,64),Color("1b344b"))
        menu._button(Rect2(42,y+4,155,44),book.title(unit),["part_focus",i],i==focus,menu.LIME)
        for j in opts.size():
            var opt:String=opts[j]
            var title:String="跟随搭配" if j==0 else group.options[opt]
            menu._button(Rect2(215+196*j,y+4,188,44),title,["part_source",i,opt],pick==opt)
    var part:=selected(menu.draft)
    var why:String=book.refusal(action())
    if why.is_empty() and not group.options.has(base):why="跑酷时序不同，保留整段。可在第 2 页选团身或剪式。"
    var trial:Dictionary=menu.preview.runner.assembly.decision
    if why.is_empty() and trial.has("fallback"):why=trial.fallback+"，保留原搭配"
    menu._box(Rect2(31,457,777,151),menu.PANEL)
    if not part.is_empty():
        menu._text(46,487,"%s   %s    ·    %d–%d 帧"%[part.code,part.title,part.first,part.limit-1],17,menu.WHITE,true,742)
        menu._text(46,517,part.source+"    /    "+_ports(part),15,menu.SOFT,false,735)
    var keys:=PackedStringArray()
    for role in roles():
        keys.append(book.title(role)+" "+for_role(menu.draft,role).get("code",""))
    menu._text(46,550,"   →   ".join(keys) if why=="" else why,16,menu.MINT if why=="" else Color("ffb981"),true,735)
    menu._text(46,584,"站定起动时，起跳片决定轨迹和节奏。助跑、支撑或净空不足时沿用原动作。",15,menu.SOFT,false,740)
    menu._text(42,642,"↑ ↓  选阶段    ← →  换片    V  单段或组合    第 4 页的用途开关继续生效",15,menu.SOFT,false,770)

func _ports(part:Dictionary) -> String:
    var names:={"air":"空中","ground":"地面"}
    return names[part["in"].state]+" → "+names[part.out.state]

func _catalog(menu):
    var list:=items()
    for i in book.units.size():
        var k:String=book.units.keys()[i]
        var title:String=book.title(k)+"   "+str(book.library.by_type[k].size())
        menu._button(Rect2(33,203+53*i,182,45),title,["part_type",i],i==kind)
    var begin:=int(cursor/ROWS)*ROWS
    for j in mini(ROWS,list.size()-begin):
        var item:Dictionary=book.library.parts[list[begin+j]]
        var y:=203.+j*53.
        menu._button(Rect2(232,y,97,45),item.code,["part_browse",begin+j],cursor==begin+j)
        menu.points.append([Rect2(335,y,470,45),["part_browse",begin+j]])
        menu._text(342,y+29,item.title,16,menu.MINT if cursor==begin+j else menu.WHITE,false,335)
        menu._text(690,y+29,"%d–%d 帧"%[item.first,item.limit-1],14,menu.SOFT,false,120,true)
    menu._button(Rect2(232,525,106,42),"上页",["part_browse",maxi(0,begin-ROWS)],false)
    menu._text(365,552,"第 %d / %d 段"%( [cursor+1,list.size()] ),16,menu.WHITE,true,283,true)
    menu._button(Rect2(694,525,106,42),"下页",["part_browse",mini(list.size()-1,begin+ROWS)],false)
    var item:Dictionary=book.library.parts[list[cursor]]
    menu._text(43,606,item.source+"   ·   "+_ports(item),16,menu.MINT,true,752)
    menu._text(43,638,"← →  换单元    ↑ ↓  换片源    仅预览所选区间，不修改搭配",15,menu.SOFT)

func overlay(menu):
    var pr=menu.preview
    var s:Dictionary=pr.runner.assembly.current
    var part:Dictionary=pr.isolated
    var caption:=""
    if not part.is_empty():
        caption="%s    %s    %d–%d 帧"%[part.code,book.title(part.cell),part.first,part.limit-1]
    elif not s.is_empty():
        caption="姿势  %s   ·   %s   %.1f 帧"%[s.id.get_slice("/",0),book.title(s.cell),s.source_frame]
    elif not pr.runner.assembly.decision.is_empty():
        var live:Dictionary=pr.runner.assembly.decision
        if live.has("fallback"):caption="沿用原动作   ·   "+live.fallback
        elif not pr.runner._anim.current_animation.is_empty():
            var cell:Dictionary=book.at(pr.runner._anim.current_animation,pr.runner._anim.current_animation_position)
            if not cell.is_empty():caption=book.title(cell.cell)
    if not caption.is_empty():
        menu._box(Rect2(867,523,440,39),menu.INK,7)
        menu._text(871,549,caption,17,menu.WHITE,true,432,true)
