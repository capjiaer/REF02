"""Main-body clearance and both palm contacts on the actual motion poses."""
import json
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import Imported, DIRECTORY
from office_surface import HIGH, LOW, BAR, WALL, RAMP_STAIRS, STEPS, SIZES, box_gap, sample_support, support_result, visible_surface


def cases(cm):
    routes=['up','down','cross','away','flush','stair','first','side','bar55','bar80']
    if cm>=135:
        routes.append('bar105')
    for route in routes:
        for mode in 'qes':
            yield f'f{cm}_{route}_{mode}'
    for route in ('seam','posts','barSprint'):
        yield f'f{cm}_{route}_q'
    for action in ('climb','letgo'):
        for back in (0,1):
            yield f'f{cm}_{action}_{back}'


def obstacles(route):
    if route=='stair':return STEPS
    if route=='posts':return HIGH+LOW
    if route.startswith('bar'):
        x,h={'bar55':(-5.5,.55),'bar105':(-12.9,1.05)}.get(route,(-9.2,.8))
        return [((x-1.55,0.,-1.32),(x+1.55,h,-.68))]
    if route in ('first','cross','side','flush'):return RAMP_STAIRS
    return RAMP_STAIRS[:1]


def grade_distance(xyz):
    # Coordinates in the actual 24 cm thick, rotated slope collider.
    denom=np.sqrt(1.+.32**2)
    h=(xyz[:,:,1]+.32*(xyz[:,:,2]+1.5))/denom
    along=(xyz[:,:,2]+4.-.32*(xyz[:,:,1]-.8))/denom
    return np.maximum(np.maximum(h,-.24-h),np.maximum(abs(xyz[:,:,0]-7.)-1.8,abs(along)-2.5*denom))


def evaluate(model, name):
    info,frames=model.capture('court_'+name)
    tag,route,mode=name.split('_')
    label=(model.id, name)
    assert info['name']=='court_'+name and abs(info['height']*100-int(tag[1:]))<.01, label
    catch=route in ('climb','letgo')
    clips=info['clips']
    if catch:
        first,stop=info['hold']
        assert 0<=first<stop<=len(frames) and stop-first>=48, label
        assert 'ref_017' in clips and 'ref_064' in clips and clips['ref_017']<clips['ref_064']<=first, label
        assert all(clip=='ref_064' for at,clip in info['events'] if first<=at<stop), label
    else:
        expected={'q':'ref_043','s':'ref_061','e':'ref_044'}[mode]
        assert any(key.startswith(expected) for key in clips), (label,clips)
    box=RAMP_STAIRS[0]
    samples={side:[] for side in 'lr'}
    depths=[]
    def sample(i,pose):
        if first<=i<stop:
            for side,collection in samples.items():
                hand=pose[model.hands[side]]
                collection.append(sample_support(hand,box))
                depths.append(1000.*(float(hand[:,2].max())-box[0][2]))

    ramp=grade_distance if route in ('up','down','cross','seam') else None
    worst,turn=visible_surface(model,info,frames,obstacles(route),knees=True,
                               sample=sample if catch else None,surface=ramp,primary=True)
    row=dict(profile=model.id,station=name,frames=len(frames),minimum=worst,turn=turn)
    if catch:
        assert min(depths)>=5., (label,depths)
        hands=[support_result(label,'hand_'+side,points) for side,points in samples.items()]
        row['grip']=dict(depth_mm=round(min(depths),3),hands=hands)
    return row


def air_cases(cm):
    for route in ('bar', 'close', 'side'):
        yield f'a{cm}_{route}_q50'
    for route in ('top', 'ramp', 'tread'):
        yield f'a{cm}_{route}_q150'
    yield f'a{cm}_close_e50'
    yield f'a{cm}_side_e50'


def evaluate_air(model, name):
    """Check the played pose along the actual jump, including extended tucks."""
    info, frames = model.capture('court_'+name)
    tag, route, key = name.split('_')
    label = (model.id, name)
    assert info['name'] == 'court_'+name and abs(info['height']*100-int(tag[1:])) < .01, label
    turn = 'ref_043' if key.startswith('q') else 'ref_044'
    first = next(at for at, clip in info['events'] if clip.startswith(turn))
    start = info['events'][0][1]
    assert 0 < first < len(frames) and (start == 'ref_017' or 'jump' in start), (label, info['events'])
    solids = {'bar': [BAR], 'side': RAMP_STAIRS, 'top': STEPS+[WALL],
              'close': STEPS+[WALL], 'tread': STEPS, 'ramp': RAMP_STAIRS}
    worst, change = visible_surface(model, info, frames, solids[route], knees=True, primary=True,
                                     surface=grade_distance if route == 'ramp' else None)
    return dict(profile=model.id, station=name, frames=len(frames), minimum=worst, turn=change)


