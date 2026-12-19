extends Node3D
## An independent, seekable copy of the selected animal. No contacts or pose
## are written to the game character. Leaving restores the live physics tick.
const Avatar = preload("res://library/avatar.gd")
const MotionPath = preload("res://library/motion_path.gd")
const Traversal = preload("res://traversal.gd")
const TAPE_COLORS := [Color("63efff"),Color("b6fa7b"),Color("ffc777")]
const SECTIONS := ["chest","waist","seat"]
const GUIDE := preload("res://library/foot_support.gd")
const RATE := 60.0
const LINGER := 0.24
var active := false
var measuring := false
var portrait := false
var playing := true
var names: Array
var company_list:Array[String]=[]
var company_only:=false
var _auto_view:=true
var _return_clip:=""
var _return_clock:=0.
var _compare_key:=""
var groups: Array = []
var entries := {}
var index := 0
var at := 0.0
var duration := 0.0
var current := ""
var selected := ""
var profile := ""
var model: Node3D
var player: AnimationPlayer
var skeleton: Skeleton3D
var rig_data: Dictionary
var marks: Array
var camera := Camera3D.new()
var yaw := 0.38
var pitch := 0.115
var zoom := 1.0
var records: Dictionary
var finder:=preload("res://library/motion_finder.gd").new()
var _key_light := DirectionalLight3D.new()
var _floor_mat := ShaderMaterial.new()
var _accessories: Array[MeshInstance3D]=[]
var _camera_joints := PackedInt32Array()
var _feature := Node3D.new()
var _support = GUIDE.new()
var _sequence: Array[String] = []
var _offset := 0.0
var _hide_parts := false
var _runner
var _hud
var _clock := 0.0
var _old_angle := Vector2.ZERO
var _old_zoom := 1.0
var _show_feature := true

func _ready() -> void:
    visible=false
    set_process(false)
    records=JSON.parse_string(FileAccess.get_file_as_string("res://library/motions/humanoid.json"))
    names=records.keys()
    finder.build(records)
    for key in names:
        if records[key].get("company",false):
            company_list.append(key)
        var group: String=records[key].group
        if not entries.has(group):
            groups.append(group)
            entries[group]=[]
        entries[group].append(key)
    company_list.sort_custom(func(a,b):return records[a].code<records[b].code)
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.far=60.0
    camera.environment=_lighting()
    add_child(camera)
    add_child(_feature)
    _floor_grid()

func _lighting() -> Environment:
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("293b55")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("cbd7ff")
    env.ambient_light_energy=.49
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.tonemap_white=4.7
    env.ssao_enabled=true
    env.ssao_radius=.26
    env.ssao_intensity=2.2
    _key_light.shadow_enabled=true
    _key_light.shadow_normal_bias=.50
    _key_light.shadow_bias=.017
    _key_light.directional_shadow_max_distance=15.0
    _key_light.light_energy=1.25
    _key_light.light_color=Color("fff6f2")
    add_child(_key_light)
    var rim:=DirectionalLight3D.new()
    add_child(rim)
    rim.position=Vector3(-4,3,-3)
    rim.look_at(Vector3.ZERO)
    rim.light_color=Color("aacdff")
    rim.light_energy=.48
    return env

func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, paint := false) -> void:
    var shape:=BoxMesh.new()
    shape.size=size
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=color
    mat.roughness=1.
    if paint:
        mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    shape.material=mat
    var instance:=MeshInstance3D.new()
    instance.mesh=shape
    instance.position=pos
    if paint:
        instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(instance)

func _floor_grid() -> void:
    _floor_mat.shader=preload("res://library/studio_floor.gdshader")
    _floor_mat.set_shader_parameter("horizon",Color("293b55"))
    var floor_mesh:=PlaneMesh.new()
    floor_mesh.size=Vector2(42.,42.)
    floor_mesh.material=_floor_mat
    var floor_instance:=MeshInstance3D.new()
    floor_instance.mesh=floor_mesh
    floor_instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    floor_instance.position.y=-.002
    add_child(floor_instance)

