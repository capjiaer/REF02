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
DIMENSIONS={f'h{cm}_{name}':boxes for cm in SIZES
            for name,boxes in {'wall':[WALL],'angle':[WALL],'bar':[BAR],
                               'run':[],'duck':HIGH,'crawl':LOW,
                               'dash':[WALL],'step':[WALL],'flush':[WALL],
                               'rail':[BAR],'rail_brake':[BAR],'lintel':HIGH,'low':LOW}.items()}


def evaluate(model, name, stride=1):
    info, frames=model.capture('court_'+name)
    use=np.isin(model.parts, ['Mannequin','Eyes','Horns','Wings'])
    joint, part = model.joint[use], model.parts[use]
    score=999.
    worst=None
    # Keep exactly the visible layout from this suite. The optional tail
    # has an independent contact suite and is hidden in the office preset.
    visible_names=[n if not n.startswith('tail_') else 'hidden' for n in model.names]
    ratio=info.get('ratio',1.)
    if name in DIMENSIONS:
        assert abs(info['height']-int(name[1:4])*.01)<.0001
    angles=frames[:,:,:3].copy()/ratio
    turns=measure_turn(visible_names,angles,[])
    for i in range(0,len(frames),16*stride):
        xyz=model.skin(frames[i:i+16*stride:stride])[:,use]
        closest=xyz[:,:,1].copy()
        for low,high in (DIMENSIONS[name] if name in DIMENSIONS else BOXES[name]):
            gap=np.maximum(low[0]-xyz[:,:,0],xyz[:,:,0]-high[0])
            for d in (1,2):
                gap=np.maximum(gap,np.maximum(low[d]-xyz[:,:,d],xyz[:,:,d]-high[d]))
            np.minimum(closest,gap,out=closest)
        minimum=float(closest.min())
        if minimum<score:
            f,v=np.unravel_index(closest.argmin(),closest.shape)
            t=i+int(f)*stride
            clip=next(c for at,c in reversed(info['events']) if at<=t)
            worst=[round(minimum*1000.,2),t,str(part[v]),str(joint[v]),clip]
            score=minimum
    print('OFFICE_SKIN',model.id,name,len(frames),worst,turns,flush=True)
    return dict(profile=model.id,station=name,frames=len(frames),minimum=worst,turn=turns)


def main(stride=1, ids=('dragonkin','woman','man'), names=BOXES):
    rows=[]
    for key in ids:
        model=Imported(key)
        for name in names:rows.append(evaluate(model,name,stride))
    if stride==1:
        report='height_skin' if names is DIMENSIONS else 'office_skin'
        (DIRECTORY/(report+'.json')).write_text(json.dumps(rows,indent=2,ensure_ascii=False)+'\n',encoding='utf8')
    bad=[r for r in rows if not r['minimum'] or r['minimum'][0]<-3.0 or r['turn'][0]>50.]
    if bad:
        raise AssertionError(f'Office contact or discontinuity, mm / deg per 120 Hz tick: {bad}')
    print('OFFICE_SKIN_OK',sum(row['frames'] for row in rows),'samples',flush=True)
    return rows


if __name__=='__main__':
    main(names=DIMENSIONS if 'sizes' in sys.argv else BOXES)
