"""Check fitted, visible vertices in the actual REF02 courtyard."""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import Imported, DIRECTORY, measure_turn

WALL = ((-9.3, 0., -11.7), (-2.7, 3.68, -8.3))
BAR = ((-10.75, 0., -1.32), (-7.65, .8, -.68))
STEPS = [((-10.3 - 1.54*j - .77, 0., -11.375),
          (-10.3 - 1.54*j + .77, .60*(5-j), -8.625)) for j in range(5)]
HIGH = [((3.34, 1.22, 3.3), (6.66, 1.42, 5.7)),
        ((3.34, 0., 3.3), (3.56, 1.22, 5.7)), ((6.44, 0., 3.3), (6.66, 1.22, 5.7))]
LOW = [((7.84, .67, 3.3), (11.16, .87, 5.7)),
       ((7.84, 0., 3.3), (8.06, .67, 5.7)), ((10.94, 0., 3.3), (11.16, .67, 5.7))]
BOXES = {'vault':[BAR], 'top':[BAR], 'climb':[WALL], 'catch':[WALL],
         'rise11':[((5.2,0.,-10.5),(8.8,1.6,-6.5))],
         'rise12':[((11.05,0.,-10.5),(12.95,.84,-6.5))],
         'rise14':STEPS, 'jump16':HIGH, 'jump17':LOW,'duck':HIGH, 'crawl':LOW,
         'dash':[WALL], 'brake':[WALL], 'flush':[WALL], 'step':[WALL],
         'diagonal':[WALL], 'rail':[BAR], 'rail_brake':[BAR], 'low':LOW, 'lintel':HIGH}


SIZES=(120,135,150,165,180)
RAMP_STAIRS=BOXES['rise11']+[
    ((9.05+2*j,0.,-10.5),(10.95+2*j,.42*(3-j),-6.5)) for j in range(3)]
TREADS={f't{cm}_{route}_{gait}':STEPS if route=='high' else RAMP_STAIRS
        for cm in SIZES for route in ('stairs','last','high','side') for gait in ('walk','sprint')}
TREADS.update({f't{cm}_series':STEPS+[WALL] for cm in SIZES})
TREADS.update({f't{cm}_edge':RAMP_STAIRS for cm in SIZES})
DIMENSIONS={f'h{cm}_{name}':boxes for cm in SIZES
            for name,boxes in {'wall':[WALL],'angle':[WALL],'bar':[BAR],
                               'run':[],'duck':HIGH,'crawl':LOW,
                               'dash':[WALL],'step':[WALL],'flush':[WALL],
                               'rail':[BAR],'rail_brake':[BAR],'lintel':HIGH,'low':LOW,
                               **{n:BOXES[n] for n in ('rise11','rise12','rise14','jump16','jump17')}}.items()}


def support_window(info, station, hand, joint):
    """Check the actual rendered source phases, independently of path targets."""
    if station not in ('rise11','rise12','rise14','jump16','jump17'):
        return None
    clips = info['clips']
    if 'ref_063' in clips:
        limb = 'palm_l'
        mask = hand & np.char.endswith(joint, '_l')
        first, last = 11, 19
    elif 'ref_062' in clips:
        limb = 'sole_r'
        mask = np.isin(joint, ['foot_r','ball_r','ball_leaf_r'])
        first, last = (23 if 'ref_017' in clips else 16), 27
    else:
        assert 'ref_064' in clips, (info['name'], clips)
        return None
    window = set(n for n, phase in info['pressure'] if first-.001 <= phase <= last+.001)
    minimum = 14 if limb == 'palm_l' else 6 if first == 23 else 17
    assert len(window) >= minimum, (info['name'], limb, len(window))
    # Step 14 ends on the second tread counting up from the ground.
    target = BOXES[station][-2 if station == 'rise14' else 0]
    return limb, np.flatnonzero(mask), window, target


def sample_support(points, box):
    # Touching a vertical face does not count as supporting weight on top.
    low, high = box
    inside = ((points[:,0] >= low[0]) & (points[:,0] <= high[0]) &
              (points[:,2] >= low[2]) & (points[:,2] <= high[2]))
    assert inside.any(), 'The entire support missed the top face'
    return (float(points[inside,1].min())-high[1])*1000., points[:,[0,2]].mean(0)


def support_result(label, limb, samples):
    gaps, centres = zip(*samples)
    span = np.linalg.norm(np.ptp(np.stack(centres), axis=0))*1000.
    assert min(gaps) >= -3. and max(gaps) <= 15. and span <= 6., (label, limb, min(gaps), max(gaps), span)
    return dict(limb=limb, samples=len(gaps), gap_mm=round(max(gaps),3),
                span_mm=round(float(span),3))


