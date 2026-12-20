extends SubViewport
## An isolated copy of the actual controller. Only our input tape drives it.
## Its collisions, camera, clock and settings never belong to the live course.
const Avatar=preload("res://library/avatar.gd")
const Runner=preload("res://player.gd")
const FLOOR=preload("res://library/studio_floor.gdshader")
const SKY:=Color("283c54")
const SideFlip=preload("res://library/side_flip.gd")
const OPTIONS:={
    "links":["续跑","收步","滚接翻","跳接滚","铲接跳"],"response":["步行","冲刺"],"direction":["横移","后退"],
    "strafe":["左移","右移","后退"],"front":["原地","助跑"],
    "back":["原地","助跑"],"side":SideFlip.PREVIEWS,
    "roll":["原地","助跑"],"dodge":["向右","向左"],"air":["接前翻","接后翻"],
    "sneak":["向前","后退","左移","右移"],"crawl":["向前","后退"],
    "turn":["步行折返","原地转身"]
}
const FLIGHT:=["front","back","side","jump","air","links"]
var runner:Runner
var isolated:Dictionary={}
var camera:=Camera3D.new()
var floor_mat:=ShaderMaterial.new()
var profile:=""
var family:=""
var mode:=0
var options:Array=[]
var paused:=false
var slow:=false
var yaw:=1.24
var pitch:=.125
var zoom:=1.
var at:=0.
var duration:=0.
var live:=false
var _tape:Array=[]
var _step:=0
var _hold:=false
var _snap:=true
var _fraction:=0.
var _sk:Skeleton3D
var _hips:int
var _look:=Vector3.ZERO
var _headroom:=0.

func _ready() -> void:
    size=Vector2i(720,750)
    render_target_update_mode=SubViewport.UPDATE_DISABLED
    handle_input_locally=true
    gui_disable_input=true
    world_3d=World3D.new()
    msaa_3d=Viewport.MSAA_2X
    positional_shadow_atlas_size=1024
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.far=35.
    camera.environment=Environment.new()
    camera.environment.background_mode=Environment.BG_COLOR
    camera.environment.background_color=SKY
    camera.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    camera.environment.ambient_light_color=Color("c2d4ff")
    var compatibility:=RenderingServer.get_current_rendering_method()=="gl_compatibility"
    camera.environment.ambient_light_energy=.24 if compatibility else .47
    camera.environment.tonemap_mode=Environment.TONE_MAPPER_ACES
    camera.environment.tonemap_white=4.7
    add_child(camera)
    _light(Vector3(4,6,-3),.69 if compatibility else 1.35,Color("fff6ef"),true)
    _light(Vector3(-5,3,3),.38 if compatibility else .80,Color("aaceff"),false)
    var floor_body:=StaticBody3D.new()
    var shape:=CollisionShape3D.new()
    var box:=BoxShape3D.new()
    box.size=Vector3(64.,1.,96.)
    shape.shape=box
    shape.position.y=-.5
    floor_body.add_child(shape)
    var floor_mesh:=MeshInstance3D.new()
    var plane:=PlaneMesh.new()
    plane.size=Vector2(300.,300.)
    floor_mat.shader=FLOOR
    floor_mat.set_shader_parameter("horizon",SKY)
    plane.material=floor_mat
    floor_mesh.mesh=plane
    floor_mesh.position.y=-.002
    floor_mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    floor_body.add_child(floor_mesh)
    add_child(floor_body)

func _light(offset:Vector3,energy:float,tint:Color,shadow:bool) -> void:
    var light:=DirectionalLight3D.new()
    light.position=offset
    light.light_color=tint
    light.light_energy=energy
    light.shadow_enabled=shadow
    light.shadow_normal_bias=.45
    light.shadow_bias=.014
    light.directional_shadow_max_distance=14.
    add_child(light)
    light.look_at(Vector3.ZERO)

func begin(id:String) -> void:
    if profile!=id or not runner:
        if runner:
            runner.free()
        profile=id
        var model:=Avatar.make(id)
        runner=Runner.new()
        add_child(runner)
        runner.set_physics_process(false)
        runner.set_process_unhandled_input(false)
        runner.add_child(model)
        _sk=model.find_children("*","Skeleton3D",true,false)[0]
        _hips=_sk.find_bone("pelvis")
        runner.setup(model,model.find_children("*","AnimationPlayer",true,false)[0],true)
        camera.make_current()
    live=true
    paused=false
    render_target_update_mode=SubViewport.UPDATE_ALWAYS

func end() -> void:
    live=false
    render_target_update_mode=SubViewport.UPDATE_DISABLED

