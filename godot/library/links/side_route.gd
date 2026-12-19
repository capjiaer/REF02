extends RefCounted
## Bind one pure candidate list to the existing terrain/sweep queries.
## Nothing here writes actor position, velocity, playback or input state.
const Plan=preload("res://library/links/side_plan.gd")
const Flight=preload("res://library/flip_flight.gd")
var plan:Plan

func resolve(a:CharacterBody3D,move:StringName,clip:Animation,facing:Basis,arc:Dictionary,first:Flight) -> Flight:
    plan=Plan.new(first.matched(),clip.has_meta("clearance_frames"))
    while plan.pending():
        var initial:=plan.rejected.is_empty()
        var trial:=first
        if not initial:
            # Never reuse the mutated trajectory of a failed fit.
            trial=Flight.new()
            trial.side_lead=first.side_lead
            trial.stationary=plan.current().stationary
            if plan.current().reference:a.ref_links.side_reference(a,move,trial)
            trial.entry=plan.retry_entry(first.push,Flight.HZ)
        var solution:=_test(a,clip,facing,arc,trial,initial)
        plan.observe(solution,trial.terrain.cause)
        if not plan.selected.is_empty():return trial
    return null

static func _test(a:CharacterBody3D,clip:Animation,facing:Basis,arc:Dictionary,trial:Flight,initial:bool) -> String:
    if not trial.plan(a,clip,facing,a.RADIUS*a.fit.ratio,arc):return ""
    if a._route.can_play(clip,a._facing,trial):return "clear"
    if trial.terrain.SideTerrain.fits_panels(a,trial,clip,facing):
        trial.terrain.cause=""
        return "panels"
    if initial and trial.reserve_lip(a,facing,a.perception.blocked_interval):
        if a._route.can_play(clip,a._facing,trial):return "lip"
    return ""
