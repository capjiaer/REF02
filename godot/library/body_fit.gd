extends RefCounted
## The five office sizes are a proportion-preserving test on each fitted
## skeleton. The imported skeleton and its animation resources remain shared.
const SIZE=preload("res://library/links/measurements.gd")
var sizing:=SIZE.new()
var native:=1.68
var override_m:=0.
var height:=1.68
var ratio:=1.

func bind(a,base:float) -> void:
    native=base
    apply(a,override_m)

func apply(a,meters:float) -> void:
    override_m=meters
    height=meters if meters>0. else native
    ratio=height/native
    a.body_scale=height/sizing.reference_height
    a._model.scale=Vector3.ONE*ratio
    a._probe.radius=(a.RADIUS-.008)*ratio
    a._set_height(a._pose)
    var library:AnimationLibrary=a._anim.get_animation_library(&"")
    a._reach=library.get_meta("reach").duplicate()
    for key in a._reach:
        a._reach[key]*=ratio
    a.surfaces.size_factor=ratio
    a._sole.ratio=ratio

func standing(reference:float,meters:float=-1.) -> float:
    var proposed:=override_m if meters<0. else meters
    if proposed<=0.:return reference
    # The crown moves above its neutral height over the stride. Reserve at
    # least the vertical clearance used by the stand-up sweep.
    return maxf(reference*proposed/native,proposed+.035)

func set_at_rest(a,meters:float) -> bool:
    if not a.office or not a.is_on_floor() or a._action!=&"" or a._takeoff>0. or a._landing>0. or a._pose!=a.HEIGHT or a.speed_mps>.04 or a.frozen:
        return false
    if meters!=0. and (meters<1.20 or meters>1.80):return false
    var old:=override_m
    var factor:float=(meters if meters>0. else native)/native
    # Check before enlarging, including a lintel just above the head.
    var shape:=CapsuleShape3D.new()
    shape.radius=a.RADIUS*factor
    shape.height=standing(a.HEIGHT,meters)-.025
    var q:=PhysicsShapeQueryParameters3D.new()
    q.transform=Transform3D(Basis.IDENTITY,a.global_position+Vector3.UP*(shape.height*.5+.025))
    q.shape=shape
    q.collision_mask=a.collision_mask
    q.exclude=[a.get_rid()]
    if not a.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty():return false
    if is_equal_approx(old,meters):return true
    apply(a,meters)
    a.recent.reset(a._anim.get_parent() as Skeleton3D)
    a._sole.reset_pose(a._model)
    return true

func cycle(a,step:int) -> bool:
    var target:=0.
    if step!=0:
        var index:=sizing.heights.find(override_m)
        if index<0:
            index=-1 if step>0 else 0
        target=sizing.heights[posmod(index+step,sizing.heights.size())]
    return set_at_rest(a,target)

func label() -> String:
    return "%.0f cm"%[height*100.] if override_m>0. else "%.1f cm"%[native*100.]
