extends "course_driver.gd"
## Exercise the render clock independently of the physics driver.
var cam:Camera3D
var trace:=false
var samples:=0

func _sample(step:int):
    var pos:Vector3=a.global_position
    var facing:Vector3=a._facing
    var elapsed:float=a._elapsed
    a._process(dt)
    expect(a.global_position==pos and a._facing==facing and a._elapsed==elapsed,"更新镜头时改变了角色或动作时间")
    expect(cam.global_transform.is_finite(),"镜头发生非有限变换")
    if a.mountain:
        var eye:=cam.global_position
        expect(eye.y>=a.mountain.level(eye.x,eye.z)+.179,"山地镜头埋入地形")
    if trace:
        var values:=[step,a.station,a._yaw,a._anim.current_animation,a._anim.current_animation_position]
        for v:Vector3 in [pos,cam.global_position,cam.global_basis.x,cam.global_basis.y,cam.global_basis.z]:
            values.append_array([v.x,v.y,v.z])
        print("VIEW ",JSON.stringify(values,"",true,true))
    samples+=1

func _exercise(lane:int,cmd:int):
    start(lane,"view_%s"%cmd,false)
    hold(.12)
    var yaw:float=a._yaw
    for frame in roundi(1.75*hz):
        tick(cmd if frame==0 else 0)
        a.recent.record(a,dt)
        if frame==3:a._rotate_view(Vector2(142.,81.))
        if frame==10:a._rotate_view(Vector2(-287.,-670.))
        _sample(frame)
    expect(not is_equal_approx(yaw,a._yaw),"环视没有响应")
    a.freeze(true)
    var prior:float=a._yaw
    var before:=cam.global_transform
    a._rotate_view(Vector2(216.,83.))
    key(KEY_COMMA)
    for i in 6:_sample(i)
    expect(prior==a._yaw and not cam.global_transform.is_equal_approx(before),"暂停环视修改了游戏朝向或镜头没移动")
    expect(a.recent.offset>0,"暂停后无法回看")
    a.freeze(false)
    expect(a.recent.offset==0,"回看没有回到实时画面")

func run():
    trace="--trace" in OS.get_cmdline_user_args()
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    cam=a.get_node("FollowCamera")
    a.set_physics_process(false)
    a.set_process(false)
    await physics_frame
    await physics_frame
    a.choices.company()
    expect(a.mountain!=null and not a.has_mouse_look(),"后台测试场地或鼠标状态错误")
    for site in [[KEY_7,21],[KEY_F8,31],[KEY_BRACKETRIGHT,32]]:
        key(site[0],true)
        expect(a.station==site[1],"Shift 站位错位")
        key(KEY_0)
        expect(a.station==site[1],"重试没有保留站位")
        _sample(0)
    _exercise(10,KEY_Q)
    _exercise(21,KEY_X)
    scene.switch_course()
    await physics_frame
    expect(a.office and not a.mountain,"未切换到庭院")
    _exercise(1,KEY_E)
    scene.switch_course()
    await physics_frame
    expect(not a.office and not a.mountain,"未切换到本地场")
    _exercise(2,KEY_SPACE)
    print("VIEW_CONTRACT hz=",hz," samples=",samples," errors=",errors)
    if not errors:print("OFFICE_OK hz=",hz," checks=",checks)
    quit(int(errors>0))
