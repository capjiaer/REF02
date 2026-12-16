"""Measure skinned contact at walls, sloped rims and opposing ledges."""
from pathlib import Path
import json
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import Imported, DIRECTORY
from flip_surface import grade_distance
from office_surface import HIGH, LOW, WALL, RAMP_STAIRS, SIZES, visible_surface

TURNS = ('face_q', 'face_e', 'face_q_w', 'face_e_w', 'cap_q', 'cap_e')
SLOPES = ('incline_l', 'incline_l_air', 'incline_r', 'incline_r_air',
          'grade585_l', 'grade585_r')
GAPS = ('gap_flush', 'gap_middle', 'gap_right', 'gap_left')
CLIMBS = ('regain', 'late', 'kick')


def evaluate(model, cm, route):
    name = f't{cm}_{route}'
    info, frames = model.capture('court_' + name)
    if cm and abs(info['height']-cm*.01) > .0001:
        raise AssertionError(f'Wrong stature: {model.id} / {name}')
    slope = route in SLOPES
    if slope:
        boxes = RAMP_STAIRS
    elif route in GAPS:
        boxes = HIGH+LOW
    elif route.startswith('cap_'):
        boxes = HIGH
    else:
        boxes = [WALL]
    hand_centres = []
    def sample(_, pose):
        hand_centres.append([pose[indices].mean(axis=0) for indices in model.hands.values()])
    recatch = route in ('late', 'regain')
    gap, turn = visible_surface(model, info, frames, boxes, knees=True,
                                sample=sample if recatch else None,
                                surface=grade_distance if slope else None, primary=True)
    row = dict(profile=model.id, station=name, height=info['height'],
               frames=len(frames), minimum=gap, turn=turn)
    if recatch:
        # Re-grab must end with the hands at the wall, not merely in midair
        # with a climb animation playing and the feet at their expected Y.
        end = model.skin(frames[-3:])
        gaps = [np.min(end[:, idx, 2], axis=1)-WALL[1][2] for idx in model.hands.values()]
        row['hand_mm'] = round(float(np.max(gaps))*1000, 2)
        step = np.linalg.norm(np.diff(np.asarray(hand_centres), axis=0), axis=2)
        catches = [at for at, clip in info['events'] if clip == 'ref_036']
        if len(catches) != (1 if route == 'late' else 4):
            raise AssertionError(f'Unexpected number of catches in {name}')
        row['step_mm'] = round(1000.*max(float(step[at-1:at+22].max()) for at in catches), 2)
    return row


def main():
    rows = []
    for rig in ('dragonkin', 'woman', 'man'):
        model = Imported(rig)
        for cm in (0, *SIZES):
            group = [evaluate(model, cm, route) for route in (*CLIMBS, *SLOPES, *TURNS, *GAPS)]
            rows.extend(group)
            print('CONTACT_SKIN', rig, cm, 'min mm', min(r['minimum'][0] for r in group),
                  'max deg', max(r['turn'][0] for r in group),
                  'hand mm', max(r.get('hand_mm', 0.) for r in group),
                  'step mm', max(r.get('step_mm', 0.) for r in group), flush=True)
    (DIRECTORY/'contact_skin.json').write_text(json.dumps(rows, indent=2)+'\n', encoding='utf8')
    bad = [r for r in rows if r['minimum'][0] < -3. or r['turn'][0] > 50. or
           r.get('hand_mm', 0.) > 40. or r.get('step_mm', 0.) > 120.]
    if bad:
        raise AssertionError(f'Contact failures, mm / deg per 120 Hz tick: {bad[:8]}')
    print('CONTACT_SKIN_OK', len(rows), 'routes', sum(r['frames'] for r in rows), 'frames', flush=True)


if __name__ == '__main__':
    main()
