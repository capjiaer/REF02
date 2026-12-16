"""Full four-weight skinning of the actual Godot poses captured at 120 Hz."""
import json
import struct
import sys
from pathlib import Path

import numpy as np

ROOT=Path(__file__).resolve().parent.parent
sys.path.insert(0,str(ROOT/'skeleton'))
sys.path.insert(0,str(ROOT/'tests'))
from surface import channel,penetration
from tail_clearance import TailClearance

DIRECTORY=ROOT/'build/validation'
COURT=json.loads((ROOT/'godot/library/traversal.json').read_bytes())
EPISODES={'crawl':'roof','wall_down':'high','wall_drop':'high','mantle_down':'roof',
          'mantle_drop':'roof','vault':'bar','run_vault':'bar',
          'mantle_brace':'roof','wall_brace':'high','free':None,'footwork':None,'chain':None,
          'brake_roof':'roof','brake_bar':'bar','brake_wall':'high','wall_spin':'high',
          'wall_front':'high','wall_back':'high','wall_rebound':'high','roof_chain':'roof'}


# Independent windows in the donor's 60 Hz timeline. A penetration test
# alone would pass with a hand floating several centimetres off the ledge.
LOAD_WINDOWS={
    'wall':(25,65,'lr'), 'mantle':(18,36,'l'),
    'vault':(17,37,'lr'), 'run_vault':(20,24,'r'),
    'wall_down':(86,120,'lr'), 'mantle_down':(86,120,'lr'),
    'ledge_recover':(0,26,'lr'), 'ledge_brace':(0,None,'lr'),
}


def contact_windows(info):
    events=info['events']+[[info['frames'],'']]
    masks={side:np.zeros(info['frames'],bool) for side in 'lr'}
    for i,(first,clip) in enumerate(events[:-1]):
        if clip not in LOAD_WINDOWS:
            continue
        a,b,sides=LOAD_WINDOWS[clip]
        if i and events[i-1][1]=='ledge_brace' and clip.endswith('_down'):
            # The release resumes a previously interrupted down clip.
            a,b=0,5
        last=events[i+1][0]
        start=first+2*a
        stop=last if b is None else first+2*b+1
        if start>=last:
            raise AssertionError((clip,first,last,'missing support phase'))
        for side in sides:
            masks[side][start:min(stop,last)]=True
    return masks


def measure_turn(names,frames,resets,extra=()):
    # The unweighted controller root is allowed to transfer its yaw to the
    # model on release. Observe the actual world orientation of the body.
    keys=('pelvis','spine_03','head','hand_l','hand_r','foot_l','foot_r')+extra
    keys+=tuple(k for k in names if k.startswith(('tail_','wing_')))
    matrices=frames[:,[names.index(k) for k in keys],:3]
    dots=(matrices[1:]*matrices[:-1]).sum(axis=(2,3))
    theta=np.rad2deg(np.arccos(np.clip((dots-1.)*.5,-1.,1.)))
    # The free-action harness teleports back to R between separate takes.
    # Do not compare the last idle of one take with another spawn. Keep
    # every frame of actual release, facing transfer and landing.
    for start in resets:
        if start:
            theta[start-1,:]=0.
    frame,j=np.unravel_index(theta.argmax(),theta.shape)
    return round(float(theta[frame,j]),3),f'{keys[j]}@{frame+1}'


