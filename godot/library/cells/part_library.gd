extends RefCounted
## A submotion is a stable source reference, not a new numbered animation.
## Half-open frame intervals share the original fitted skeleton and clip.
const HZ:=60.

static func _member(record:Dictionary,span:Dictionary,spec:Dictionary,props:Dictionary) -> Dictionary:
    var code:=String(record.code)
    var id:=code+"/"+String(span.cell)
    return {"id":id,"cell":span.cell,"clip":span.clip,"code":code,"action":span.action,
        "title":record.title,"source":record.source,"note":record.get("note",""),
        "first":span.first,"limit":span.limit,"rate":float(record.get("play_rate",1.)),
        "loop":record.loop,"in":{"state":spec.input,"frame":span.first},
        "out":{"state":spec.output,"frame":span.limit-1},
        "enable":spec.enable,"uses":spec.uses,"requires":props.requires,"fallback":props.fallback}

static func compile_parts(book:Dictionary,clips:Dictionary,settings:Dictionary) -> Dictionary:
    var by_id:={}
    var by_type:={}
    var per_clip:={}
    var peers:={}
    var interfaces=settings.get("interfaces")
    var groups=settings.get("groups")
    if not interfaces is Dictionary or not groups is Dictionary:return {"error":"缺少子动作接口或装配组"}
    for key in book.cells:
        var props=interfaces.get(key)
        if not props is Dictionary or not props.get("requires") is Array or props.requires.is_empty() or not props.get("fallback") is String or props.fallback.is_empty():
            return {"error":"子动作缺少约束或回退 "+key}
        for condition in props.requires:
            if condition not in ["ground","pace","direction","plant","headroom","airborne","time","sweep","pitch","side","contact","velocity"]:
                return {"error":"未知单元约束 "+str(condition)}
        if props.fallback not in ["walk","stay","fall","continue_flight"]:return {"error":"未知回退 "+str(props.fallback)}
        by_type[key]=[]
    for clip in book.ranges:
        for span in book.ranges[clip]:
            if span.cell=="whole":continue
            var entry:Dictionary=clips[clip]
            if not entry.get("code") is String or entry.code.is_empty() or not entry.get("source") is String:
                return {"error":"子动作缺少编号或来源 "+clip}
            var part:=_member(entry,span,book.cells[span.cell],interfaces[span.cell])
            if by_id.has(part.id):return {"error":"重复的子动作编号 "+part.id}
            by_id[part.id]=part
            by_type[part.cell].append(part.id)
            if not per_clip.has(clip):per_clip[clip]={}
            per_clip[clip][part.cell]=part.id
    # A match is an explicit mapping of the same role, approach and handedness.
    # Never infer that two arbitrary air clips are interchangeable.
    for action in groups:
        var group=groups[action]
        if not book.actions.has(action) or not group is Dictionary or not group.get("options") is Dictionary or not group.get("matches") is Array:
            return {"error":"无效装配组 "+action}
        if group.options.size()<2 or group.matches.is_empty():return {"error":"空装配组 "+action}
        var types:={}
        for pair in group.matches:
            if not pair is Dictionary or pair.size()!=group.options.size():return {"error":"装配来源数 "+action}
            var same:=[]
            var timing:=[]
            for key in group.options:
                if not key is String or key.is_empty() or not group.options[key] is String or group.options[key].is_empty():
                    return {"error":"无效片源选项 "+str(key)}
                var clip=pair.get(key)
                if not clip is String or not per_clip.has(clip) or peers.has(clip) or book.ranges[clip][0].action!=action:
                    return {"error":"装配来源不符 "+str(clip)}
                var roles:Array=per_clip[clip].keys()
                if not same.is_empty() and same!=roles:return {"error":"子动作角色不匹配 "+clip}
                same=roles
                if roles.size()>1:
                    var source_name:String=clips[clip].get("ref_take",clip)
                    var fingerprint:=[source_name.ends_with("_R"),source_name.begins_with("flow/")]
                    for span in book.ranges[clip]:fingerprint.append([span.first,span.limit])
                    if not timing.is_empty() and timing!=fingerprint:return {"error":"镜像、步相或时间边界不一致 "+clip}
                    timing=fingerprint
                for role in roles:types[role]=true
                peers[clip]=pair
        if types.keys().size()!=book.actions[action].chain.size():return {"error":"装配组未覆盖全部阶段 "+action}
    return {"parts":by_id,"by_type":by_type,"per_clip":per_clip,"peers":peers,"groups":groups}

static func port(book,id:String) -> Dictionary:
    return book.library.parts.get(id,{})

static func source(book,clip:StringName,cell:String) -> Dictionary:
    var id:String=book.library.per_clip.get(clip,{}).get(cell,"")
    return port(book,id)

static func abut(book,from_id:String,to_id:String) -> String:
    var left:=port(book,from_id)
    var right:=port(book,to_id)
    if left.is_empty() or right.is_empty():return "unknown"
    var state:String=book.abut(left.cell,right.cell)
    if state!="allowed":return state
    if not book.enabled(left.cell,left.action) or not book.enabled(right.cell,right.action):
        return "disabled"
    return "candidate"

static func pickable(book,action:String,cell:String,option:String) -> bool:
    if not book.library.groups.has(action) or not book.actions[action].chain.has(cell):return false
    return option=="" or book.library.groups[action].options.has(option)

# Pure assembly. All choices are resolved up front so edits never retarget
# the tail of a move that has already started.
static func compose(book,action:String,clips:Array) -> Dictionary:
    if not book.binding(action,clips):return {"error":"未登记的基础动作"}
    var queue:Array=[]
    var changed:=false
    var prev:=""
    for clip in clips:
        for unit in book.ranges[clip]:
            var key:String=unit.cell
            var option:String=book.sources.get(action+"/"+key,"")
            var name:String=String(clip)
            if option!="":
                name=book.library.peers.get(clip,{}).get(option,"")
                if name.is_empty():return {"error":"当前片源没有同侧同起步方式的可换段"}
            var part:=source(book,name,key)
            if part.is_empty() or part.action!=action or not book.enabled(key,action):
                return {"error":"单元用途未开放 "+key}
            if prev!="" and abut(book,prev,part.id)!="candidate":return {"error":"未登记衔接 "+key}
            queue.append({"base":unit,"part":part})
            changed=changed or name!=clip
            prev=part.id
    return {"queue":queue,"changed":changed}
