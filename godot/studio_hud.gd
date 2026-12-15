extends RefCounted
## Share the training court's fonts and window scaling. Coordinates refer to
## the actual camera, including during free rotation in the fitting view.
const LIME:=Color("bcf657")
const WHITE:=Color("f0f5fb")
const DIM:=Color("b6cada")
const INK:=Color("102137f4")
const WASH:=Color("273d56e0")
const TITLES:=["胸围","腰围","臀围"]

func paint(ui,s,w: float,h: float) -> void:
    if s.measuring and not s.portrait:
        _tapes(ui,s)
    if not ui.show_help:
        ui._plate(25,24,174,42,INK,7)
        ui._text(40,52,"H   显示   ·   M   返回",16,DIM)
        return
    ui._plate(28,26,304,84,INK)
    ui._plate(45,45,5,45,LIME,2)
    ui._text(66,61,"白模量体" if s.measuring else "动作检视",23,WHITE,true)
    if not s.measuring:
        ui._text(201,60,"%d 段"%s.names.size(),16,DIM,true)
    ui._text(66,90,ui.profile_label,16,DIM)
    ui._plate(w-260,26,232,49,INK)
    ui._text(w-242,57,"Y  动作" if s.measuring else "Y  量体",17,LIME,true)
    ui.panel.draw_line(Vector2(w-150,39),Vector2(w-150,62),Color("496383"),1.0)
    ui._text(w-135,57,"M  训练场",17,WHITE,true)
    if s.measuring:
        _sizes(ui,s,w,h)
    else:
        _clips(ui,s,h)
        _timeline(ui,s,w,h)

func _clips(ui,s,h: float) -> void:
    var searching:bool=s.finder.opened
    var group:String=s.records[s.selected].group
    var keys:Array=s.finder.results if searching else (s.company_list if s.company_only else s.entries[group])
    var y:=181. if searching else 124.
    var rows:=mini(keys.size(),clampi(floori((h-y-269.)/38.),2,9))
    var sel:int=s.finder.index if searching else keys.find(s.selected)
    var first:=clampi(sel-rows/2,0,keys.size()-rows)
    ui._plate(28,y,320,100+rows*38,INK)
    var title:String=("匹配 %d 项"%keys.size()) if searching else group
    if s.company_only and not searching:
        title="公司动作   %02d / %02d"%[sel+1,keys.size()]
    ui._text(46,y+35,title,19,WHITE,true)
    if searching:
        ui._text(220,y+34,"Esc  取消",15,DIM)
    else:
        ui._text(226,y+34,"/   搜动作",16,LIME,true)
    var x:=46.
    var width:float=286./s.groups.size()
    for k in s.groups:
        ui._plate(x,y+49,width-5.,3,LIME if k==group else Color("38506b"),1)
        x+=width
    y+=63
    for i in range(first,first+rows):
        var key:String=keys[i]
        var item:Dictionary=s.records[key]
        var on:=sel==i
        if on:
            ui._plate(39,y,298,35,WASH,5)
            ui._plate(39,y+7,3,22,LIME,1)
        var suffix:=" · 连播" if key.contains("jump") and key.ends_with("_start") else ""
        ui._text(50,y+24,item.get("code","%03d"%[i+1]),14,LIME if on else DIM)
        var label:String=item.title+suffix
        var point:=17
        while point>13 and ui._width(label,point,on)>219.:
            point-=1
        ui._text(113,y+24,label,point,LIME if on else WHITE,on)
        y+=38
    var tip:="← →  翻页     ↑ ↓  换动作" if s.company_only else "← →  换组     ↑ ↓  换动作"
    if searching:
        tip="↑ ↓  预览      Enter  选中" if rows else "没找到，试试中文名或 056"
    ui._text(47,y+20,tip,15,DIM)
    var w:float=ui.panel.size.x
    ui._plate(w-328,85,300,39,INK,7)
    ui._text(w-310,111,"F3  显示全部" if s.company_only else "F3  公司动作",16,LIME,true)
    if s.records[s.selected].has("compare"):
        ui._text(w-184,111,"Enter  对照版本",16,WHITE,true)
    else:
        ui._text(w-181,111,"/   中文或编号",16,DIM)
    if h>795:
        ui._text(35,h-194,"1 正    2 侧    3 背    4 头部",16,DIM)
        ui._text(35,h-169,"B 骨架     T 模特     K 保存",16,DIM)