class Imported:
    def __init__(self,id):
        self.id=id
        names=json.loads((DIRECTORY/(id+'.json')).read_bytes())
        self.names=names
        raw=(ROOT/'godot/library/creatures/humanoid'/(id+'.glb')).read_bytes()
        size=struct.unpack_from('<I',raw,12)[0]
        doc=json.loads(raw[20:20+size])
        data=raw[28+size:]
        joints=np.array([names.index(doc['nodes'][j]['name']) for j in doc['skins'][0]['joints']])
        ps,js,ws,parts=[],[],[],[]
        for mesh in doc['meshes']:
            for prim in mesh['primitives']:
                attrs=prim['attributes']
                p,j,w=[channel(doc,data,attrs[key]) for key in ('POSITION','JOINTS_0','WEIGHTS_0')]
                ps.append(p)
                js.append(joints[j])
                ws.append(w)
                parts.extend([mesh['name']]*len(p))
        p=np.concatenate(ps)
        ids=np.concatenate(js)
        w=np.concatenate(ws)
        assert np.isfinite(p).all() and np.max(np.abs(w.sum(axis=1)-1))<1.e-4
        self.parts=np.asarray(parts)
        self.joint=np.asarray(names)[ids[np.arange(len(ids)),np.argmax(w,axis=1)]]
        self.tail=TailClearance(ROOT/'godot/library/creatures/rigs'/(id+'.json'),
                                self.names,self.parts,p,self.joint)
        self.arms=np.array([k.split('_')[0] in ('hand','thumb','pinky','index','middle','ring') for k in self.joint])
        self.hands={side:np.flatnonzero(self.arms & np.char.endswith(self.joint,'_'+side)) for side in 'lr'}
        self.groups=[]
        v=np.column_stack([p,np.ones(len(p),np.float32)])
        for k in np.unique(ids):
            rows,cols=np.nonzero((ids==k)&(w>0))
            if len(rows):
                self.groups.append((k,rows,v[rows]*w[rows,cols,None]))

    def capture(self,episode):
        path=DIRECTORY/(self.id+'.'+episode)
        info=json.loads(Path(str(path)+'.json').read_bytes())
        frames=np.fromfile(str(path)+'.bin',dtype='<f4').reshape(-1,len(self.names),4,3)
        assert len(frames)==info['frames'] and info['hz']==120 and np.isfinite(frames).all()
        return info,frames

    def skin(self,batch):
        xyz=np.zeros((len(self.parts),len(batch),3),np.float32)
        # Accumulate with vertex-major layout so each scatter writes the whole batch.
        for k,rows,local in self.groups:
            xyz[rows]+=np.transpose(local@batch[:,k],(1,0,2))
        return xyz.transpose(1,0,2)

    def verify_roll(self,frames,clip,first,tag):
        # Relative to the receiving wrist in the shared CMU 127_23 take.
        shift={'roll':-9,'run_roll':0,'landing_roll':6}[clip]
        start=first+2*(42+shift)-1
        end=first+2*(49+shift)
        xyz=self.skin(frames[start:end])[:,self.hands['l']]
        gap=xyz[:,:,1].min(1)
        centre=xyz.mean(1)
        drift=np.linalg.norm((centre-centre.mean(0))[:,[0,2]],axis=1).max()
        self.contact[tag+'_l']=dict(gap_mm=round(float(gap.max())*1000.,3),
              sample=start+int(gap.argmax()),horizontal_radius_mm=round(1000.*float(drift),3))
        assert drift<.007,(self.id,clip,'dive roll hand slides',drift)
        # Catch a hand floating over the floor on the way to shoulder
        # support. There is no separate airborne phase along the back.
        for a in range(end,end+44,11):
            low=self.skin(frames[a:a+11])[:,:,1].min(1)
            assert low.max()<.028,(self.id,clip,'unloaded back',a,low.max())

    def verify(self,episode):
        info,frames=self.capture(episode)
        self.contact={}
        self.rebound=None
        self.tail.start()
        self.turn=measure_turn(self.names,frames,info.get('resets',[]))
        if episode=='footwork':
            required={'strafe_left','strafe_right','walk_back','crouch_left','crouch_right',
                      'crouch_back','pivot_left','pivot_right'}
            assert required.issubset(info['clips']),info
            return self.verify_floor(frames,episode)
        if episode=='chain':
            rolls=[at for at,clip in info['events'] if clip=='landing_roll']
            assert len(rolls)==2 and len(info['resets'])==2,info
            for i,start in enumerate(rolls):
                self.verify_roll(frames,'landing_roll',start,'landing_roll_'+str(i))
            return self.verify_floor(frames,episode)
        if episode=='free':
            assert len(info['resets'])==20 and info['resets'][0]==0
            required={'frontflip','sideflip','sideflip_left','run_backflip','run_roll','jump_air',
                      'run_sideflip_left','run_sideflip','step_left','step_right',
                      'roundoff_backflip','run_roundoff_backflip','moon_twist','run_moon_twist'}
            assert required.issubset(info['clips']),info
            for clip in ('roll','run_roll'):
                self.verify_roll(frames,clip,info['clips'][clip],clip)
            for key,entry in [('roundoff_backflip',171),('run_roundoff_backflip',234)]:
                for side,start,end in [('r',281,289),('l',286,292)]:
                    # The first recorded sample is one physics tick after
                    # the key, while the source clock runs at 60 Hz.
                    a=info['clips'][key]+2*(start-entry)-1
                    b=info['clips'][key]+2*(end-entry)
                    points=self.skin(frames[a:b])[:,self.hands[side]]
                    gap=points[:,:,1].min(1)
                    centre=points.mean(1)
                    drift=np.linalg.norm(centre-centre.mean(0),axis=1).max()
                    self.contact[key+'_'+side]=dict(gap_mm=round(float(gap.max())*1000.,3),
                        sample=a+int(gap.argmax()),horizontal_radius_mm=round(1000.*float(
                        np.linalg.norm((centre-centre.mean(0))[:,[0,2]],axis=1).max()),3))
                    assert drift<.007,(self.id,key,side,'palm slips',drift)
            return self.verify_floor(frames)
        elif episode=='wall_rebound':
            # Donor 044 has its loaded interval at 359..364. The character
            # faces +Z in this coordinate frame and the wall front is Z=0.
            first=info['clips']['wall_rebound']
            a,b=first+2*(359-335)-1,first+2*(364-335)
            mask=np.isin(self.joint,['foot_r','ball_r','ball_leaf_r'])
            shoe=self.skin(frames[a:b])[:,mask]
            gap=-shoe[:,:,2].max(axis=1)
            centre=shoe.mean(axis=1)
            drift=np.linalg.norm((centre-centre.mean(axis=0))[:,:2],axis=1).max()
            self.rebound=dict(gap_mm=round(1000.*float(gap.max()),3),
                              radius_mm=round(1000.*float(drift),3))
            assert gap.max()<.009 and drift<.009,(self.id,'shoe lost contact',self.rebound)
        elif episode in ('wall_front','wall_back','roof_chain'):
            assert ('backflip' if episode=='wall_back' else 'frontflip') in info['clips'],info
            if episode=='roof_chain':
                self.verify_roll(frames,'landing_roll',info['clips']['landing_roll'],'roof_roll')
        elif episode.endswith('_brace'):
            assert {'ledge_brace','ledge_recover'}.issubset(info['clips']),info
        elif episode=='wall_spin':
            for name in ('pivot_left','pivot_right'):
                assert sum(clip==name for _,clip in info['events'])==4,info
        elif episode.startswith('brake_'):
            assert {'idle','crouch_enter','crouch_idle','crouch_exit','jump_start','jump_air',
                    'jump_land'}.issubset(info['clips']),info
            assert any(name.startswith('run_stop') for name in info['clips']),info
            for key in ('jump_start','jump_air','jump_land'):
                assert sum(name==key for _,name in info['events'])==1,info
        else:
            assert episode in info['clips'],info
        if episode=='crawl':
            assert 'crawl_back' in info['clips'],info
        hand_masks=contact_windows(info)
        kind=EPISODES[episode]
        spec=COURT[kind]
        height,depth=spec['height'],spec['depth']
        count=len(self.parts)
        worst=(-np.inf,'')
        floor=(-np.inf,'')
        def peak(d,worst):
            i=d.argmax()
            if d[i]>worst[0]:
                row=int(i%count)
                worst=(float(d[i]),f'{self.parts[row]}/{self.joint[row]}@{begin+i//count}')
            return worst
        for begin in range(0,len(frames),16):
            batch=frames[begin:begin+16]
            block=self.skin(batch)
            self.tail.check(batch,block,begin)
            for side,mask in hand_masks.items():
                active=np.flatnonzero(mask[begin:begin+len(block)])
                if not len(active):
                    continue
                hand=block[active[:,None],self.hands[side]]
                dz=np.maximum(0.,np.maximum(-hand[:,:,2],hand[:,:,2]-depth))
                gap=np.hypot(hand[:,:,1]-height,dz).min(1)
                i=gap.argmax()
                peak_mm=round(float(gap[i])*1000.,3)
                if side not in self.contact or peak_mm>self.contact[side]['gap_mm']:
                    self.contact[side]=dict(gap_mm=peak_mm,sample=int(begin+active[i]))
            xyz=block.reshape(-1,3)
            assert np.isfinite(xyz).all()
            inside=penetration(xyz,height,depth)
            if kind=='roof':
                # Test the flat top as well as the two side walls.
                slab=np.minimum(inside,xyz[:,1]-(height-spec['slab']))
                walls=np.minimum(inside,np.abs(xyz[:,0])-1.41)
                inside=np.maximum(slab,walls)
            worst=peak(inside,worst)
            floor=peak(-xyz[:,1],floor)
        print('SKIN',self.id,episode,len(frames),'frames',count,'vertices',
              'slab %.2f mm'%(-worst[0]*1000),worst[1],
              'floor %.2f mm'%(-floor[0]*1000),floor[1],flush=True)
        return [worst,floor]

    def verify_floor(self,frames,episode='free'):
        """Humans on an open plane only need the floor normal. Tail checks need XYZ."""
        worst=(-np.inf,'')
        size=16 if self.tail.active else 60
        for begin in range(0,len(frames),size):
            batch=frames[begin:begin+size]
            if self.tail.active:
                block=self.skin(batch)
                self.tail.check(batch,block,begin)
                y=block[:,:,1].T
            else:
                y=np.zeros((len(self.parts),len(batch)),np.float32)
                for k,rows,local in self.groups:
                    y[rows]+=local@batch[:,k,:,1].T
            assert np.isfinite(y).all()
            row,index=np.unravel_index(y.argmin(),y.shape)
            if -y[row,index]>worst[0]:
                worst=(-float(y[row,index]),f'{self.parts[row]}/{self.joint[row]}@{begin+index}')
        print('SKIN',self.id,episode,len(frames),'frames',len(self.parts),'vertices',
              'floor %.2f mm'%(-1000*worst[0]),worst[1],flush=True)
        return [(0.,'open ground'),worst]