func enter(runner, hud, id: String) -> bool:
    _runner=runner
    _hud=hud
    if not set_profile(id):
        return false
    active=true
    visible=true
    _runner.inspecting=true
    _runner._key=0
    _runner.hide()
    get_parent().get_node("Arena").hide()
    _hud.studio=self
    _hud.skeleton=skeleton
    camera.make_current()
    var was: String=_runner._anim.current_animation
    var start: float=_runner._anim.current_animation_position if was else 0.
    if _runner.recent.offset:
        var history: Dictionary=_runner.recent.current()
        was=history.clip
        start=history.at
    playing=not _runner.frozen
    select_clip(was if was in names else "idle",start,true)
    set_process(true)
    return true

func leave() -> void:
    if not active:
        return
    finder.close(false)
    company_only=false
    _compare_key=""
    if measuring:
        set_tapes(false)
    active=false
    visible=false
    _runner.inspecting=false
    _runner.show()
    get_parent().get_node("Arena").show()
    _runner._camera.make_current()
    _hud.skeleton=get_parent().skeleton
    _hud.studio=null
    set_process(false)

func set_profile(id: String) -> bool:
    if profile==id and model:
        return true
    var incoming:=Avatar.make(id)
    if not incoming:
        return false
    var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://library/creatures/measurements/"+id+".json"))
    var anim: AnimationPlayer=incoming.find_children("*","AnimationPlayer",true,false)[0]
    if data.profile!=id or data.body_sha256!=anim.get_animation_library(&"").get_meta("body_sha256"):
        incoming.free()
        push_error("量体数据与角色不一致 "+id)
        return false
    if model:
        model.free()
    profile=id
    rig_data=data
    model=incoming
    add_child(model)
    player=anim
    skeleton=player.get_parent()
    _accessories.clear()
    for part in model.find_children("*","MeshInstance3D",true,false):
        if part.name==&"Tail" and not Avatar.with_tail:continue
        if part.name in [&"Tail",&"Wings",&"Horns"] or (part.name==&"Hair" and Avatar.detailed):
            _accessories.append(part)
    _camera_joints.clear()
    for b in range(1,skeleton.get_bone_count()):
        var key:=skeleton.get_bone_name(b)
        if (Avatar.with_tail and key.begins_with("tail")) or key.contains("horn") or key.contains("leaf") or key.begins_with("hand") or key.begins_with("foot") or key.begins_with("calf"):
            _camera_joints.append(b)
    _support.bind_to(player)
    _support.reset_pose(model)
    if active:
        _hud.skeleton=skeleton
        _obstacle()
        _sample()
    return true

func _clear(node: Node3D) -> void:
    for child in node.get_children():
        child.free()

func _obstacle() -> void:
    _clear(_feature)
    _offset=0.
    var body_scale:float=float(Avatar.registry.profiles[profile].height_m)/1.68
    var number:=int(records[selected].get("ref_id","0"))
    if number in range(35,42):
        var gap:=.412*body_scale
        var color:=Color("534f8d")
        _offset=1.63 if number==39 else (.10 if number not in [36,37] else 0.)
        _box(_feature,Vector3(0,2.,gap+.06),Vector3(3.82,4.,.12),color)
        for i in range(1,8):
            _box(_feature,Vector3(0,i*.5,gap),Vector3(3.82,.012,.004),color.lightened(.36),true)
        return
    if number in range(49,53):
        var x:float=(.835*body_scale+.06)*(1 if number in [49,51] else -1)
        var paint:=Color("157171")
        _box(_feature,Vector3(x,1.32,1.82),Vector3(.12,2.64,6.28),paint)
        for j in range(-1,6):
            _box(_feature,Vector3(x,.68,j),Vector3(.125,.31,.024),paint.lightened(.34),true)
        return
    if number==62:
        var face:=.51*body_scale
        _box(_feature,Vector3(0,.25,face+1.35),Vector3(1.74,.5,2.7),Color("ba5730"))
        _box(_feature,Vector3(0,.50,face+.028),Vector3(1.74,.004,.056),Color("fbe5ce"),true)
        return
    var course:=Traversal.course
    for spec: Dictionary in [course.bar,course.roof,course.high]:
        var brace: bool=spec==course.high and selected in ["ledge_brace","ledge_recover"]
        var exit: bool=selected in [spec.get("lower",""),spec.get("jump","")]
        var fast: bool=selected==spec.get("run_clip","")
        var rebound: bool=selected==spec.get("rebound","")
        if not (brace or exit or fast or rebound or selected==spec.clip):
            continue
        var y: float=spec.height
        var depth: float=spec.depth
        var entry: float=spec.run_entry if fast else spec.entry
        if rebound:
            entry=spec.rebound_entry
        var z: float=course.edge.entry-depth*.5 if exit else entry+depth*.5
        _offset=y if exit else 0.
        if brace:
            var lower:=player.get_animation(spec.lower)
            var anchor: Vector3=lower.get_meta("trajectory")[int(lower.get_meta("brace_frame"))]
            _offset=y+anchor.y
            z=course.edge.entry-depth*.5-anchor.z
        var tint:=Color("277b76") if spec==course.roof else Color("365c91") if spec==course.high else Color("bd603d")
        var slab: float=spec.get("slab",y)
        _box(_feature,Vector3(0,y-slab/2,z),Vector3(1.58,slab,depth),tint)
        for sign_z in [-1,1]:
            _box(_feature,Vector3(0,y-.012,z+sign_z*depth*.5),Vector3(1.58,.024,.003),tint.lightened(.47),true)
        if slab<y:
            for sign_x in [-1,1]:
                _box(_feature,Vector3(.75*sign_x,(y-slab)/2,z),Vector3(.08,y-slab,depth),tint.darkened(.15))
        break