func select(key:String,data:Dictionary,variant:=-1) -> void:
    isolated={}
    if not live:return
    if key!=family:
        mode=0
    family=key
    options=OPTIONS.get(family,[])
    if variant>=0 and variant<options.size():mode=variant
    runner.choices.apply(data)
    replay()

func _add(time:float,key:=0,x:=0,z:=0,sprint:=false,jog:=false) -> void:
    duration+=time
    _tape.append([duration,key,x,z,sprint,jog])

# Standalone source inspection is confined to this viewport. Keep the
# subject centered and never let the player advance into an adjacent cell.
func isolate(part:Dictionary):
    isolated=part
    family="part"
    mode=0
    options=[]
    replay()

func _part_pose():
    var player:=runner._anim
    var t:=minf((isolated.limit-1)/60.,isolated.first/60.+at*isolated.rate)
    player.seek(t,true)
    var curve:Animation=player.get_animation(isolated.clip)
    var path:PackedVector3Array=curve.get_meta("trajectory",PackedVector3Array())
    var lift:=runner.MotionPath.sample(path,t/maxf(.001,curve.length)).y
    runner._model.position.y=maxf(lift,.002-runner._sole.lowest(true)*runner.fit.ratio)

func replay() -> void:
    _tape.clear()
    duration=0.
    at=0.
    paused=false
    _step=0
    _snap=true
    _fraction=0.
    _hold=false
    runner.footwork.enabled=(family=="strafe" or (family=="side" and mode==SideFlip.KEEP_FACING)
        or (family=="turn" and mode==1) or (family=="sneak" and mode!=0))
    runner.reset_player()
    if not isolated.is_empty():
        var clip:StringName=isolated.clip
        duration=(isolated.limit-isolated.first)/(60.*isolated.rate)+.12
        _headroom=0.
        runner._anim.speed_scale=1.
        runner._anim.play(clip,0.)
        _part_pose()
        _frame(0.)
        return
    # Each demo is an isolated input tape. Do not inherit the previous
    # preview's strafe, including after switching from left to running.
    runner._side_preference=1
    # Scale the body, but keep the fixed, metre-based flip trajectory
    # inside the frame. Use the same stable lens for the A/B versions.
    _headroom=0.
    if family in ["front","back","side","links"]:
        var path:PackedVector3Array=runner._anim.get_animation(&"ref_044").get_meta("trajectory")
        var peak:=0.
        for p in path:peak=maxf(peak,p.y)
        _headroom=peak*maxf(0.,1.-runner.fit.ratio)
        if family in ["back","side"]:_headroom+=.12*runner.body_scale
    # Force a fresh contact before sending the first discrete action.
    _add(.08)
    match family:
        "idle":_add(5.)
        "response":
            _add(.87,0,0,-1,mode==1)
            _add(.88,0,0,1,mode==1)
            _add(.72)
        "direction":_add(3.,0,int(mode==0),int(mode==1))
        "run","jog","walk":_add(4.4,0,0,-1,family=="run",family=="jog")
        "starts":
            _add(1.14,0,0,-1,true)
            _add(1.)
        "strafe":_add(3.,0,[-1,1,0][mode],int(mode==2))
        "side":
            var spec:Array=SideFlip.COMMANDS[SideFlip.EXAMPLES[mode]]
            var run:bool=spec[3]=="run"
            if run:_add(.65,0,0,-1,true)
            # A fresh right take demonstrates the default. Explicit left
            # input is held briefly, not through the entire landing.
            if spec[2]<0:
                _add(.08,spec[1],spec[2],-int(run),run)
                _add(2.07,0,0,-int(run),run)
            else:
                _add(2.15,spec[1],0,-int(run),run)
        "front","back","roll","dodge":
            var key:int={"front":KEY_Q,"back":KEY_E,"roll":KEY_V,"dodge":KEY_J}[family]
            var run:=family!="dodge" and mode==1
            var side:=-1 if mode==1 and family=="dodge" else 0
            if run:_add(.65,0,0,-1,true)
            var time:=.98 if family=="dodge" else 1.6 if family=="roll" else 2.15
            if side:
                _add(.08,key,side)
                _add(time-.08)
            else:
                _add(time,key,0,-int(run),run)
        "links":
            if mode==2:
                var roll:StringName=runner.choices.action(&"roll",false,true)
                var clip:Animation=runner._anim.get_animation(roll)
                _add(clip.length/float(clip.get_meta("play_rate",1.))-.095,KEY_V)
                _add(1.76,KEY_Q)
            elif mode==3:
                _add(.68,0,0,-1,true)
                var fast:bool=runner.choices.chained and runner.choices.selected.jump=="company"
                var airtime:float=.067+2.*runner.COURT_IMPULSE*sqrt(runner.body_scale)/runner.COURT_GRAVITY if fast else .925
                _add(airtime-.09,KEY_SPACE,0,-1,true)
                _add(2.45,KEY_V,0,-1,true)
            elif mode==4:
                _add(.67,0,0,-1,true)
                _add(.855,KEY_N,0,-1,true)
                _add(1.83,KEY_SPACE,0,-1,true)
            else:
                _add(.75,0,0,-1,true)
                _add(.49,KEY_Q,0,-1,true)
                _add(1.22,0,0,-int(mode==0),mode==0)
        "jump":_add(1.92,KEY_SPACE)
        "air":
            _add(.22,KEY_SPACE)
            _add(1.69,KEY_Q if mode==0 else KEY_E)
        "duck","prone":
            var key:=KEY_C if family=="duck" else KEY_Z
            _add(1.46,key)
            _add(1.37,key)
        "sneak","crawl":
            _add(1.03,KEY_C if family=="sneak" else KEY_Z)
            _add(3.4,0,[0,0,-1,1][mode],[-1,1,0,0][mode])
        "turn":
            if mode==0:
                runner.choices.set_one("direction","free")
                _add(.76,0,0,-1)
                _add(1.52,0,0,1)
            else:
                _add(.26)
                _add(1.47,KEY_L)
        _: _add(2.)
    if family in ["run","jog","walk","idle","strafe","sneak","crawl","direction"]:
        _hold=true
    _frame(0.)

