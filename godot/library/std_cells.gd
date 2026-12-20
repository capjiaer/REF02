extends RefCounted
## Shared, read-only action bindings. Individual actors only own switch overrides.
## Each source range is half-open. A contact frame belongs to the incoming cell.
const Parts=preload("res://library/cells/part_library.gd")
const SOURCE:="res://library/std_cells.json"
const CATALOG:="res://library/motions/humanoid.json"
const HZ:=60.
const AIR:="flight"
const START:="takeoff"
const TOUCH:="land"
const STRIDE:="stride"
static var _shared:Dictionary={}
var units:Dictionary={}
var actions:Dictionary={}
var ranges:Dictionary={}
var links:Dictionary={}
var disabled:Dictionary={}
var run_enabled:=false
var library:Dictionary={}
var sources:Dictionary={}

func _init() -> void:
    if _shared.is_empty():
        var cfg=JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
        var library=JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
        if not cfg is Dictionary or not library is Dictionary:
            push_error("无法加载标准动作单元")
            return
        var result:=compile_catalog(cfg,library)
        if result.has("error"):
            push_error("标准动作单元配置错误 · "+result.error)
            return
        _freeze(result)
        _shared=result
    units=_shared.cells
    actions=_shared.actions
    ranges=_shared.ranges
    links=_shared.abut
    library=_shared.library
    restore({})

static func _freeze(value:Variant) -> void:
    if value is Dictionary:
        for child in value.values():_freeze(child)
        value.make_read_only()
    elif value is Array:
        for child in value:_freeze(child)
        value.make_read_only()

static func _segment(key:String,clip:String,action:String,first:int,limit:int) -> Dictionary:
    return {"cell":key,"clip":clip,"action":action,"first":first,"limit":limit}

static func compile_catalog(cfg:Dictionary,library:Dictionary) -> Dictionary:
    for key in ["cells","actions","abut"]:
        if not cfg.get(key) is Dictionary:return {"error":"缺少 "+key}
    var specs:Dictionary=cfg.cells
    var plans:Dictionary=cfg.actions
    if cfg.get("version")!=1 or specs.is_empty():return {"error":"版本或单元表"}
    for key in ["run","jump","frontflip","backflip","sideflip"]:
        if not plans.has(key):return {"error":"缺少动作 "+key}
    for key in specs:
        var u=specs[key]
        if not u is Dictionary or not u.get("enable") is bool or not u.get("uses") is Dictionary or not u.get("title") is String:
            return {"error":"属性 "+str(key)}
        if u.get("input") not in ["ground","air"] or u.get("output") not in ["ground","air"]:
            return {"error":"接口 "+str(key)}
        for action in u.uses:
            if not plans.has(action) or not u.uses[action] is bool:return {"error":"用途 "+str(key)}
    for src in cfg.abut:
        var choices=cfg.abut[src]
        if not specs.has(src) or not choices is Array:return {"error":"衔接入口 "+str(src)}
        var seen:={}
        for dst in choices:
            if not specs.has(dst) or specs[src].output!=specs[dst].input or seen.has(dst):
                return {"error":"衔接 "+str(src)+" → "+str(dst)}
            seen[dst]=true
    var intervals:={}
    for action in plans:
        var plan=plans[action]
        if not plan is Dictionary or not plan.get("chain") is Array or not plan.get("takes") is Array or not plan.get("title") is String or not plan.get("preview") is String:
            return {"error":"动作 "+str(action)}
        var chain:Array=plan.chain
        if chain.is_empty() or plan.takes.is_empty():return {"error":"空动作 "+str(action)}
        for i in chain.size():
            var unit=chain[i]
            if not specs.has(unit) or not specs[unit].uses.has(action):return {"error":"不支持 "+str(unit)+" / "+action}
            if i>0 and unit not in cfg.abut.get(chain[i-1],[]):return {"error":"未声明衔接 "+action}
        if specs[chain.front()].input!="ground" or specs[chain.back()].output!="ground":return {"error":"起止接口 "+action}
        for take in plan.takes:
            if not take is Array or (take.size()!=chain.size() and not (take.size()==1 and chain.size()==3)):
                return {"error":"片段数量 "+action}
            for i in take.size():
                var clip=take[i]
                if not library.has(clip) or intervals.has(clip):return {"error":"未知或重复片段 "+str(clip)}
                var record:Dictionary=library[clip]
                var length:=int(record.get("frames",0))
                if length<=0:return {"error":"帧数 "+clip}
                if take.size()==chain.size():
                    intervals[clip]=[_segment(chain[i],clip,action,0,length)]
                else:
                    # The bake already owns the takeoff / contact markers.
                    var cuts:=[0]
                    for mark in record.get("markers",[]):
                        if not mark is Array or mark.size()!=2:return {"error":"事件 "+clip}
                        if mark[0] not in ["离地","触地"]:continue
                        if cuts.size()>2 or mark[0]!=("离地" if cuts.size()==1 else "触地") or not (mark[1] is int or mark[1] is float):
                            return {"error":"事件次序 "+clip}
                        var at:=int(mark[1])
                        if at!=mark[1] or at<=cuts.back() or at>=length:return {"error":"事件帧 "+clip}
                        cuts.append(at)
                    if cuts.size()!=3:return {"error":"缺离地或触地 "+clip}
                    cuts.append(length)
                    intervals[clip]=[]
                    for j in chain.size():
                        intervals[clip].append(_segment(chain[j],clip,action,cuts[j],cuts[j+1]))
    for key in specs:
        for action in specs[key].uses:
            if key not in plans[action].chain:return {"error":"多余用途 "+str(key)+" / "+action}
    # Unmapped takes remain intact for inspection. They cannot fill a slot by
    # accidental name matching, or override an authored locomotion binding.
    for clip in library:
        if not intervals.has(clip):
            intervals[clip]=[_segment("whole",clip,"",0,int(library[clip].frames))]
    var book:={"cells":specs,"actions":plans,"abut":cfg.abut,"ranges":intervals}
    if not cfg.get("composition") is Dictionary:return {"error":"缺少子动作库"}
    var data:=Parts.compile_parts(book,library,cfg.composition)
    if data.has("error"):return data
    book.library=data
    return book

