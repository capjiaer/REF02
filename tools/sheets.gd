extends SceneTree
## Render the actual current body library to scale, without the live camera.
const Board=preload("res://library/turnaround.gd")
const Avatar=preload("res://library/avatar.gd")

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var args:=OS.get_cmdline_user_args()
    var out:=ProjectSettings.globalize_path("res://../build/views").simplify_path()
    if args.size()>0:
        out=args[0]
    var keys: Array=Avatar.people.duplicate()
    keys.append("dragonkin_full")
    for tag in keys:
        var board:=Board.new()
        root.add_child(board)
        var id:=String(tag).trim_suffix("_full")
        var ok: bool=await board.save_views(id,tag!=id,out.path_join(tag))
        if not ok:
            push_error("无法绘制三视图 "+tag)
            board.queue_free()
            quit(1)
            return
        print("SHEET ",tag)
        board.queue_free()
        await process_frame
    print("SHEETS_OK")
    quit(0)
