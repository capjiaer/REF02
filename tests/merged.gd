extends SceneTree
## Verify the combined controller against the original jump trajectory, not
## just an expected clip name. Drive real collision shapes at each physics rate.
var scene
var actor
var player:AnimationPlayer
var hz:=60
var dt:=1./60.
var id:=""
var errors:=0
var cases:=0

func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    if not args.is_empty():
        hz=int(args[0])
    dt=1./hz
    Engine.physics_ticks_per_second=hz
    _run.call_deferred()

func check(ok:bool,why:String) -> void:
    if ok:
        return
    if errors<14:
        push_error("%s %d Hz  %s"%[id,hz,why])
    errors+=1

func step(key:=0,x:=0,z:=0,sprint:=false,grip:=false,jog:=false) -> void:
    actor._key=key
    actor._drive(dt,x,z,sprint,grip,jog)

func go(seconds:float,x:=0,z:=0,sprint:=false,jog:=false) -> void:
    for i in roundi(seconds*hz):
        step(0,x,z,sprint,false,jog)

func reset(lane:=0) -> void:
    actor.footwork.enabled=false
    actor.reset_player(lane)
    go(.10)
    check(actor.is_on_floor(),"重置后未着地")

var launch_from:=Vector3.ZERO

func jump(gear:int,key:int,delay:float,late:=false) -> PackedVector3Array:
    reset()
    var z:=-1 if gear>0 else 0
    var sprint:=gear==2
    go(.49,0,z,sprint)
    launch_from=actor.global_position
    step(KEY_SPACE,0,z,sprint)
    var path:=PackedVector3Array()
    var sent:=false
    var linked:=false
    var inverted:=false
    var duplicate:=false
    var rig:Skeleton3D=scene.skeleton
    var head:=rig.find_bone(&"head")
    var hip:=rig.find_bone(&"pelvis")
    for i in hz*2:
        var press:=0
        if key and not sent and actor._air_time+1e-5>=delay:
            press=key
            sent=true
        elif actor.air_link.active and not duplicate and actor.air_link.elapsed>.08:
            press=KEY_Q if key==KEY_E else KEY_E
            duplicate=true
        step(press,0,z,sprint)
        if actor.air_link.active:
            linked=true
            var k:String=actor.air_link.clip
            check(k.begins_with("ref_061") if key==KEY_Q else k=="backflip","空中改向或重复触发 "+k)
            if rig.get_bone_global_pose(head).origin.y<rig.get_bone_global_pose(hip).origin.y-.21:
                inverted=true
        if not actor.is_on_floor():
            path.append(actor.global_position)
        elif not path.is_empty():
            path.append(actor.global_position)
            break
    check(not path.is_empty() and actor.is_on_floor(),"跳跃未完成")
    check((linked and inverted and duplicate) if key and not late else not linked,
          "跳接异常 %d / %d / %.3f，连接 %s 倒置 %s"%[gear,key,delay,linked,inverted])
    check(not actor.air_link.active and not actor.air_link.armed,"落地后空中状态残留")
    go(.18,0,z,sprint)
    check(actor._action==&"","拒绝或重复的按键在落地后又触发")
    cases+=1
    return path

func flights() -> void:
    for gear in 3:
        var base:=jump(gear,0,.0)
        for key:int in [KEY_Q,KEY_E]:
            for delay:float in [0.,.10,.16,.51]:
                var path:=jump(gear,key,delay,delay>.4)
                check(base.size()==path.size(),"改变了触地帧 %d / %d"%[base.size(),path.size()])
                var worst:=0.
                for i in mini(path.size(),base.size()):
                    var change:=path[i]-base[i]
                    # Only the accepted front turn gains horizontal reach.
                    if key==KEY_Q and delay<.4:change.z=0.
                    worst=maxf(worst,change.length())
                if key==KEY_Q and delay<.4:
                    var expected:float=(launch_from.z-base[-1].z)*.20 if gear>0 else .38*actor.body_scale
                    check(absf(base[-1].z-path[-1].z-expected)<.004,"跳接没有正确增程 "+str([gear,delay,base[-1],path[-1],expected]))
                check(worst<.003,"跳跃轨迹偏移 %.4f m，档位 %d，键 %d"%[worst,gear,key])

