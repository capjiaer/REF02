"""Contact invariants measured in metres, after restoring controller displacement."""
from math import degrees
from mathutils import Vector as V

TOLERANCE = .006


def check_take(name, frames, seconds, speed, strict=True):
    """Sampled contacts include support phase only, excluding swing and release."""
    from directional import CYCLES,PIVOTS
    from pose import rot,smooth
    direction=V(CYCLES[name].axis) if name in CYCLES else V((0.,0.,1.))
    spans = {}
    previous = None
    max_step = (0., '')
    max_slide = {}
    active = set()
    visits = {}
    worst_floor = (0., '')
    for k, pose in enumerate(frames):
        dz = seconds*speed*k/(len(frames)-1)
        if name=='crawl_back':
            dz=-dz
        new = set(pose.contacts)
        for marker in new:
            point = pose.contacts[marker] + direction*dz
            if name in PIVOTS:
                point=rot(y=PIVOTS[name].yaw*smooth(k/(len(frames)-1))) @ point
            if marker not in active:
                spans[marker] = point
                visits[marker] = visits.get(marker,0)+1
            err = (point-spans[marker]).length
            max_slide[marker] = max(err, max_slide.get(marker,0.))
        active = new
        for side in 'lr':
            for joint in ('foot_', 'ball_', 'ball_leaf_', 'calf_', 'hand_', 'lowerarm_'):
                h = pose.pos(joint+side).y + (pose.travel.y if hasattr(pose,'travel') else 0.)
                if h < worst_floor[0]:
                    worst_floor = h,f'{joint}{side}@{k}'
        if previous:
            for b in pose.r.parent:
                da = previous.delta(b).rotation_difference(pose.delta(b)).angle
                angle = min(degrees(da),360.-degrees(da))
                if angle > max_step[0]:
                    max_step = angle, f'{b}@{k}'
        previous = pose
    if strict and name in ('crawl','crawl_back','walk','run','parkour_run','crouch_walk',*CYCLES,*PIVOTS):
        for side in 'lr':
            marker = ('elbow_' if name.startswith('crawl') else 'sole_')+side
            assert marker in max_slide, (name,'missing support',marker)
            assert max_slide[marker] < TOLERANCE, (name, marker, max_slide[marker])
    return dict(contact_mm={m:round(x*1000,3) for m,x in max_slide.items()},
                contact_starts=visits, min_joint_mm=round(1000*worst_floor[0],3), low=worst_floor[1],
                max_rotation_step_deg=round(max_step[0],3), fast=max_step[1])


def seam(a,b):
    return max((a.pos(k)-b.pos(k)).length for k in a.r.parent)


