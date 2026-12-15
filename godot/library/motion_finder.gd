extends RefCounted
## Keys stay stable for code, Chinese titles and former REF02 numbers for people.
## A LineEdit gives Windows IME the text focus. Gameplay shortcuts stay asleep.
var field: LineEdit
var results: Array[String]=[]
var opened:=false
var index:=0
var _studio
var _initial:=""
var _at:=0.
var _playing:=false
var _pose:=Vector3.ZERO
var _angle_auto:=true
var _search:Dictionary={}

func _term(text:String) -> String:
    text=text.replace("前空翻","前翻").replace("后空翻","后翻").replace("侧空翻","侧翻")
    return text.strip_edges().to_lower().replace("_","").replace(" ","").replace("·","").replace("+","")

func build(records:Dictionary) -> void:
    for key:String in records:
        var rec:Dictionary=records[key]
        var terms:Array=[key,rec.title,rec.group,rec.source,rec.note,rec.get("command",""),rec.get("code",""),rec.get("ref_key","")]
        terms.append_array(rec.get("former",[]))
        terms.append_array(rec.get("former_keys",[]))
        _search[key]=_term(" | ".join(terms))

func find(records:Dictionary,text:String) -> Array[String]:
    var query:=_term(text)
    var matches:Array[String]=[]
    var numbered:Array[String]=[]
    var exact:Array[String]=[]
    var old:=query.trim_prefix("r")
    if old.is_valid_int() and old.length()<=3:
        old="%03d"%int(old)
    for key:String in records:
        var rec:Dictionary=records[key]
        if rec.get("code","").to_lower()=="r"+old and rec.get("company",false):
            numbered.append(key)
        if query=="":
            matches.append(key)
        elif query==_term(rec.get("code","")) or old in rec.get("aliases",[]) or query==_term(key) or query==_term(rec.title):
            exact.append(key)
        elif query in _search[key]:
            matches.append(key)
    # Pure numbers belong to REF02, so 043 must not pick A043 or a capture ID.
    if not numbered.is_empty():
        return numbered
    if old.is_valid_int() and not exact.is_empty():
        return exact
    exact.append_array(matches)
    return exact

func open(studio) -> void:
    if opened or studio.measuring:
        return
    _studio=studio
    _initial=studio.selected
    _at=studio.at
    _playing=studio.playing
    _pose=Vector3(studio.yaw,studio.pitch,studio.zoom)
    _angle_auto=studio._auto_view
    if not field:
        field=LineEdit.new()
        field.name="MotionSearch"
        field.placeholder_text="搜中文、编号、按键或动作名"
        field.max_length=64
        field.clear_button_enabled=true
        field.add_theme_font_override("font",studio._hud.font)
        field.add_theme_font_size_override("font_size",17)
        field.add_theme_color_override("font_color",Color("f0f5fb"))
        field.add_theme_color_override("font_placeholder_color",Color("b6cada"))
        field.add_theme_color_override("caret_color",Color("bcf657"))
        var style:=StyleBoxFlat.new()
        style.bg_color=Color("182d44")
        style.set_corner_radius_all(7)
        style.set_content_margin_all(10.)
        style.border_width_bottom=2
        style.border_color=Color("bcf657")
        field.add_theme_stylebox_override("normal",style)
        field.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
        studio._hud.add_child(field)
        field.position=Vector2(28,125)
        field.size=Vector2(320,46)
        field.text_changed.connect(_on_query)
        field.text_submitted.connect(_select)
        field.gui_input.connect(_on_key)
    field.text=""
    results.assign(studio.company_list if studio.company_only else studio.names)
    index=results.find(_initial)
    opened=true
    field.show()
    field.grab_focus()
    studio._hud.show_help=true

func _on_query(value:String) -> void:
    results=find(_studio.records,value)
    if _studio.company_only:
        results.assign(results.filter(func(k):return _studio.records[k].get("company",false)))
    index=0
    if not results.is_empty():
        _studio.select_clip(results[index],0.,true)

func _select(_text:String) -> void:
    if not results.is_empty():
        close(false)

func _on_key(event:InputEvent) -> void:
    if not event is InputEventKey or not event.pressed:
        return
    if event.keycode in [KEY_UP,KEY_DOWN] and not results.is_empty():
        index=posmod(index+(-1 if event.keycode==KEY_UP else 1),results.size())
        _studio.select_clip(results[index],0.,true)
        field.accept_event()
    elif event.keycode==KEY_ESCAPE:
        field.accept_event()
        close(true)

func close(cancel:bool) -> void:
    if not opened:
        return
    opened=false
    field.release_focus()
    field.hide()
    if cancel:
        _studio._auto_view=false
        _studio.yaw=_pose.x
        _studio.pitch=_pose.y
        _studio.zoom=_pose.z
        _studio.select_clip(_initial,_at)
        _studio._auto_view=_angle_auto
    _studio.playing=_playing
    _studio=null