func advance(dt:float) -> void:
    if not live or paused:return
    _fraction+=.5 if slow else 1.
    if _fraction<1.:return
    _fraction-=1.
    if at>=duration-.00001:
        if not _hold:
            replay()
        else:
            # Remain in full stride. Wrap by an integer grid interval so that
            # the floor passes the camera continuously even after long idles.
            if absf(runner.position.z)>22. or absf(runner.position.x)>18.:
                runner.position-=Vector3(roundf(runner.position.x),0.,roundf(runner.position.z))
                _snap=true
            at=_tape[-2][0]
    if not isolated.is_empty():
        _part_pose()
        at+=dt
        _frame(dt)
        return
    var enter:=at<=.00001
    while _step+1<_tape.size() and at>=_tape[_step][0]-.00001:
        _step+=1
        enter=true
    var part:Array=_tape[_step]
    if enter and part[1]==KEY_L:
        runner._yaw=PI*.66
    runner._key=part[1] if enter and part[1]!=KEY_L else 0
    runner._drive(dt,part[2],part[3],part[4],false,part[5])
    at+=dt
    _frame(dt)

func reset_view() -> void:
    yaw=1.24
    pitch=.125
    zoom=1.
    _frame(0.)

func _frame(dt:float) -> void:
    var air:=family in FLIGHT
    var low:=family in ["crawl","sneak"]
    var height:=runner.body_scale
    var long_tail:=Avatar.with_tail and profile=="dragonkin"
    var h:=1.46 if family in ["front","links"] and long_tail else 1.22 if air else .82 if low else .94
    # The selected launch may replace a lower base take. Frame the higher
    # of the two before the first tick, also covering a clearance fallback.
    var high_launch:bool=runner.choices.selected.jump=="company" or runner.choices.cells.sources.get("jump/takeoff")=="company"
    var jumping:bool=high_launch and (family in ["jump","air"] or family=="links" and mode>=3 and runner.choices.chained)
    if jumping:h=1.51
    var anchor:=runner.position
    var hips:=_sk.to_global(_sk.get_bone_global_pose(_hips).origin)
    anchor.x=lerpf(anchor.x,hips.x,.72)
    anchor.z=lerpf(anchor.z,hips.z,.72)
    var pad:=0. if jumping else _headroom
    anchor.y=h*height+pad*.5
    if not isolated.is_empty():
        var low_y:=INF
        var high_y:=-INF
        for idx in range(1,_sk.get_bone_count()):
            var y:=_sk.to_global(_sk.get_bone_global_pose(idx).origin).y
            low_y=minf(low_y,y)
            high_y=maxf(high_y,y)
        anchor.y=(low_y+high_y)*.5
    if family=="crawl" and runner._pose==runner.PRONE:
        anchor.y=.47*height
    if _snap:
        _look=anchor
        _snap=false
    elif dt>0.:
        _look=_look.lerp(anchor,1.-exp(-27.*dt))
    var span:=3.04 if air else 2.82 if low or family in ["roll","prone"] else 2.49
    if long_tail and family in ["front","roll","links"]:
        span=3.48 if family!="roll" else 3.22
    if jumping:span=maxf(span,3.62)
    if not isolated.is_empty():span=3.55
    camera.size=(span*height+pad)/zoom
    camera.position=_look+Vector3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch))*6.
    camera.look_at(_look)
    floor_mat.set_shader_parameter("center",Vector2(_look.x,_look.z))
