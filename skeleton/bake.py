"""Bake a standalone exchange GLB and publish the matching animation definition."""
from pathlib import Path
import hashlib,json,struct,sys
import numpy as np
from mathutils import Vector as V, Quaternion as Q
from body import LIBRARY,ROOT
from pose import Bind
from surface import Surface
from links import LINKS
from directional import CYCLES
from catalogue import ORDER,info
import measurements
import ref02
from performance import sequence,TITLES,LOOPS,durations


def load_glb(path):
    raw = path.read_bytes()
    size = struct.unpack_from('<I',raw,12)[0]
    doc = json.loads(raw[20:20+size])
    return doc,bytearray(raw[28+size:28+size+doc['buffers'][0]['byteLength']])


def save_glb(path,doc,data):
    doc['buffers'][0]['byteLength'] = len(data)
    head = json.dumps(doc,separators=(',',':')).encode()
    head += b' '*(-len(head)%4)
    data.extend(bytes(-len(data)%4))
    path.parent.mkdir(parents=True,exist_ok=True)
    with open(path,'wb') as stream:
        stream.write(struct.pack('<4sIII4s',b'glTF',2,28+len(head)+len(data),len(head),b'JSON'))
        stream.write(head)
        stream.write(struct.pack('<I4s',len(data),b'BIN\0'))
        stream.write(data)


def bake(body,path,verify=False):
    doc,data=load_glb(path)
    nodes = doc['nodes']
    index = {nodes[i]['name']:i for i in doc['skins'][0]['joints']}
    r = Bind(body)
    surface=Surface(r,doc,data)
    digest=hashlib.sha256(path.read_bytes()).hexdigest()
    guides=measurements.extract(surface,doc,data,digest)
    from locomotion import fit_prone
    fit_prone(r,surface)
    rest={}
    assert set(r.parent)==set(index)
    for k,parent in r.parent.items():
        node = nodes[index[k]]
        x,y,z,w = node.get('rotation',[0.,0.,0.,1.])
        q = Q((w,x,y,z)).normalized()
        rest[k] = rest[parent] @ q if parent else q
        if parent:
            assert index[k] in nodes[index[parent]]['children']
            assert (rest[parent] @ V(node['translation'])-r.offset[k]).length<2.e-5
    def add_array(xs,kind):
        block=np.array(xs,dtype='<f4')
        data.extend(bytes(-len(data)%4))
        doc['bufferViews'].append(dict(buffer=0,byteOffset=len(data),byteLength=block.nbytes))
        data.extend(block.tobytes())
        meta=dict(bufferView=len(doc['bufferViews'])-1,componentType=5126,
                  count=len(xs), type=kind)
        if kind=='SCALAR':
            meta.update(min=[0.],max=[float(block[-1])])
        doc['accessors'].append(meta)
        return len(doc['accessors'])-1

    clips={}
    actions={}
    paths={}
    clearance={}
    detail_mm={}
    frame_mm={}
    import obstacle_profile
    transfers={}
    reach={}
    doc['animations']=[]
    assert len(ORDER)==len(TITLES) and {k for k,g in ORDER}==set(TITLES)
    for name,group in ORDER:
        label=TITLES[name]
        seconds,speed=durations(name)
        frames=round(seconds*60)+1
        actions[name]=dict(title=label,seconds=seconds,speed=speed,loop=name in LOOPS,frames=frames)
        actions[name].update(info(name,group))
        for event,frame in actions[name]['markers']:
            if not 0 < frame < frames-1:
                raise ValueError(f'{name}: {event} at {frame} outside the interior of 0..{frames-1}')
        if name in LINKS:
            actions[name]['gait_phase']=LINKS[name][4]
        clip = dict(name=name,samplers=[],channels=[])
        clock=add_array(np.linspace(0.,seconds,frames),'SCALAR')
        def channel(k,kind,values):
            output=add_array(values,'VEC4' if kind=='rotation' else 'VEC3')
            clip['channels'].append(dict(sampler=len(clip['samplers']),target=dict(node=index[k],path=kind)))
            clip['samplers'].append(dict(input=clock,output=output,interpolation='LINEAR'))
        poses=sequence(r,name,frames,surface)
        if name in obstacle_profile.CLIPS:
            support=None
            if name=='ref_063':
                support=surface.hands['l']
            elif name=='ref_062':
                support=np.flatnonzero(np.isin(surface.joint,('foot_r','ball_r','ball_leaf_r')))
            transfers[name]=obstacle_profile.profile(surface.part,(surface.skin(p) for p in poses),support)
            if name=='ref_064':
                transfers[name]['grip_mm']=obstacle_profile.grip_anchors(surface,poses)
        assert len(poses)==frames, (name,len(poses),frames)
        surface.extend_reach(reach,name,poses)
        if verify:
            clips[name]=poses
        actions[name]['requires_path']=hasattr(poses[0],'travel')
        actions[name]['check_space']=('flip' in name or name.endswith('roll') or name in ('step_left','step_right')
                                     or group=='特技' or ref02.has_clearance(name))
        if actions[name]['check_space']:
            # Side flips and dodges may borrow early lateral travel to
            # leave a wall. Keep exact limb bounds before applying root motion.
            lateral = name in ('ref_053', 'ref_054', 'ref_058', 'ref_059', 'step_left', 'step_right',
                               'sideflip', 'sideflip_left', 'run_sideflip', 'run_sideflip_left')
            clearance[name],detail_mm[name],local=surface.clearance(poses,per_frame=lateral)
            if local:frame_mm[name]=local
        if hasattr(poses[0],'travel'):
            paths[name] = [[round(v,6) for v in p.travel] for p in poses]
        channel('pelvis','translation',[list(rest['root'].inverted() @ p.hip) for p in poses])
        for k,parent in r.parent.items():
            if not parent:
                continue
            values=[]
            prior=None
            for p in poses:
                q = ((p.delta(parent) @ rest[parent]).inverted() @ p.delta(k) @ rest[k]).normalized()
                if prior and q.dot(prior)<0:
                    q.negate()
                values.append([q.x,q.y,q.z,q.w])
                prior=q
            channel(k,'rotation',values)
        doc['animations'].append(clip)
    if verify:
        sys.path.insert(0,str(ROOT/'tests'))
        from kinematics import evaluate
        evaluate(clips)
    out=ROOT/'build'/'bound'/(body.key+'.glb')
    measurements.publish(guides)
    save_glb(out,doc,data)
    meta=LIBRARY/'motions'/'humanoid.json'
    meta.parent.mkdir(parents=True,exist_ok=True)
    meta.write_text(json.dumps(actions,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    (meta.parent/(body.key+'.paths.json')).write_text(json.dumps(paths)+'\n',encoding='utf-8')
    assert set(reach)=={'ground','leap','vertical','prone','reverse',*CYCLES}
    contact={'profile':body.key,'body_sha256':digest,
             'support':surface.contact_profile(),'clearance':clearance,'clearance_detail_mm':detail_mm,
             'reach':reach,'transfers':transfers,'clearance_frames_mm':frame_mm}
    (meta.parent/(body.key+'.support.json')).write_text(json.dumps(contact,separators=(',',':'))+'\n',encoding='utf-8')
    print('BAKED',body.key,len(actions),'takes',flush=True)