func at(clip:StringName,seconds:float) -> Dictionary:
    var frame:=maxi(0,floori(seconds*HZ+.0001))
    for segment in ranges.get(clip,[]):
        if frame<segment.limit:return segment
    return ranges[clip].back() if ranges.has(clip) else {}

# Return the measured airborne section shared by the flight planner, stride
# handoff, airborne follow-up and the preview. No rebaking or resampling.
func turn_span(clip:StringName) -> Dictionary:
    var spans:Array=ranges.get(clip,[])
    if spans.size()!=3 or spans[0].cell!=START or spans[2].cell!=TOUCH:return {}
    return spans[1]

func title(key:String) -> String:
    return units[key].title if units.has(key) else "完整片段"

func available(key:String,action:="") -> bool:
    if not units.has(key) or not units[key].enable:return false
    return action=="" or units[key].uses.get(action,false)

func enabled(key:String,action:="") -> bool:
    return available(key,action) and not disabled.has(key) and not disabled.has(key+"/"+action)

# Local preferences may restrict the project policy, never unlock a forbidden pair.
func set_enabled(key:String,action:String,on:bool) -> bool:
    if not available(key,action):return false
    var id:=key if action.is_empty() else key+"/"+action
    if on:disabled.erase(id)
    else:disabled[id]=true
    run_enabled=enabled(STRIDE,"run")
    return true

func restore(values:Dictionary) -> void:
    disabled={}
    for id in values:
        if not id is String or not values[id] is bool or not values[id]:continue
        var pieces:PackedStringArray=id.split("/")
        if pieces.size()==1:set_enabled(pieces[0],"",false)
        elif pieces.size()==2 and not pieces[1].is_empty():set_enabled(pieces[0],pieces[1],false)
    run_enabled=enabled(STRIDE,"run")

func set_source(action:String,cell:String,option:String) -> bool:
    if not Parts.pickable(self,action,cell,option):return false
    var key:=action+"/"+cell
    if option.is_empty():sources.erase(key)
    else:sources[key]=option
    return true

func restore_sources(values:Dictionary) -> void:
    sources={}
    for key in values:
        if not key is String or not values[key] is String:continue
        var tokens:PackedStringArray=key.split("/")
        if tokens.size()==2:set_source(tokens[0],tokens[1],values[key])

func binding(action:String,clips:Array) -> bool:
    if not actions.has(action) or clips.is_empty():return false
    for take in actions[action].takes:
        if take.size()!=clips.size():continue
        var match_all:=true
        for i in take.size():
            if take[i]!=String(clips[i]):
                match_all=false
                break
        if match_all:return true
    return false

func abut(src:String,dst:String) -> String:
    if not units.has(src) or not units.has(dst):return "unknown"
    if units[src].output!=units[dst].input:return "incompatible"
    return "allowed" if dst in links.get(src,[]) else "unlisted"

# Empty text means a valid request. Never veto gravity or abandon a motion
# already in progress. An airborne turn consumes no second takeoff.
func refusal(action:String,previous:="",clip:StringName=&"") -> String:
    if not actions.has(action):return "未知动作"
    var plan:Dictionary=actions[action]
    var chain:Array=plan.chain
    if previous==AIR and action not in ["frontflip","backflip"]:return "未登记的空中衔接"
    if clip!=&"" and (not ranges.has(clip) or ranges[clip][0].action!=action):
        return "片段不能用于"+plan.title
    var start:=1 if previous==AIR and chain[0]==START else 0
    for i in range(start,chain.size()):
        var key:String=chain[i]
        if not enabled(key,action):return title(key)+" · "+plan.title+"未启用"
        if previous!="" and abut(previous,key)!="allowed":return title(previous)+"无法接"+title(key)
        previous=key
    return ""
