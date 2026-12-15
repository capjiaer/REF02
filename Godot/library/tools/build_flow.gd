extends SceneTree
func _initialize():
    var bank=load("res://library/motions/humanoid.res")
    var clips=preload("res://library/links/flow_clips.gd").make(bank)
    var err=ResourceSaver.save(clips,"res://library/motions/flow.res",ResourceSaver.FLAG_COMPRESS)
    print("FLOW ",clips.get_animation_list()," ",error_string(err))
    quit(err)