func select_clip(key: String, seconds := 0.0, change_angle := false) -> void:
    if key not in names:
        return
    if measuring:
        set_tapes(false)
    portrait=false
    index=names.find(key)
    selected=key
    _sequence.assign([key])
    marks=records[key].markers.duplicate(true)
    duration=player.get_animation(key).length
    if key.ends_with("_start") and key.contains("jump"):
        var prefix:=key.trim_suffix("start")
        for part in ["air","land"]:
            marks.append(["离地" if part=="air" else "触地",roundi(duration*RATE)])
            _sequence.append(prefix+part)
            duration+=player.get_animation(prefix+part).length
    _obstacle()
    if change_angle:
        _auto_view=true
    if _auto_view:
        yaw=1.17 if records[key].group in ["低姿移动","跳跃","翻滚与闪步","空翻","障碍","特技"] else .38
        if records[key].group=="攀附移动":
            yaw=2.18
        elif records[key].group=="贴墙跑跳":
            yaw=-1.13 if key in ["ref_049","ref_051"] else 1.13
        if key.begins_with("ref_043") or key.begins_with("ref_044") or key.begins_with("ref_061"):
            yaw=1.32
        if key.contains("sideflip") or key.begins_with("step_") or key in ["ref_056","ref_057","ref_058","ref_059"]:
            yaw=.29
        pitch=.15 if records[key].group=="障碍" else .10
        zoom=1.
    seek_to(seconds)

func seek_to(seconds: float) -> void:
    at=clampf(seconds,0.,duration)
    _clock=at
    _sample()

func advance_frame(count: int) -> void:
    playing=false
    seek_to((roundf(at*RATE)+count)/RATE)

