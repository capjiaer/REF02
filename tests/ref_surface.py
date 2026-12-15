"""Skinned contact audit of actual 120 Hz controller output, including blends."""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parent))
from check_surface import Imported, DIRECTORY, measure_turn

# Measured collision boxes of the four training stations, world coordinates.
BOXES={
    'ref_wall':((28,0,-3),(34,5,0)),
    'ref_left':((37.8,0,-12),(38.2,3.3,2)),
    'ref_right':((37.8,0,-12),(38.2,3.3,2)),
    'ref_step':((42.5,0,-5),(47.5,.50,0)),
    'ref_free':None,
    'pick_flips':None,'pick_jump':None,'pick_moves':None,
}


def audit(model,name):
    meta,frames=model.capture(name)
    catalog=json.loads((Path(__file__).resolve().parents[1]/"godot/library/motions/humanoid.json").read_bytes())
    assert meta['name']==name
    box=BOXES[name]
    model.tail.start()
    lows=[]
    gaps=[]
    touches={}
    worst={}
    def near(test,values,begin):
        sample,vertex=np.unravel_index(values.argmin(),values.shape)
        v=float(values[sample,vertex])
        if test not in worst or worst[test]['mm']>v*1000:
            at=sample+begin
            move=next(c for i,c in reversed(meta['events']) if i<=at)
            worst[test]=dict(mm=round(v*1000,4),sample=int(at),move=move,
                             part=str(model.parts[vertex]),bone=str(model.joint[vertex]))
    for begin in range(0,len(frames),24):
        batch=frames[begin:begin+24]
        v=model.skin(batch)
        assert np.isfinite(v).all()
        model.tail.check(batch,v,begin)
        near('ground',v[:,:,1],begin)
        lows.extend(v[:,:,1].min(1))
        if box:
            outside=np.maximum(box[0][0]-v[:,:,0],v[:,:,0]-box[1][0])
            for k in (1,2):
                outside=np.maximum(outside,np.maximum(box[0][k]-v[:,:,k],v[:,:,k]-box[1][k]))
            near('panel',outside,begin)
            gaps.extend(outside[:,model.parts=='Mannequin'].min(1))
    for move,first in meta['clips'].items():
        if move in ('ref_056','ref_057'):
            for side,a,b in [('l',39,48),('r',48,58)]:
                if move=='ref_057':
                    side='l' if side=='r' else 'r'
                # The contact annotation uses source ticks. The actor runs
                # the take at the REF02 play rate on the physics clock.
                rate=catalog[move]['play_rate']
                start=first+int(np.ceil(a*meta['hz']/(60*rate)))-1
                stop=first+int(b*meta['hz']/(60*rate))
                assert stop>start+7
                xyz=model.skin(frames[start:stop])[:,model.hands[side]]
                hands=xyz.mean(1)
                radius=np.linalg.norm((hands-hands.mean(0))[:,[0,2]],axis=1)
                touches[move+'_'+side]=dict(gap_mm=round(1000*float(xyz[:,:,1].min(1).max()),3),
                                             drift_mm=round(1000*float(radius.max()),3))
    turn=measure_turn(model.names,frames,meta.get('resets',[]))
    report=dict(profile=model.id,episode=name,frames=len(frames),hz=meta['hz'],
                vertices=len(model.parts),limits=worst,turn=turn,hands=touches,tail=model.tail.worst)
    if gaps:
        contacts={}
        for first,key in meta['events']:
            if not key or not key.startswith('ref_'):
                continue
            end=next((i for i,_ in meta['events'] if i>first),len(frames))
            if end-first>18:
                value=np.array(gaps[first+16:end])*1000
                contacts[key]=[round(float(np.min(value)),2),round(float(np.median(value)),2)]
        report['body_contact_mm']=contacts
    print('REF_SKIN',model.id,name,len(frames),worst,'turn',turn,flush=True)
    return report


def main():
    failures=[]
    rows=[]
    for profile in ('dragonkin','woman','man'):
        model=Imported(profile)
        for episode in BOXES:
            rec=audit(model,episode)
            rows.append(rec)
            if any(p['mm']<-.5 for p in rec['limits'].values()):
                failures.append((profile,episode,'surface',rec['limits']))
            if rec['turn'][0]>30:
                failures.append((profile,episode,'rotation',rec['turn']))
            if model.tail.active and model.tail.limit<0:
                failures.append((profile,episode,'tail',model.tail.worst))
            if episode=='ref_free':
                if len(rec['hands'])!=4 or any(v['gap_mm']>10 or v['drift_mm']>15 for v in rec['hands'].values()):
                    failures.append((profile,episode,'palm contact',rec['hands']))
    (DIRECTORY/'ref_surface.json').write_text(json.dumps(rows,indent=2)+'\n',encoding='utf8')
    assert not failures,failures
    print('REF_SKIN_OK',sum(item['frames'] for item in rows),'frames',flush=True)


if __name__=='__main__':
    main()