func moves() -> void:
    for pair in [[KEY_Y,-1,"ref_056"],[KEY_Y,1,"ref_057"],[KEY_X,-1,"ref_058"],[KEY_X,1,"ref_059"],[KEY_N,0,"ref_slide"],[KEY_V,0,"ref_065"]]:
        reset()
        actor.footwork.enabled=pair[0]==KEY_X
        if pair[0]==KEY_V:
            step(KEY_C)
            go(.6)
        var origin:Vector3=actor.position
        step(pair[0],pair[1])
        check(actor._action==pair[2],"未启动 "+pair[2]+" "+actor.hint)
        go(2.1)
        var target:Vector3=player.get_animation(pair[2]).get_meta("trajectory")[-1]
        if pair[0]==KEY_X:
            var p:PackedVector3Array=player.get_animation(pair[2]).get_meta("trajectory")
            var side:Dictionary=actor.choices.cells.turn_span(pair[2])
            var ref:PackedVector3Array=player.get_animation(&"ref_044").get_meta("trajectory")
            var back:Dictionary=actor.choices.cells.turn_span(&"ref_044")
            target.x+=signf(target.x)*(absf(ref[back.limit].z-ref[back.first].z)-absf(p[side.limit].x-p[side.first].x))
        var local:Vector3=Basis(Vector3.UP,PI)*(actor.position-origin)
        check(local.distance_to(target)<.012,"位移不正确 "+pair[2]+" "+str(local))
        check(actor._action==&"" and actor.is_on_floor(),"未正常回到地面 "+pair[2])
        check(actor._pose==(actor.DUCK if pair[0]==KEY_V else actor.HEIGHT),"结束姿态不对 "+pair[2])
        cases+=1
    reset()
    actor.footwork.enabled=true
    for item in [[-1,-1,"ref_006"],[1,-1,"ref_007"],[-1,1,"ref_008"],[1,1,"ref_009"]]:
        go(.45,item[0],item[1])
        check(player.current_animation==item[2] and actor._facing.z<-.99,"未选择斜向步态 "+item[2])
    go(.3)
    step(KEY_Z)
    go(1.7)
    check(player.current_animation=="ref_027","未接俯卧待机")
    for sign_x in [-1,1]:
        go(.55,sign_x)
        check(player.current_animation==("ref_030" if sign_x<0 else "ref_031") and actor._facing.z<-.99,"横向匍匐错误")
    reset()
    go(.71,0,-1,false,true)
    check(player.current_animation=="ref_060" and absf(actor.speed_mps-3.16)<.025,"自然慢跑速度错误")
    reset()
    step(KEY_G,0,0,true)
    check(actor._action=="ref_055","舞步未播放")
    step(0,0,-1)
    check(actor._action==&"","舞步打断失败")
    reset(5)
    step(KEY_N)
    check(actor._action==&"","墙顶缺少支撑时仍可滑铲")

func course() -> void:
    reset(6)
    var panel=actor.practice
    check("抓墙" in actor.hint,"6 号墙没有提示 "+actor.hint)
    step(KEY_F)
    check(actor._action=="ref_036","抓墙启动失败 "+str(actor.position))
    go(.80)
    check(panel.active and player.current_animation=="ref_035","未挂墙 "+str(player.current_animation))
    var first:Vector3=actor.position
    for entry in [[0,-1,"ref_038"],[-1,0,"ref_040"],[1,0,"ref_041"],[0,1,"ref_039"]]:
        var origin:Vector3=actor.position
        go(.46 if entry[1]!=1 else .22,entry[0],entry[1])
        var d:Vector3=actor.position-origin
        check(player.current_animation==entry[2] and d.dot(Vector3(entry[0],-entry[1],0))>.18,
              "攀墙方向错误 "+entry[2]+" "+str(d))
    check(absf(actor.position.z-first.z)<.004,"攀爬时远离或进入墙体")
    go(2.5,-1,-1)
    check(actor.position.x>=28.65 and actor.position.y<=3.18,"超出墙边")
    go(.7,0,-1)
    check(actor.position.y>=2.75 and actor.position.y<=3.18,"上沿界限错误")
    step(KEY_F)
    check(actor._action=="ref_037","松手未生效")
    go(1.85)
    check(not panel.active and actor.is_on_floor() and actor.position.z>.62,"离墙落地失败 "+str(actor.position))
    cases+=1
    reset(6)
    step(KEY_F)
    go(.85,0,-1)
    go(.88,0,1)
    go(.55)
    check(not panel.active and actor.is_on_floor(),"下攀落地失败")
    reset(6)
    step(KEY_F)
    go(1.28,0,-1)
    step(KEY_SPACE)
    check(not panel.active and actor.velocity.y>3.,"蹬离失效")
    go(1.74)
    check(actor.is_on_floor() and actor.position.z>.86,"蹬离后未着地")
    cases+=2
    for lane in [7,8]:
        reset(lane)
        step(KEY_F)
        check(not panel.active,"原地误触踏墙")
        go(.40,0,-1,true)
        step(KEY_F,0,-1,true)
        var initial:Vector3=actor.global_position
        go(.45,0,-1,true)
        check(actor._action==("ref_049" if lane==7 else "ref_050"),"踏墙跑方向错误 "+actor._action+" "+actor.hint)
        check(actor.position.y>.75 and actor.position.z<initial.z-1.66,"未真实沿墙跑")
        step(KEY_SPACE,0,-1,true)
        check(actor._action==("ref_051" if lane==7 else "ref_052"),"踏墙跳方向错误 "+actor._action)
        go(.52)
        check(actor.position.y>1.68 and (actor.position.x-initial.x)*(1 if lane==7 else -1)>1.50,"跳墙轨迹错误 "+str(actor.position))
        go(1.34)
        check(not panel.active and actor._action==&"" and actor.is_on_floor(),"跳墙未落地")
        reset(lane)
        go(.48,0,-1,true)
        step(KEY_F,0,-1,true)
        go(1.40,0,-1,true)
        go(.6)
        check(not panel.active and actor.is_on_floor(),"直接跑下墙失败 "+str(actor.position))
        cases+=2
    reset(9)
    step(KEY_F)
    check(actor._action=="ref_062","跨步启动失败 "+str(actor.position))
    go(1.13)
    check(not panel.active and actor.is_on_floor() and absf(actor.position.y-.50)<.008 and actor.position.z<-.83,
          "低台结束位置错误 "+str(actor.position))
    reset(6)
    step(KEY_F)
    go(.21)
    reset(9)
    check(not panel.active and actor._action==&"","重置后残留挂墙状态")
    actor.position+=Vector3.RIGHT*2.29
    step(KEY_F)
    check(not panel.active,"边缘支撑不足仍允许跨步")
    cases+=3

