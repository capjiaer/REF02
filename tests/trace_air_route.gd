extends "mountain.gd"
## Optional filtered replay. Observe the two predictions the controller
## actually makes on the Q tick, without asking physics for another hit.
class Probe extends "res://library/jump_link.gd":
    var normal:Dictionary={}
    var longer:Dictionary={}
    var chosen:="未接入"

    func _predict(actor:CharacterBody3D,delta:float,gravity:float,scale:float) -> bool:
        var extended:=not _extra.is_zero_approx()
        var valid:=super(actor,delta,gravity,scale)
        var result:={"valid":valid,"landing":landing}
        if extended:longer=result
        elif normal.is_empty():normal=result # skip a fallback's repeat query
        return valid

    func _connect(actor,name:StringName,span:Dictionary,reverse:bool) -> bool:
        var extended:=not _extra.is_zero_approx()
        var ok:=super(actor,name,span,reverse)
        if ok:chosen="加长轨迹" if extended else "普通轨迹"
        return ok

    func describe() -> String:
        var both:bool=normal.get("valid",false) and longer.get("valid",false)
        if not both:
            var missing:="未计算加长轨迹" if longer.is_empty() else "没有可对照的两处落点"
            return chosen+"  "+missing
        var step:Vector3=longer.landing-normal.landing
        return "%s  两候选水平相距 %.3f m  加长落点相对高差 %+.1f mm"%[
            chosen,step.slide(Vector3.UP).length(),step.y*1000.]

func _exercise(cmd:Command) -> Observation:
    var original=a.air_link
    var probe:=Probe.new()
    a.air_link=probe
    var trial:=super(cmd)
    a.air_link=original
    print("ARC ",id," ",("原身高" if height==0 else "%d cm"%height),"  ",label,"  ",probe.describe())
    return trial
