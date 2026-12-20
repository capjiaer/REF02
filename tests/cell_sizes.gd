extends "preview.gd"
## Verify the phase, pose framing and source bounds at the user's actual
## height, including the opposite base preset. A taller jump may otherwise
## be framed with the lower take's camera.
const HEIGHTS:=[0,120,135,150,165,180]
const GROUPS:={"frontflip":["tuck","scissor"],"jump":["company","local"]}
var solo_count:=0
var assembly_count:=0
var in_view:=PackedInt32Array()
var stature:=0
var outside:=0
var margin:=INF

func framed() -> bool:
    var sk:Skeleton3D=pr._sk
    for i in in_view:
        var p:Vector2=pr.camera.unproject_position(sk.to_global(sk.get_bone_global_pose(i).origin))
        margin=minf(margin,minf(minf(p.x,p.y),minf(pr.size.x-p.x,pr.size.y-p.y)))
        if not p.is_finite() or p.x<0. or p.x>pr.size.x or p.y<0. or p.y>pr.size.y:return false
    return true

func watch(tag:String,solo:Dictionary={}) -> Array:
    var sequence:=[]
    var first:=-1
    var fallback:=""
    var runner=pr.runner
    for i in int(pr.duration/dt):
        pr.advance(dt)
        if first<0 and not framed():first=i
        var clip:String=runner._anim.current_animation
        var time:float=runner._anim.current_animation_position
        if not solo.is_empty():
            # At the held end of a non-looping take the player clears
            # current_animation but retains the assigned clip and last pose.
            var held:bool=clip.is_empty() and runner._anim.assigned_animation==solo.clip and absf(time*60.-solo.limit+1.)<=.001
            expect((clip==solo.clip or held) and time*60.>=solo.first-.001 and time*60.<solo.limit-.999,tag+" 越界")
            continue
        var cell:Dictionary=runner.choices.cells.at(clip,time)
        if runner.assembly.decision.has("fallback"):fallback=runner.assembly.decision.fallback
        if cell.is_empty() or cell.cell=="whole":continue
        var id:String=runner.choices.cells.library.per_clip[clip][cell.cell]
        if not runner.assembly.current.is_empty():id=runner.assembly.current.id
        if sequence.is_empty() or sequence.back()!=id:sequence.append(id)
    expect(first==-1,tag+" 骨架出框 @"+str(first))
    if first>=0:outside+=1
    expect(fallback.is_empty(),tag+" "+fallback)
    return sequence

func checks_for_size():
    var label:="%s %d "%[pr.profile,stature]
    var book=menu.cell_panel.book
    in_view.clear()
    for i in pr._sk.get_bone_count():
        if pr.Avatar.with_tail or not pr._sk.get_bone_name(i).begins_with("tail"):in_view.append(i)
    var parts=menu.parts
    parts.choose(2)
    for kind in book.units.size():
        parts.kind=kind
        var ids:Array=parts.items()
        for i in ids.size():
            parts.cursor=i
            menu._sync()
            var item:Dictionary=book.library.parts[ids[i]]
            expect(pr.isolated==item,label+"预览来源不符")
            watch(label+item.id,item)
            solo_count+=1
    for action in GROUPS:
        parts.choose(0 if action=="frontflip" else 1)
        for owner in 2:
            menu.draft[parts.family()]=GROUPS[action][owner]
            for mask in 8:
                var wanted:=[]
                book.restore_sources({})
                for i in 3:
                    var role:String=parts.roles()[i]
                    if mask&(1<<i):book.set_source(action,role,GROUPS[action][1-owner])
                    wanted.append(parts.for_role(menu.draft,role).id)
                menu._sync()
                var tag:=label+"%s %d %d"%[action,owner,mask]
                var seen:=watch(tag)
                expect(seen==wanted,tag+" 实播 "+str(seen)+" 预期 "+str(wanted))
                assembly_count+=1

func run():
    scene=load("res://main.tscn").instantiate()
    root.add_child(scene)
    a=scene.get_node("Runner")
    a.set_physics_process(false)
    menu=scene.motion_menu
    menu.set_physics_process(false)
    pr=menu.preview
    a.choices.read_local(path)
    await physics_frame
    await physics_frame
    for person in 3:
        if person:key(KEY_T)
        for cm in HEIGHTS:
            stature=cm
            a.reset_player(1)
            for t in 18:a._drive(dt,0,0,false)
            expect(a.fit.set_at_rest(a,.01*cm),"切换身高失败")
            var original:Vector3=a.global_position
            key(KEY_F4)
            key(KEY_5)
            expect(pr.runner.fit.height==a.fit.height and pr.profile==a._model.get_meta("profile"),"预览体型不匹配")
            checks_for_size()
            key(KEY_ESCAPE)
            expect(original==a.global_position and a.choices.cells.sources.is_empty() and not FileAccess.file_exists(path),"预览污染操作角色")
            print("PART_SIZE ",pr.profile," ",cm," solo=",solo_count," chains=",assembly_count," margin=",margin," outside=",outside," errors=",bad)
            await physics_frame
    expect(solo_count==1458 and assembly_count==576,"子动作预览组合不全")
    if bad==0:print("PART_SIZE_OK solo=",solo_count," chains=",assembly_count," checks=",cases)
    quit(int(bad>0))