if __name__=='__main__':
    errors=[]
    report=[]
    for id in ('dragonkin','woman','man'):
        model=Imported(id)
        for episode in EPISODES:
            obstacle,floor=model.verify(episode)
            info,_=model.capture(episode)
            report.append(dict(profile=id,episode=episode,hz=info['hz'],frames=info['frames'],
                               max_turn_degrees=model.turn[0],max_turn_at=model.turn[1],
                               loaded_hand_worst=model.contact,wall_foot=model.rebound,tail_core=model.tail.worst,
                               vertices=len(model.parts),slab_clearance_mm=round(-1000*obstacle[0],3) if EPISODES[episode] else None,
                               floor_clearance_mm=round(-1000*floor[0],3),nearest=[obstacle[1],floor[1]]))
            if model.tail.active and model.tail.limit<0.:
                errors.append((id,episode,'tail intersects body or wing',model.tail.worst))
            if model.turn[0]>30.:
                errors.append((id,episode,'discontinuous rotation at 120 Hz',model.turn))
            if EPISODES[episode] and episode not in ('crawl','wall_spin','wall_rebound') and not episode.startswith('brake_') and not model.contact:
                errors.append((id,episode,'missing loaded palms'))
            if any(v['gap_mm']>9. for v in model.contact.values()):
                errors.append((id,episode,'hand loses support',model.contact))
            if obstacle[0]>0. or floor[0]>.0005:
                errors.append((id,episode,obstacle,floor))
    (DIRECTORY/'surface_report.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf8')
    assert not errors,errors
    print('SKIN_OK',flush=True)