def check_sequence(clips):
    from directional import CYCLES,PIVOTS
    for a,b in [('idle','jump_start'),('jump_start','jump_air'),
                ('jump_air','jump_land'),('jump_land','idle')]:
        err = seam(clips[a][-1],clips[b][0])
        assert err < .003, (a,b,'discontinuity m',err)
    for name in ('idle','walk','run','parkour_run','crawl','crawl_back','crouch_idle','crouch_walk',*CYCLES):
        assert seam(clips[name][0],clips[name][-1]) < .002, name+' seam'
    joins={
        'look':('idle','idle'),
        **{k:('idle','idle') for k in PIVOTS},
        'crawl_enter':('idle','crawl'),'crawl_exit':('crawl','idle'),
        'crouch_enter':('idle','crouch_idle'),'crouch_exit':('crouch_idle','idle'),
        'prone_to_crouch':('crawl','crouch_idle'),'crouch_to_prone':('crouch_idle','crawl'),
        'backstep':('idle','idle'),'step_left':('idle','idle'),'step_right':('idle','idle'),
        'wall':('idle','idle'),'mantle':('idle','idle'),
    }
    for name,(begin,end) in joins.items():
        assert seam(clips[begin][0],clips[name][0])<.003,(name,'entry')
        assert seam(clips[name][-1],clips[end][0])<.003,(name,'exit')
    from contacts import COURT,yaw_pose
    from pose import rot
    from performance import sample
    rig=clips['idle'][0].r
    toward=yaw_pose(sample(rig,'idle',0.),rot(y=180.))
    from roundoff import FIRST,PALMS,PUSH,LAND
    for name,first in FIRST.items():
        poses=clips[name]
        assert seam(poses[-1],toward)<.003,(name,'exit turn')
        if not name.startswith('run_'):
            assert seam(poses[0],clips['idle'][0])<.003,(name,'entry')
        for side,(_,a,b,_) in PALMS.items():
            wr=[p.travel+p.pos('hand_'+side) for p in poses[a-first:b+1-first]]
            assert max((v-wr[0]).length for v in wr)<.004,(name,'wrist drift',side)
        # Two real inversions, with a grounded rebound between them.
        for a,b in [(280,299),(PUSH,LAND)]:
            assert max(p.hip.y-p.pos('head').y for p in poses[a-first:b-first])>.26,(name,'missing inversion',a)
        assert poses[-1].travel.z>4.6 and poses[PUSH-first].travel.y<.03
    for spec in (COURT['high'],COURT['roof']):
        top=clips[spec['clip']][-1]
        assert abs(top.travel.y-spec['height'])<.0001
        assert abs(top.travel.z-spec['exit']-spec['entry'])<.0001
        for key,end in [('jump',clips['jump_land'][0]),('lower',toward)]:
            seq=clips[spec[key]]
            assert seam(seq[0],clips['idle'][0])<.003,(spec[key],'entry')
            assert seam(seq[-1],end)<.003,(spec[key],'exit',seam(seq[-1],end))
            assert abs(seq[-1].travel.y+spec['height'])<.0001
        from traversal import BRACE
        at=clips[spec['lower']][BRACE]
        hold=clips['ledge_brace']
        pull=clips['ledge_recover']
        assert seam(at,hold[0])<.003 and seam(hold[0],hold[-1])<.003
        assert seam(at,pull[0])<.003 and seam(pull[-1],toward)<.003
        assert (at.travel+pull[-1].travel).length<.002
        for side in 'lr':
            key='hand_'+side
            assert max((p.pos(key)-at.pos(key)).length for p in hold)<.002
    start = clips['jump_start']
    y = [p.hip.y for p in start]
    trough = y.index(min(y))
    assert len(y)*.25 < trough < len(y)*.8 and y[0]-y[trough]>.09
    assert max(abs(y[i+1]-y[i]) for i in range(len(y)-1)) < .07
    # 16_03 leaves with flexed hips. Judge the drive from its actual trough.
    assert y[-1]-y[trough]>.16
    land = clips['jump_land']
    assert land[0].hip.y > min(p.hip.y for p in land)+.085