func safeguards() -> void:
    # Obstruction on the far side of the shoulder. An ordinary jump fits,
    # but the sweep of an inverted character does not.
    reset()
    var barrier:=StaticBody3D.new()
    var item:=CollisionShape3D.new()
    var bounds:=BoxShape3D.new()
    bounds.size=Vector3(.12,1.9,.70)
    item.shape=bounds
    barrier.add_child(item)
    barrier.position=actor.position+Vector3(.72,1.25,0)
    scene.add_child(barrier)
    step(KEY_SPACE)
    for i in hz:
        step()
        if actor._air_time>.06:
            break
    check(actor._air_time>.05,"狭道中普通起跳未生效")
    step(KEY_Q)
    check(not actor.air_link.active and "空间不足" in actor.air_link.reason,"没有拒绝横向空间不足的空翻")
    go(1.36)
    check(actor.is_on_floor() and actor._action==&"","拒绝空翻后没有正常落地")
    barrier.free()
    reset()
    step(KEY_SPACE)
    for i in hz:
        step()
        if actor._air_time>.05:
            break
    step(KEY_E)
    check(actor.air_link.active,"空中检查未进入后翻")
    var position:Vector3=actor.global_position
    var old:float=actor.air_link.elapsed
    actor.freeze(true)
    actor._physics_process(dt)
    check(position==actor.global_position and old==actor.air_link.elapsed,"暂停改变空中状态")
    actor.freeze(false)
    reset(6)
    check(not actor.air_link.active and not actor.air_link.armed,"复位后仍保留空翻")
    step(KEY_F)
    go(.84)
    var index:int=scene.profile
    var old_at:float=actor._anim.current_animation_position
    check(scene.choose((index+1)%3),"挂墙时换体型失败")
    check(actor.practice.active and actor._anim.current_animation=="ref_035" and absf(actor._anim.current_animation_position-old_at)<.001,
          "挂墙切换时钟错误")
    go(.24)
    check(absf(actor.position.z-actor.practice.CLIMB_GAP*actor.body_scale)<.003,"换模后墙距没有更新")
    check(scene.choose(index),"换回体型失败")
    player=actor._anim
    reset()
    cases+=3

func _run() -> void:
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    actor=scene.get_node("Runner")
    actor.set_physics_process(false)
    await physics_frame
    await physics_frame
    for i in 3:
        if i and not scene.choose(i):
            quit(1)
            return
        player=actor._anim
        id=scene.body.get_meta("profile")
        moves()
        flights()
        course()
        safeguards()
        print("MERGED ",id," ",hz," Hz errors=",errors)
    print("MERGED_OK cases=",cases if not errors else 0," errors=",errors)
    quit(1 if errors else 0)
