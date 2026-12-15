extends SceneTree
var bad := 0
func _initialize():
    call_deferred("test")

func verify(ok: bool, message: String):
    if not ok:
        bad+=1
        push_error(message)

func test():
    for key in ["humanoid","quadruped"]:
        var profile = load("res://library/profiles/"+key+".tres")
        for dressed in [false,true]:
            var node: Node3D = profile.new_model(dressed)
            root.add_child(node)
            var sk := node.get_node("Skeleton3D") as Skeleton3D
            var player := node.get_node("AnimationPlayer") as AnimationPlayer
            var surfaces := node.find_children("*","MeshInstance3D",true,false)
            verify((surfaces.size()>0)==dressed, key+" skin state")
            for intent in ["Idle","Walk","Run"]:
                verify(profile.supports(intent),key+" missing "+intent)
            for surface in surfaces:
                verify(surface.get_node(surface.skeleton)==sk,key+" wrong bind node")
                for i in surface.skin.get_bind_count():
                    verify(sk.find_bone(surface.skin.get_bind_name(i))>=0, key+" unknown skin binding")
            var tracks := 0
            var moved := 0
            for intent in profile.actions:
                verify(profile.supports(intent),key+" missing "+str(intent))
            if key=="humanoid":
                for intent in ["FrontFlip","FrontFlipB","BackFlip"]:
                    verify(player.has_animation(str(profile.resolve(intent))+"_R"),"missing mirror "+intent)
                verify(profile.flow.get_animation_list().size()==4,"four running front flips")
                var base=load("res://library/base/height_presets.tres")
                for height in base.rows:
                    var row:Dictionary=base.rows[height]
                    for intent in profile.actions:
                        verify(row.rates.has(intent) and row.rates[intent]>0,"rate "+height+" "+str(intent))
                        verify(row.bindings.has(intent) and player.has_animation(row.bindings[intent]),"binding "+height+" "+str(intent))
            for intent in player.get_animation_list():
                var a: StringName = intent
                verify(player.has_animation(a),key+" missing "+str(a))
                var motion := player.get_animation(a)
                for i in motion.get_track_count():
                    var path:=motion.track_get_path(i)
                    verify(node.get_node_or_null(NodePath(path.get_concatenated_names()))==sk,key+" "+str(path))
                    verify(sk.find_bone(path.get_subname(0))>=0,key+" bone "+str(path))
                    tracks+=1
                player.play(a,0.0)
                player.seek(0.0,true)
                var first: Array[Transform3D] = []
                for i in sk.get_bone_count(): first.append(sk.get_bone_pose(i))
                var changes := false
                for fraction in [.21,.47,.73,1.0]:
                    player.seek(motion.length*fraction,true)
                    for i in sk.get_bone_count():
                        var pose := sk.get_bone_pose(i)
                        verify(pose.is_finite(),str(intent)+" non-finite")
                        if not pose.is_equal_approx(first[i]): changes = true
                if changes:moved+=1
                else: verify(a==&"Cling",key+" unexpected static "+str(a))
            print("checked ",key," with skin=",dressed," / ",sk.get_bone_count()," bones, ",surfaces.size()," meshes, ",moved," dynamic poses, ",tracks," valid animation tracks")
            node.free()
    print("LIBRARY ERRORS ",bad)
    quit(0 if bad==0 else 1)