func _timeline(ui,s,w: float,h: float) -> void:
    var data: Dictionary=s.records[s.selected]
    # Short cycles often have a foot plant directly below the clip title.
    # Reserve a separate label row even near either end of the timeline.
    var label_row:=0. if s.marks.is_empty() else 16.
    var y:=h-143.-label_row
    ui._plate(28,y,w-56,120.+label_row,INK)
    var state: String="暂停" if not s.playing else "慢放" if Engine.time_scale<.99 else "播放"
    ui._plate(48,y+14,65,31,LIME,5)
    ui._text(63,y+36,state,17,INK,true)
    var title: String=s.records[s.current].title
    ui._text(127,y+37,title,21,WHITE,true)
    var here:Dictionary=s.records[s.current]
    var detail:String=here.get("code","")+"    "+here.get("command",s.current)
    ui._text(148+ui._width(title,21,true),y+35,detail,16,LIME)
    var label: String="%03d / %03d 帧     %.2f / %.2f 秒"%[roundi(s.at*60.),roundi(s.duration*60.),s.at,s.duration]
    ui._text(w-51-ui._width(label,17),y+35,label,17,WHITE)
    var start:=51.
    var span:=w-102.
    var cy:=y+62.+label_row
    ui._plate(start,cy,span,4,Color("425a77"),2)
    var progress: float=s.at/s.duration*span
    if progress>1.0:
        ui._plate(start,cy,progress,4,LIME,2)
    var next_label:=start
    for mark in s.marks:
        var x: float=start+span*float(mark[1])/60./s.duration
        ui.panel.draw_line(Vector2(x,cy-4),Vector2(x,cy+10),WHITE,2.0)
        var width: float=ui._width(mark[0],14)
        var left:=clampf(x-width*.5,start,start+span-width)
        if left>=next_label:
            ui._text(left,cy-9,mark[0],14,LIME if roundi(s.at*60.)==mark[1] else DIM)
            next_label=left+width+5.
    ui.panel.draw_circle(Vector2(start+progress,cy+2),6.0,LIME,true,-1,true)
    ui._text(50,cy+36,data.source+"    ·    "+data.note,16,DIM)
    var note: String="空格  播放 / 暂停     ,  .  逐帧     Tab  慢放     Home  复位"
    if data.group in ["障碍","贴墙跑跳","攀附移动"]:
        note="U  障碍     "+note
    ui._text(w-49-ui._width(note,16),cy+36,note,16,WHITE)

func _tapes(ui,s) -> void:
    var camera: Camera3D=s.camera
    for i in 3:
        var record: Dictionary=s.rig_data.sections[s.SECTIONS[i]]
        var path:=PackedVector2Array()
        for xz in record.hull_xz:
            var p:=Vector3(xz[0],record.height_m,xz[1])
            path.append(camera.unproject_position(s.model.to_global(p)))
        path.append(path[0])
        ui.panel.draw_polyline(path,Color("102137b9"),4.2,true)
        ui.panel.draw_polyline(path,s.TAPE_COLORS[i],2.0,true)

func _sizes(ui,s,w: float,h: float) -> void:
    var y:=140.
    ui._plate(28,y,279,389,INK)
    ui._text(48,y+36,"中立体 · 待机尾" if s.Avatar.with_tail and s.profile=="dragonkin" and not s._hide_parts else "中立姿势",19,WHITE,true)
    ui._text(214,y+35,"厘米",16,DIM)
    ui.panel.draw_line(Vector2(48,y+52),Vector2(282,y+52),Color("46617c"))
    var values: Dictionary=s.rig_data
    for i in 7:
        var field: String=["净身高","肩关节间距","胸围","腰围","臀围","上臂与前臂骨长","大腿与小腿骨长"][i]
        var color:=WHITE
        var value: float
        if i>=2 and i<=4:
            value=values.sections[s.SECTIONS[i-2]].length_m
            color=s.TAPE_COLORS[i-2]
        else:
            value=values[{0:"body_height_m",1:"shoulder_joints_m",5:"arm_joints_m",6:"leg_joints_m"}[i]]
        var text: String="%.1f"%(value*100.)
        ui._text(48,y+87+39*i,field,17,color)
        ui._text(282-ui._width(text,18,true),y+87+39*i,text,18,color,true)
    ui._text(48,y+354,"围度取人体网格截面外圈",15,DIM)
    ui._plate(28,h-94,w-56,67,INK)
    var note: String="1  正面     2  侧面     3  背面     4  头部     T  模特     B  骨架     鼠标环视     滚轮缩放     K  保存     O  导出三视图     H  隐藏"
    if s.profile=="dragonkin":
        note+="      V  隐藏 / 显示龙形部件"
    ui._text((w-ui._width(note,17))*.5,h-54,note,17,WHITE)