func _sample() -> void:
    _feature.visible=not measuring and _show_feature
    for part in _accessories:
        part.visible=not (measuring and _hide_parts)
    if measuring:
        Avatar.reference_pose(player,not _hide_parts)
        model.get_meta("expression").write(Vector3.ZERO)
        model.transform=Transform3D.IDENTITY
        _camera_pose()
        return
    var time:=at
    current=_sequence[0]
    for i in _sequence.size()-1:
        var span:=player.get_animation(_sequence[i]).length
        if time<span:
            break
        time-=span
        current=_sequence[i+1]
    var clip:=player.get_animation(current)
    if player.current_animation!=current:
        player.play(current,0.)
    # Seeking exactly to a non-looping clip's end clears current_animation.
    # Keep the last pose inspectable while the displayed root reaches 100%.
    player.seek(minf(time,clip.length-.0001),true)
    model.get_meta("expression").sample(current,time,clip.length)
    var t:=time/clip.length
    var pos:=MotionPath.sample(clip.get_meta("trajectory",PackedVector3Array()),t)
    if current.contains("jump") and current.ends_with("_air"):
        pos.y+=4.905*time*(clip.length-time)
    if clip.has_meta("travel_axis"):
        pos=Vector3(clip.get_meta("travel_axis"))*(time*float(clip.get_meta("speed_mps")))
    elif records[current].has("preview_axis"):
        var axis: Array=records[current].preview_axis
        pos=Vector3(axis[0],axis[1],axis[2])*time*float(clip.get_meta("speed_mps"))
    elif current in ["walk","run","parkour_run","crawl","crawl_back","crouch_walk"]:
        pos.z=time*float(clip.get_meta("speed_mps"))*(-1. if current=="crawl_back" else 1.)
    model.rotation.y=deg_to_rad(float(clip.get_meta("yaw_degrees",0.)))*smoothstep(0.,1.,t)
    if clip.has_meta("travel_axis") or current in ["idle","look","walk","run","parkour_run","crouch_idle","crouch_walk","crawl","crawl_back"] or current.ends_with("_land"):
        pos.y+=maxf(0.,.002-_support.lowest(current.begins_with("crawl")))
    model.position=pos+Vector3.UP*_offset
    _camera_pose()

func _camera_pose() -> void:
    var focus:=model.position+Vector3.UP*(.875 if measuring else .788)
    var size:=2.70 if not measuring else 2.57
    if not measuring:
        if current in ["crawl","crawl_back","ref_027","ref_030","ref_031"]:
            focus.y=.45
            size=2.38
        elif current.begins_with("crouch") or current.contains("prone"):
            focus.y-=.16
        elif current.contains("roll"):
            focus.y-=.10
        elif records[selected].group=="障碍":
            size=3.18 if selected.begins_with("wall") else 2.94
            focus.y=clampf(focus.y,.81,2.71)
        elif current.contains("flip") or current in ["ref_061","ref_061_r","ref_058","ref_059","ref_056","ref_057"]:
            size=3.22 if profile=="dragonkin" else 2.87
        elif current.contains("jump"):
            size=2.91
    var orbit:=Vector3.BACK.rotated(Vector3.UP,yaw)
    if portrait:
        # Use the two authored head joints rather than a fixed world height.
        var base:=skeleton.get_bone_global_pose(skeleton.find_bone(&"head")).origin
        var top:=skeleton.get_bone_global_pose(skeleton.find_bone(&"head_leaf")).origin
        focus=skeleton.to_global(base.lerp(top,.43))
        size=.625 if profile=="dragonkin" else .485
        if _hud.show_help and not measuring:
            focus.y-=size*.066
    elif _hud and _hud.show_help and not measuring:
        # Keep the fingertips, horns and tail above the playback strip.
        var up:=Vector3.UP*cos(pitch)-orbit*sin(pitch)
        var right:=Vector3.RIGHT.rotated(Vector3.UP,yaw)
        var low:=INF
        var high:=-INF
        var left:=INF
        var far_right:=-INF
        for joint in _camera_joints:
            var delta: Vector3=skeleton.to_global(skeleton.get_bone_global_pose(joint).origin)-focus
            low=minf(low,delta.dot(up)-.094)
            high=maxf(high,delta.dot(up)+.092)
            left=minf(left,delta.dot(right)-.095)
            far_right=maxf(far_right,delta.dot(right)+.095)
        size=maxf(size,(high-low)/.72)
        focus+=up*clampf(0.,high-size*.45,low+size*.273)
        var aspect:=get_viewport().get_visible_rect().size.aspect()
        var half:=size*aspect
        focus+=right*clampf(0.,far_right-half*.460,left+half*.293)
    _floor_mat.set_shader_parameter("center",Vector2(model.position.x,model.position.z))
    camera.size=size*zoom
    camera.position=focus+6.*(orbit*cos(pitch)+Vector3.UP*sin(pitch))
    camera.look_at(focus)
    _key_light.position=focus+Vector3(3.,5.,4.).rotated(Vector3.UP,yaw-.33)
    _key_light.look_at(focus)

