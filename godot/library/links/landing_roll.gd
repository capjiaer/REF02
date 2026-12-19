extends RefCounted
## Front-flip to roll. Time is measured in source seconds. A V inside the
## window waits for compression. A late V belongs to the normal exit buffer.
const Choices=preload("res://library/motion_choices.gd")
const COMPANY_WINDOW:=Vector2(.55,.95)
enum Request { PASS, CAPTURE, LATE }
var window:=Vector2.ZERO
var queued:=false

func clear() -> void:
    window=Vector2.ZERO
    queued=false

func begin(move:StringName,clip:Animation,open_end:bool) -> void:
    clear()
    if open_end:return
    window=COMPANY_WINDOW if move in Choices.FRONT else clip.get_meta("roll_window",Vector2.ZERO)

func request(key:int,at:float,dt:float) -> Request:
    if window.y<=0. or key!=KEY_V or at<window.x-.5*dt:return Request.PASS
    if at>window.y+.5*dt:return Request.LATE
    queued=true
    return Request.CAPTURE

func consume(at:float,dt:float) -> bool:
    if not queued or at<window.y-.5*dt:return false
    queued=false
    return true