def box_gap(xyz, low, high):
    """Signed separation from a solid box on its most separated axis."""
    gap=np.maximum(low[0]-xyz[:,:,0],xyz[:,:,0]-high[0])
    for d in (1,2):
        gap=np.maximum(gap,np.maximum(low[d]-xyz[:,:,d],xyz[:,:,d]-high[d]))
    return gap


def visible_surface(model, info, frames, boxes, stride=1, *, knees=False, sample=None, surface=None, primary=False):
    """Skin the visible vertices once, for clearance and any load/contact tests."""
    use=(model.parts=='Mannequin' if primary else
         np.isin(model.parts,['Mannequin','Eyes','Horns','Wings']))
    joint, part = model.joint[use], model.parts[use]
    score=999.
    worst=None
    # Keep exactly the visible layout from this suite. The optional tail
    # has an independent contact suite and is hidden in the office preset.
    hidden=('tail_','wing_','horn_') if primary else ('tail_',)
    visible_names=[n if not n.startswith(hidden) else 'hidden' for n in model.names]
    ratio=info.get('ratio',1.)
    angles=frames[:,:,:3].copy()/ratio
    extra=('thigh_l','thigh_r','calf_l','calf_r') if knees else ()
    turns=measure_turn(visible_names,angles,[],extra)
    for i in range(0,len(frames),16*stride):
        skin=model.skin(frames[i:i+16*stride:stride])
        xyz=skin[:,use]
        if sample:
            for j, pose in enumerate(skin):
                sample(i+j*stride, pose)
        closest=xyz[:,:,1].copy()
        for low,high in boxes:
            np.minimum(closest,box_gap(xyz,low,high),out=closest)
        if surface:
            np.minimum(closest,surface(xyz),out=closest)
        minimum=float(closest.min())
        if minimum<score:
            f,v=np.unravel_index(closest.argmin(),closest.shape)
            t=i+int(f)*stride
            clip=next(c for at,c in reversed(info['events']) if at<=t)
            worst=[round(minimum*1000.,2),t,str(part[v]),str(joint[v]),clip]
            score=minimum
    return worst,turns


def evaluate(model, name, stride=1):
    info, frames=model.capture('court_'+name)
    boxes = TREADS if name in TREADS else DIMENSIONS if name in DIMENSIONS else BOXES
    lane = name[5:] if boxes is not BOXES else name
    support = support_window(info, lane, model.arms, model.joint) if stride == 1 else None
    samples = []
    if boxes is not BOXES:
        assert abs(info['height']-int(name[1:4])*.01)<.0001
    def sample(frame, pose):
        limb, selected, window, target = support
        if frame in window:
            samples.append(sample_support(pose[selected], target))
    worst,turns=visible_surface(model,info,frames,boxes[name],stride,
                                knees=boxes is TREADS,sample=sample if support else None)
    print('OFFICE_SKIN',model.id,name,len(frames),worst,turns,flush=True)
    row = dict(profile=model.id,station=name,frames=len(frames),minimum=worst,turn=turns)
    # A steady low passage has no acrobatics. Guard the opening and
    # closing of the wings as well as the transition to standing.
    if lane == 'crawl' and turns[0] > 25.:
        raise AssertionError(('Low passage discontinuity, degrees per 120 Hz tick', row))
    if support:
        row['support'] = support_result((model.id, name), support[0], samples)
    return row


def main(stride=1, ids=('dragonkin','woman','man'), names=BOXES):
    rows=[]
    for key in ids:
        model=Imported(key)
        for name in names:rows.append(evaluate(model,name,stride))
    if stride==1:
        report='stair_skin' if names is TREADS else 'height_skin' if names is DIMENSIONS else 'office_skin'
        (DIRECTORY/(report+'.json')).write_text(json.dumps(rows,indent=2,ensure_ascii=False)+'\n',encoding='utf8')
    bad=[r for r in rows if not r['minimum'] or r['minimum'][0]<-3.0 or r['turn'][0]>50.]
    if bad:
        raise AssertionError(f'Office contact or discontinuity, mm / deg per 120 Hz tick: {bad}')
    for limb in ('palm_l', 'sole_r'):
        group = [r['support'] for r in rows if r.get('support', {}).get('limb') == limb]
        if group:
            print('OFFICE_CONTACT', limb, len(group), 'max gap (mm)', max(r['gap_mm'] for r in group),
                  'max span (mm)', max(r['span_mm'] for r in group))
    print('OFFICE_SKIN_OK',sum(row['frames'] for row in rows),'samples',flush=True)
    return rows


if __name__=='__main__':
    main(names=TREADS if 'stairs' in sys.argv else DIMENSIONS if 'sizes' in sys.argv else BOXES)