func set_tapes(on: bool) -> void:
    if measuring==on:
        return
    measuring=on
    portrait=false
    if measuring:
        _old_angle=Vector2(yaw,pitch)
        _old_zoom=zoom
        yaw=.18
        pitch=.045
        zoom=1.0
    else:
        yaw=_old_angle.x
        pitch=_old_angle.y
        zoom=_old_zoom
    _sample()

func toggle_company() -> void:
    if company_list.is_empty():
        return
    _hud.show_help=true
    _compare_key=""
    company_only=not company_only
    if company_only:
        _return_clip=selected
        _return_clock=at
        var start:String=selected if selected in company_list else records[selected].get("compare","ref_001")
        select_clip(start if start in company_list else company_list[0],0.,true)
    elif _return_clip in names:
        select_clip(_return_clip,_return_clock,true)

func compare() -> void:
    var other:String=records[selected].get("compare","")
    if _compare_key!="" and records[_compare_key].get("compare","")==selected:
        other=_compare_key
    if other not in names:
        return
    var phase:=at/maxf(.001,duration)
    _compare_key=selected
    company_only=false
    var auto:=_auto_view
    _auto_view=false
    select_clip(other)
    seek_to(phase*duration)
    _auto_view=auto

func handle(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        if _runner.has_mouse_look() and Engine.get_process_frames()>_runner._camera.capture_frame:
            _auto_view=false
            yaw=wrapf(yaw-event.screen_relative.x*.005,-PI,PI)
            pitch=clampf(pitch+event.screen_relative.y*.004,-.15,1.25)
            _camera_pose()
    elif event is InputEventMouseButton and event.pressed:
        _auto_view=false
        if event.button_index==MOUSE_BUTTON_WHEEL_UP:
            zoom=maxf(.61,zoom-.07)
        elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:
            zoom=minf(1.80,zoom+.07)
        _camera_pose()
    elif event is InputEventKey and event.pressed:
        var code: int=event.physical_keycode if event.physical_keycode else event.keycode
        if event.echo and code not in [KEY_COMMA,KEY_PERIOD,KEY_N]:
            return
        match code:
            KEY_F2, KEY_F3: toggle_company()
            KEY_ENTER,KEY_KP_ENTER:
                if not measuring:
                    compare()
            KEY_Y: set_tapes(not measuring)
            KEY_4:
                _auto_view=false
                portrait=not portrait
                yaw=.37
                pitch=.035 if portrait else .10
                zoom=1.
                _camera_pose()
            KEY_1,KEY_2,KEY_3:
                _auto_view=false
                portrait=false
                yaw=(code-KEY_1)*PI*.5
                pitch=0.
                zoom=1.
                _camera_pose()
            KEY_V:
                if measuring:
                    _hide_parts=not _hide_parts
                    _sample()
            KEY_U:
                _show_feature=not _show_feature
                _sample()
            KEY_UP,KEY_DOWN:
                var list:Array=company_list if company_only else names
                select_clip(list[posmod(list.find(selected)+(-1 if code==KEY_UP else 1),list.size())])
            KEY_LEFT,KEY_RIGHT:
                if company_only:
                    select_clip(company_list[posmod(company_list.find(selected)+(-8 if code==KEY_LEFT else 8),company_list.size())],0.,true)
                    return
                var ordinal:=groups.find(records[selected].group)
                var group: String=groups[posmod(ordinal+(-1 if code==KEY_LEFT else 1),groups.size())]
                select_clip(entries[group][0],0.,true)
            KEY_HOME:
                set_tapes(false)
                select_clip(selected,0.,true)
            KEY_SPACE,KEY_P:
                if not measuring:
                    playing=not playing
            KEY_COMMA,KEY_PERIOD,KEY_N:
                if not measuring:
                    advance_frame(-1 if code==KEY_COMMA else 1)

func _process(dt: float) -> void:
    if not playing or measuring or finder.opened:
        return
    _clock+=dt
    var loop: bool=records[selected].loop
    if _clock>=duration+(0. if loop else LINGER):
        _clock=fmod(_clock,duration+(0. if loop else LINGER))
    at=minf(duration,_clock)
    _sample()