EDGE_TYPES = ('lower', 'arm', 'left', 'corner', 'off', 'gap', 'rise38', 'rise42', 'rise50', 'rise54', 'rise')


def wrist_exit(model, info, frames, route):
    """A stance switch must not drop the shoulder correction in one tick.
    Measure actual wrist centres, including two samples before the clip changes.
    The free-fall branch can have a much larger legitimate world velocity.
    """
    source = Path(__file__).resolve().parents[1] / 'godot/library/creatures/rigs' / (model.id+'.json')
    rest = {b['name']: b['start'] for b in json.loads(source.read_bytes())['bones']}
    cut = int(info['events'][1][0])
    assert 3 <= cut < len(frames)-1, info['events']
    step = change = 0.
    for hand in ('hand_l', 'hand_r'):
        p = np.array(rest[hand]+[1.]) @ frames[cut-3:, model.names.index(hand)]
        travel = np.diff(p, axis=0)
        step = max(step, float(np.linalg.norm(travel, axis=1).max())*1000.)
        change = max(change, float(np.linalg.norm(np.diff(travel, axis=0), axis=1).max())*1000.)
    # Regression limits in mm per 120 Hz sample, not anatomical limits.
    assert step < (150. if route == 'off' else 60.) and change < 75., (model.id, info['name'], cut, step, change)
    return {'cut': cut, 'step_mm': round(step, 3), 'change_mm': round(change, 3)}


def evaluate_edge(model, name):
    """Keep the native height as well as the five scaled ones."""
    info, frames = model.capture('court_'+name)
    tag, route = name.split('_')
    size = int(tag[1:])
    label = (model.id, name)
    assert info['name'] == 'court_'+name and (size == 0 or abs(info['height']*100-size) < .01), label
    assert info['hz'] == 120 and info['frames'] == len(frames) == 270, label
    turn = 'ref_044' if route.startswith('rise') or route in ('lower', 'arm', 'left') else 'ref_043'
    assert any(clip.startswith(turn) for _, clip in info['events']), (label, info['events'])
    if route in ('lower', 'arm', 'left'):
        solids = RAMP_STAIRS
    elif route.startswith('rise'):
        solids = STEPS + [WALL]
    else:
        solids = HIGH + LOW
    wrist = wrist_exit(model, info, frames, route)
    worst, change = visible_surface(model, info, frames, solids, knees=True, primary=True)
    return dict(profile=model.id, station=name, frames=len(frames), minimum=worst, turn=change, wrist=wrist)


def evaluate_wall(model, cm, direction):
    name = f'along{cm}_{direction}'
    info, frames = model.capture('court_'+name)
    clip = 'ref_044' if direction == 2 else 'ref_043'
    assert info['hz'] == 120 and info['frames'] == len(frames) == 240, (model.id, name)
    assert info['name'] == 'court_'+name and any(c.startswith(clip) for c in info['clips']), name
    assert not cm or abs(info['height']*100-cm) < .01, name
    # Report wall clearance independently of a planted toe.
    batches = []

    def wall(xyz):
        gap = box_gap(xyz, *WALL)
        batches.append((float(xyz[:, :, 1].min()), float(gap.min())))
        return gap

    minimum, turn = visible_surface(model, info, frames, [], surface=wall, knees=True, primary=True)
    floor_mm, wall_mm = (round(min(axis)*1000., 2) for axis in zip(*batches))
    assert min(floor_mm, wall_mm) == minimum[0] and wall_mm > 0., (model.id, name, floor_mm, wall_mm)
    return dict(profile=model.id, station=name, frames=len(frames), minimum=minimum, turn=turn,
                floor_mm=floor_mm, wall_mm=wall_mm)


