extends SkeletonModifier3D
# Lock only the active support point. Restore the recorded ankle orientation
# after the solver so the toe can roll naturally as the heel lifts.
class Finish extends SkeletonModifier3D:
    var plant: SkeletonModifier3D
    func _process_modification_with_delta(_delta: float) -> void:
        if is_instance_valid(plant): plant.finish(get_skeleton())

var actor: CharacterBody3D
var legs := []
var iks := []
var targets := []
var poles := []
var index := -1
var basis_in := Basis.IDENTITY
var raw_error := 0.0
var locked_error := 0.0
var toe_world := Vector3.ZERO
var live_weight := 0.0
var anchor := Vector3.ZERO

func bind(character: CharacterBody3D) -> void:
    actor=character
    var sk: Skeleton3D=actor.skeleton
    sk.add_child(self)
    for side in ["l","r"]:
        var chain := []
        for label in ["thigh_","calf_","foot_","ball_"]:
            chain.append(sk.find_bone(label+side))
        legs.append(chain)
        var target := Node3D.new()
        var pole := Node3D.new()
        var ik := TwoBoneIK3D.new()
        target.name="PlantTarget_"+side
        pole.name="KneePole_"+side
        ik.name="PlantIK_"+side
        ik.influence=0
        sk.add_child(target)
        sk.add_child(pole)
        sk.add_child(ik)
        ik.setting_count=1
        ik.set_root_bone(0,chain[0])
        ik.set_middle_bone(0,chain[1])
        ik.set_end_bone(0,chain[2])
        ik.set_target_node(0,ik.get_path_to(target))
        ik.set_pole_node(0,ik.get_path_to(pole))
        ik.set_pole_direction(0,SECONDARY_DIRECTION_NONE)
        iks.append(ik)
        poles.append(pole)
        targets.append(target)
    var finish_pass:=Finish.new()
    finish_pass.name="AnkleOrientation"
    finish_pass.plant=self
    sk.add_child(finish_pass)

func _process_modification_with_delta(_delta: float) -> void:
    if not is_instance_valid(actor) or iks.size()!=2:return
    for ik in iks: ik.influence=0
    stair_active[0]=false
    stair_active[1]=false
    index=actor.foot_side
    live_weight=actor.foot_weight
    if actor.action==&"SneakRoll":
        preload("res://library/fit/roll_support.gd").apply(get_skeleton(),actor,legs)
        return
    if index<0 or live_weight<.001:
        _stair_feet(get_skeleton(),_delta)
        return
    var sk:=get_skeleton()
    var c: Array=legs[index]
    var thigh:=sk.get_bone_global_pose(c[0]).origin
    var knee:=sk.get_bone_global_pose(c[1]).origin
    var ankle:=sk.get_bone_global_pose(c[2])
    var toe:=sk.get_bone_global_pose(c[3]).origin
    var offset:=sk.to_local(actor.foot_anchor)-toe
    offset.y=0
    raw_error=offset.length()*actor.fit.factor
    anchor=actor.foot_anchor
    if actor._landing_plant:
        # Maintain clearance at both ends of the rolling foot during
        # the crossfade. Keep the ankle rotation from the source gait.
        var floor_y:=sk.to_local(actor.position).y
        var lift:=maxf(floor_y+.020-toe.y,floor_y+.058-ankle.origin.y)
        offset.y=maxf(0.,lift)
    var target:=ankle.origin+offset
    var reach: float=actor.fit.leg-.003
    var adjust: Vector3=(target-thigh)-(target-thigh).limit_length(reach)
    adjust=adjust.limit_length(.115)*live_weight
    if adjust.length()>.0001:
        var hip:=sk.get_bone_global_pose(actor.fit.pelvis)
        hip.origin+=adjust
        sk.set_bone_global_pose(actor.fit.pelvis,hip)
    basis_in=ankle.basis
    var axis:=(target-thigh).normalized()
    var pole:=(knee-thigh).slide(axis)
    if pole.length()<.0005: pole=Vector3.BACK
    targets[index].position=target
    poles[index].position=knee+adjust+pole.normalized()*.24
    iks[index].influence=live_weight

func finish(sk: Skeleton3D) -> void:
    for side in 2:
        if not stair_active[side]:continue
        var idx:int=legs[side][2]
        var foot:=sk.get_bone_global_pose(idx)
        foot.basis=stair_basis[side]
        sk.set_bone_global_pose(idx,foot)
    if index<0 or live_weight<.001:return
    var c: Array=legs[index]
    var ankle:=sk.get_bone_global_pose(c[2])
    ankle.basis=basis_in
    sk.set_bone_global_pose(c[2],ankle)
    toe_world=sk.to_global(sk.get_bone_global_pose(c[3]).origin)
    locked_error=Vector2(toe_world.x-anchor.x,toe_world.z-anchor.z).length()

# A foot approaching a riser must start lifting before the body capsule
# crosses the step. Use the existing leg solvers in unoccupied frames.
var stair_basis:=[Basis.IDENTITY,Basis.IDENTITY]
var stair_active:=[false,false]
var stair_lift:=[0.,0.]
var assisted_steps:=0
func _stair_feet(sk:Skeleton3D,dt:float):
    if actor.action!=&"" or actor.stance!=0 or not (actor.is_on_floor() or actor.stairs.supported):
        stair_lift=[0.,0.]
        return
    var f:float=actor.fit.factor
    var moving:=actor.get_real_velocity().slide(Vector3.UP)
    var dir:=moving.normalized()
    var moving_fast:=moving.length()>2.
    var terrain_limit:float=actor.tuning.get_value("Run" if moving_fast else "Walk","step_height")
    for i in 2:
        var c:Array=legs[i]
        var thigh:=sk.get_bone_global_pose(c[0]).origin
        var knee:=sk.get_bone_global_pose(c[1]).origin
        var foot:=sk.get_bone_global_pose(c[2])
        var toe:=sk.to_global(sk.get_bone_global_pose(c[3]).origin)
        var ankle:=sk.to_global(foot.origin)
        var need:=0.
        var offset:=actor.position.y
        for k in 3:
            var sample_at:Vector3=ankle if k==0 else toe
            if k==2:
                if moving.length()<.2:continue
                sample_at+=dir*minf(.235*f,.081*moving.length()+.075*f)
            sample_at.y=offset
            var probe:Dictionary=actor.terrain.ground(actor,sample_at,terrain_limit+.05,.10)
            if probe.is_empty():continue
            var h:float=probe.position.y
            if h-offset>terrain_limit+.001:continue
            if absf(h-offset)<.035 and absf(actor.stairs.visual)<.004:continue
            var lift:=h+(.074 if k==0 else .026)*f-(ankle.y if k==0 else toe.y)
            if k==2:lift*=.47
            need=maxf(need,lift)
        var amount:=move_toward(float(stair_lift[i]),clampf(need,0.,.48*f),dt*(6.0 if moving_fast else 3.8))
        stair_lift[i]=amount
        if amount<.001:continue
        stair_active[i]=true
        assisted_steps+=1
        stair_basis[i]=foot.basis
        var target:=foot.origin+Vector3.UP*amount/f
        var axis:=(target-thigh).normalized()
        var pole:=(knee-thigh).slide(axis)
        if pole.length()<.004:pole=Vector3.BACK
        targets[i].position=target
        poles[i].position=knee+pole.normalized()*.30
        iks[i].influence=1.