def evaluate(clips):
    """Independently compare the fitted legs, hand plants and joins."""
    from optical import take
    from performance import durations
    from parkour import SKILLS
    from statistics import mean
    import numpy as np
    check_sequence(clips)
    from directional import CYCLES,PIVOTS
    for name in ('walk','run','parkour_run','crouch_walk','crawl','crawl_back',*CYCLES,*PIVOTS):
        meta=check_take(name,clips[name],*durations(name))
        assert meta['min_joint_mm']>=-2.,(name,meta)
        assert max(meta['contact_mm'].values())<6.,(name,meta)
        assert meta['max_rotation_step_deg']<32.,(name,meta)
    for name in ('run','parkour_run','walk','crouch_walk'):
        raw=take(name)
        diff=[]
        frames=clips[name]
        for i,p in enumerate(frames[:-1]):
            for side,tag in [('Left','l'),('Right','r')]:
                a,k,b=(raw.get(side+j,i/(len(frames)-1)) for j in ('UpLeg','Leg','Foot'))
                h,m,f=(p.pos(key+'_'+tag) for key in ('thigh','calf','foot'))
                diff.append(abs(degrees((k-a).angle(b-k)-(m-h).angle(f-m))))
        assert mean(diff)<6.,(name,mean(diff))
        print('KNEE_ERROR_DEG',name,round(mean(diff),3))
    for name in SKILLS:
        ps=clips[name]
        assert ps[0].travel.length<.001 and abs(ps[-1].travel.y)<.001,name
        assert seam(ps[-1],clips['idle'][0])<.002,(name,'landing seam')
        if not name.startswith('run_'):
            assert seam(ps[0],clips['idle'][0])<.002,(name,'takeoff seam')
        meta=check_take(name,ps,*durations(name))
        assert meta['min_joint_mm']>=-.5,(name,meta)
        assert meta['max_rotation_step_deg']<40.,(name,meta)
        assert max(abs(np.diff([p.hip.y+p.travel.y for p in ps])))<.135,name
    for stance in ('','run_'):
        l=clips[stance+'sideflip_left']
        r=clips[stance+'sideflip']
        assert all((V((-p.travel.x,p.travel.y,p.travel.z))-q.travel).length<.001 for p,q in zip(l,r))
    for stem in ('run_jump_','run_jump_r_','walk_jump_','walk_jump_r_'):
        for x,y in [('start','air'),('air','land')]:
            assert seam(clips[stem+x][-1],clips[stem+y][0])<.002,(stem,x,y)
    import links,stance,traversal,ground_skills,roundoff,tricking
    from performance import sample
    for name in (*links.LINKS,*links.EXTRAS,*stance.TICKS,*traversal.TICKS,
                 *ground_skills.VAULTS,*ground_skills.ROLLS,*roundoff.FIRST,*tricking.TAKES):
        frames=clips[name]
        meta=check_take(name,frames,*durations(name),False)
        assert meta['max_rotation_step_deg']<40.,(name,meta)
        if hasattr(frames[0],'travel'):
            assert frames[0].travel.length<1.e-4,(name,'origin')
        if name in tricking.TAKES:
            take=tricking.TAKES[name]
            air=frames[take.launch-take.first:take.land-take.first]
            assert max(p.travel.y for p in air)>.42,(name,'lost height')
            assert min((p.pos('head')-p.hip).y for p in air)<.08,(name,'missing inversion')
            assert np.sign(frames[-1].travel.z)==(-1 if name=='wall_rebound' else 1)
            assert frames[-1].travel.y<.001 and meta['min_joint_mm']>-.5,(name,meta)
        if name in ground_skills.ROLLS:
            assert meta['contact_mm']['palm_l']<6.,(name,meta)
            if name=='landing_roll':
                import roll_contact,parkour
                for flip in ('frontflip','run_frontflip'):
                    length,_,land=parkour.timing(flip)
                    target=clips[flip][-(length-land+1)+roll_contact.AFTER_IMPACT]
                    assert max((frames[0].pos(k)-target.pos(k)).length for k in ('head','pelvis','foot_l','foot_r','hand_l','hand_r'))<.004,(name,flip,'landing mismatch')
                assert max(meta['contact_mm'].values())<6.,(name,meta)
                assert min(np.diff([p.travel.z for p in frames[:20]]))>=-.001,(name,'reverse on impact')
                assert max(np.abs(np.diff([p.hip.y for p in frames[:20]])))<.045,(name,'hip snap')
        if name in links.LEVELS or name in links.GEARS:
            a,b,phase,out=links.LEVELS[name] if name in links.LEVELS else (*links.GEARS[name],links.LINKS[name][-1])
            r=frames[0].r
            assert seam(frames[0],sample(r,a,phase))<.003,(name,'entry step')
            assert seam(frames[-1],sample(r,b,out))<.003,(name,'exit step')
            assert max(abs(np.diff([p.hip.y for p in frames])))<.06,(name,'hips snapped')
        if name in links.LINKS:
            # Reject a sideways BVH head basis even if it is a smooth rotation.
            assert min((p.delta('head') @ V((0.,1.,0.))).y for p in frames)>.55,(name,'head axis')
            if name.endswith(('_start','_turn')):
                from performance import sample
                phase=links.LINKS[name][-1]
                end=sample(frames[0].r,name.split('_')[0],phase)
                assert seam(frames[-1],end)<.003,(name,'outgoing gait')
    print('KINEMATICS_OK',clips['idle'][0].r.body.key,len(clips),flush=True)
