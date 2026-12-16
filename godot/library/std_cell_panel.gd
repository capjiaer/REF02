extends RefCounted
## Draft-only view. The same rule book is used in preview and live control.
const Rules=preload("res://library/std_cells.gd")
var book:=Rules.new()
var column:=0
var row:=0
var units:Array
var actions:Array

func _init():
    units=book.units.keys()
    actions=book.actions.keys()
    row=maxi(0,units.find("takeoff"))
    column=maxi(0,actions.find("frontflip"))

func family() -> String:
    return book.actions[actions[column]].preview

func click(event:Array) -> void:
    match event[0]:
        "cell_focus":
            row=event[1]
            column=event[2]
        "cell_use":
            row=event[1]
            column=event[2]
            var key:String=units[row]
            var target:String=actions[column]
            if book.enabled(key):book.set_enabled(key,target,not book.enabled(key,target))
        "cell_master":
            row=event[1]
            var key:String=units[row]
            book.set_enabled(key,"",not book.enabled(key))

func input(code:int) -> bool:
    match code:
        KEY_UP,KEY_DOWN:row=posmod(row+(-1 if code==KEY_UP else 1),units.size())
        KEY_LEFT,KEY_RIGHT:column=posmod(column+(-1 if code==KEY_LEFT else 1),actions.size())
        KEY_E:click(["cell_use",row,column])
        KEY_G:click(["cell_master",row])
        _:return false
    return true

func paint(menu) -> void:
    var selected:String=actions[column]
    var current:String=units[row]
    menu._text(45,159,"标准单元",15,menu.SOFT,true)
    menu._text(166,159,"总开关",15,menu.SOFT,true,80,true)
    for j in actions.size():
        var action:String=actions[j]
        menu._button(Rect2(267+108*j,133,99,38),book.actions[action].title,["cell_focus",row,j],j==column)
    for i in units.size():
        var key:String=units[i]
        var y:=179.+49.*i
        if i==row:
            menu._box(Rect2(28,y,786,47),Color("1b344b"))
            menu._box(Rect2(28,y+7,4,32),menu.LIME,2)
        menu._text(45,y+30,book.title(key),17,menu.WHITE,i==row)
        menu.points.append([Rect2(33,y,121,46),["cell_focus",i,column]])
        var on:=book.enabled(key)
        menu._button(Rect2(166,y+5,80,37),"开" if on else "关",["cell_master",i],on,menu.MINT)
        for j in actions.size():
            var action:String=actions[j]
            var area:=Rect2(267+108*j,y+5,99,37)
            if i==row and j==column:menu._box(area.grow(3),menu.WHITE,9)
            if not book.available(key,action):
                menu._box(area,menu.INK,7)
                menu._text(area.position.x,y+29,"—",17,menu.SOFT,false,area.size.x,true)
                menu.points.append([area,["cell_focus",i,j]])
            elif not on:
                menu._box(area,menu.PANEL,7)
                menu._text(area.position.x,y+29,"停用",15,menu.SOFT,false,area.size.x,true)
                menu.points.append([area,["cell_focus",i,j]])
            else:
                var enabled:=book.enabled(key,action)
                menu._button(area,"启用" if enabled else "关闭",["cell_use",i,j],enabled,menu.LIME)
    var names:=PackedStringArray()
    for key in book.actions[selected].chain:names.append(book.title(key))
    var why:=book.refusal(selected)
    if selected=="run" and why!="":why+="，改用步行"
    var state:="允许" if book.enabled(current,selected) else "此用途已关闭"
    if not book.available(current,selected):state="不适用"
    elif not book.enabled(current):state="总开关已关"
    menu._box(Rect2(30,536,776,128),menu.PANEL)
    menu._text(47,568,book.title(current)+"   /   "+book.actions[selected].title+"     "+state,18,menu.WHITE,true)
    menu._text(47,605,"  →  ".join(names) if why=="" else why,18,menu.MINT if why=="" else Color("ffb981"),true,745)
    menu._text(47,641,"方向键选格     E 切换用途     G 切换总开关     — 不适用     点列名预览",15,menu.SOFT)

func overlay(menu) -> void:
    var player:AnimationPlayer=menu.preview.runner._anim
    if player.current_animation.is_empty():return
    var part:=book.at(player.current_animation,player.current_animation_position)
    var note:=""
    if not part.is_empty() and part.cell!="whole":
        note="%s   ·   %d–%d 帧"%[book.title(part.cell),part.first,part.limit-1]
    if menu.preview.runner._obstruction!="":note=menu.preview.runner._obstruction
    if not note.is_empty():
        menu._box(Rect2(867,523,440,39),menu.INK,7)
        menu._text(871,549,note,17,menu.WHITE,true,432,true)
