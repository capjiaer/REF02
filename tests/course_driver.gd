extends SceneTree
## Common driver for timed controller tests. Live-input suites override run()
## and send keys to the viewport without ever calling _drive themselves.
const PoseCapture=preload("pose_capture.gd")
var scene
var a
var hz:=60
var dt:=1./60.
var id:=""
var label:=""
var seen:={}
var errors:=0
var checks:=0
var save:=false
var folder:=""
var sk:Skeleton3D
var recorder:=PoseCapture.new()

func _initialize():
    for arg in OS.get_cmdline_user_args():
        if arg.is_valid_int():hz=int(arg)
        if arg=="skin":save=true
    Engine.physics_ticks_per_second=hz
    dt=1./hz
    run.call_deferred()

func expect(ok:bool,why:String):
    checks+=1
    if ok:return
    if errors<18:push_error("%s %s station=%s %s %s | %s | %s"%( [id,label,a.station,why,a.position,seen.keys(),a.surfaces.failed_at] ))
    errors+=1

func key(code:int,shift:=false):
    for press in [true,false]:
        var event:=InputEventKey.new()
        event.keycode=code
        event.physical_keycode=code
        event.shift_pressed=shift
        event.pressed=press
        root.push_input(event,true)

func tick(k:=0,z:=0,s:=false,x:=0,grab:=false,jog:=false):
    a._key=k
    a._drive(dt,x,z,s,grab,jog)
    var name:String=a._anim.current_animation
    seen[name]=true
    if recorder.stream:recorder.sample(sk,a._anim)

func hold(seconds:float,z:=0,s:=false):
    for i in roundi(seconds*hz):tick(0,z,s)

func stop():
    recorder.close()

func start(lane:int,episode:String,record:=true):
    stop()
    a.reset_player(lane)
    label=episode
    hold(.08)
    seen.clear()
    if not save or not record:return
    capture(episode)

func bind_capture():
    if save:recorder.prepare(sk,folder,id)

func capture(episode:String):
    recorder.begin(episode,hz,a.fit)

func real_course():
    assert(false,"实现 real_course() 或 run()")

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    if not a.office:scene.switch_course()
    await physics_frame
    await physics_frame
    folder=ProjectSettings.globalize_path("res://../build/validation").simplify_path()
    if save:DirAccess.make_dir_recursive_absolute(folder)
    for i in 3:
        if i:scene.choose(i)
        id=scene.body.get_meta("profile")
        sk=scene.skeleton
        bind_capture()
        real_course()
    for j in 2:
        key(KEY_F5)
        await process_frame
        await physics_frame
        expect(a.office==(j==1),"F5 切换失败")
        hold(.09)
        expect(a.is_on_floor() and a.choices.selected==a.choices.COMPANY and not a.practice.active and not a.surfaces.active,"切换后角色状态")
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