def evaluate_side(model, cm, mode, clip):
    name = f'side{cm}_{mode}_{clip}'
    info, frames = model.capture('court_'+name)
    assert info['hz'] == 120 and info['frames'] == len(frames) > 120, (model.id, name)
    assert clip in info['clips'] and info['name'] == 'court_'+name, (name, info['events'])
    assert not cm or abs(info['height']*100-cm) < .01, name
    boxes = RAMP_STAIRS if mode == 'drop' else []
    # Track the same skin vertices while they are near the ground in two
    # successive frames. The ankle itself must be free to roll over the toes.
    leg = 'l' if clip == 'ref_058' else 'r'
    sole = (model.parts == 'Mannequin') & np.isin(model.joint, ['foot_'+leg, 'ball_'+leg, 'ball_leaf_'+leg])
    samples = []

    def push_foot(index, pose):
        if index < 24:
            samples.append(pose[sole])

    minimum, turn = visible_surface(model, info, frames, boxes, sample=push_foot, knees=True, primary=True)
    floor = .84 if mode == 'drop' else 0.
    near = np.array(samples)[:, :, 1] < floor+.014
    steps = [np.median((b-a)[mask][:, [0, 2]], axis=0) for a, b, mask in
             zip(samples, samples[1:], near[1:] & near[:-1]) if mask.any()]
    slide = round(float(np.linalg.norm(steps, axis=1).sum())*1000, 2) if steps else 0.
    assert len(steps) >= 3 and slide < (250 if mode == 'run' else 90), (model.id, name, len(steps), slide)
    return dict(profile=model.id, station=name, frames=len(frames), minimum=minimum, turn=turn,
                contact_pairs=len(steps), push_slide_mm=slide)


def main():
    flights_only='flights' in sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else False
    walls=[]
    sides=[]
    rows=[]
    linked=[]
    edge_rows=[]
    for key in ('dragonkin','woman','man'):
        model=Imported(key)
        for cm in (0, *SIZES):
            walls.extend(evaluate_wall(model,cm,i) for i in range(4))
            sides.extend(evaluate_side(model,cm,mode,clip)
                         for mode in ('stand','run','drop') for clip in ('ref_058','ref_059'))
            if flights_only: continue
            group = [evaluate_edge(model, f'b{cm}_{route}') for route in EDGE_TYPES]
            edge_rows.extend(group)
            print('EDGE_SKIN',key,cm,'min mm',min(r['minimum'][0] for r in group),
                  'max deg',max(r['turn'][0] for r in group),flush=True)
        for cm in SIZES:
            linked.extend(evaluate_air(model,name) for name in air_cases(cm))
            if flights_only: continue
            group=[evaluate(model,name) for name in cases(cm)]
            rows.extend(group)
            low=min(row['minimum'][0] for row in group)
            peak=max(row['turn'][0] for row in group)
            print('FLIP_SKIN',key,cm,len(group),'min mm',low,'max deg',peak,flush=True)
    if not flights_only:
        (DIRECTORY/'flip_skin.json').write_text(json.dumps(rows,indent=2)+'\n',encoding='utf8')
        (DIRECTORY/'edge_skin.json').write_text(json.dumps(edge_rows,indent=2)+'\n',encoding='utf8')
    (DIRECTORY/'air_skin.json').write_text(json.dumps(linked,indent=2)+'\n',encoding='utf8')
    (DIRECTORY/'side_skin.json').write_text(json.dumps(sides,indent=2)+'\n',encoding='utf8')
    (DIRECTORY/'wall_turn_skin.json').write_text(json.dumps(walls,indent=2)+'\n',encoding='utf8')
    bad=[r for r in rows+linked+edge_rows+sides+walls if r['minimum'][0]<-3. or r['turn'][0]>50.]
    if bad:
        raise AssertionError(f'Flip penetration or discontinuity, mm / deg per 120 Hz tick: {bad}')
    print('WALL_TURN_SKIN_OK',len(walls),'routes',sum(r['frames'] for r in walls),'frames',flush=True)
    print('SIDE_SKIN_OK',len(sides),'routes',sum(r['frames'] for r in sides),'frames',flush=True)
    print('AIR_SKIN_OK',len(linked),'routes',sum(r['frames'] for r in linked),'frames',flush=True)
    if flights_only:return
    print('EDGE_SKIN_OK',len(edge_rows),'routes',sum(r['frames'] for r in edge_rows),'frames',flush=True)
    print('FLIP_SKIN_OK',len(rows),'routes',sum(r['frames'] for r in rows),'frames',flush=True)


if __name__=='__main__':
    main()
