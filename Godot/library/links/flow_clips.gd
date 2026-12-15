extends RefCounted
# Derive the running take-off and landing from the same sources that own
# the contact windows. Do this once at build time, never in a physics tick.
const FLIPS:=["JogToFlip","ScissorFlip"]

static func make(bank:AnimationLibrary) -> AnimationLibrary:
    var clips:=AnimationLibrary.new()
    for base in FLIPS:
        for mirror in [false,true]:
            var suffix:="_R" if mirror else ""
            var orig:=bank.get_animation(base+suffix)
            var landing:=bank.get_animation("JogToFlip"+suffix)
            var sprint:=bank.get_animation("Sprint")
            var dest:=Animation.new()
            dest.length=orig.length
            dest.step=1./30.
            var split:bool=base=="ScissorFlip"
            for index in orig.get_track_count():
                var kind:=orig.track_get_type(index)
                var path:=orig.track_get_path(index)
                var bone:=String(path.get_subname(0))
                var run_idx:=sprint.find_track(path,kind)
                var end_idx:=landing.find_track(path,kind)
                assert(end_idx>=0 and run_idx>=0)
                var track:=dest.add_track(kind)
                dest.track_set_path(track,path)
                var is_arm:bool=bone.begins_with("upperarm") or bone.begins_with("lowerarm") or bone.begins_with("clavicle")
                var prev:=Quaternion.IDENTITY
                for i in range(37):
                    var t:=float(i)/30.
                    # A single-leg drive replaces the standing wind-up when
                    # entering the scissor. Airborne scissors remain untouched.
                    var drive:float=(.86 if split else .24)*(1.-smoothstep(0.,4.5,i))
                    var settle:float=smoothstep(17.,26.,i) if split else 0.
                    var stride:float=smoothstep(22.,27.,i)*(1.-smoothstep(29.,35.,i))
                    var into:=fposmod((10. if mirror else 0.)+i,20.)/30.
                    var out:=fposmod((0. if mirror else 10.)+i-26.,20.)/30.
                    if kind==Animation.TYPE_POSITION_3D:
                        var p:=orig.position_track_interpolate(index,t)
                        if drive>0:p=p.lerp(sprint.position_track_interpolate(run_idx,into),drive)
                        if settle>0:p=p.lerp(landing.position_track_interpolate(end_idx,t),settle)
                        dest.position_track_insert_key(track,t,p)
                    elif kind==Animation.TYPE_ROTATION_3D:
                        var q:=orig.rotation_track_interpolate(index,t)
                        if drive>0:q=q.slerp(sprint.rotation_track_interpolate(run_idx,into),drive)
                        if settle>0:q=q.slerp(landing.rotation_track_interpolate(end_idx,t),settle)
                        if stride>0:
                            if is_arm:q=q.slerp(sprint.rotation_track_interpolate(run_idx,out),stride*.52)
                            if bone=="spine_01":q=Quaternion(Vector3.RIGHT,deg_to_rad(13.0)*stride)*q
                        q=q.normalized()
                        if prev.dot(q)<0:q=-q
                        dest.rotation_track_insert_key(track,t,q)
                        prev=q
                    else:assert(false,"Unexpected motion track")
            clips.add_animation(base+suffix,dest)
    return clips
