"""Extract take 143 from the pinned hhtools source. No pickle deserialization.

Usage: python tools/extract_parc.py <take_143.pkl> [--check <take_148.pkl>]
Requires NumPy. Use the shipped skeleton's node order and rest offsets. Pass
--check to independently compare raw 148 against its upstream GLB conversion.
"""
import argparse
import hashlib
import json
import pickletools
import struct
from pathlib import Path

import numpy as np

BANK = Path(__file__).resolve().parents[1] / 'assets' / 'parkour'
TEMPLATE = BANK / 'front-flip-148_sk.glb'
ORIGINAL = {
    143: '1ba3ed49d8c10455817a1afec273ff9982d00719c1084b1bbec7b5d7b71a93a3',
    148: 'cbf7040cad923596950f8375b6f4cdd4d32ef3b9cc20459a601e65e65bf8d2af',
}


def buffers(data):
    return [v for op, v, _ in pickletools.genops(data) if op.name == 'BINBYTES']


def extract(path, take):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != ORIGINAL[take]:
        raise ValueError('Expected the pinned 120 Hz capture '+str(take))
    motion, _metadata = buffers(data)
    pos, root, joints, _contacts = buffers(motion)
    # Cyclic, right-handed basis permutation. Root positions are in metres.
    pos = np.frombuffer(pos,'<f4').reshape(-1,3)[::2, [1,2,0]].copy()
    pos[:,[0,2]] -= pos[0,[0,2]]
    root = np.frombuffer(root,'<f4').reshape(-1,1,4)
    joints = np.frombuffer(joints,'<f4').reshape(-1,14,4)
    q = np.concatenate([root,joints],axis=1)[::2,:,[1,2,0,3]].copy()
    if len(q)!=len(pos) or not np.isfinite(pos).all() or not np.allclose(np.linalg.norm(q,axis=-1),1.):
        raise ValueError('Invalid PARC channels')
    # Select a continuous quaternion hemisphere before interpolation.
    for previous,current in zip(q,q[1:]):
        current[(previous*current).sum(axis=1)<0] *= -1
    return pos,q


def check(template, data, take):
    pos,q = take
    def values(i):
        a=template['accessors'][i]
        v=template['bufferViews'][a['bufferView']]
        offset=v.get('byteOffset',0)+a.get('byteOffset',0)
        return np.frombuffer(data,'<f4',offset=offset,count=v['byteLength']//4).reshape(a['count'],-1)
    anim,=template['animations']
    assert len(anim['channels'])==16
    for channel in anim['channels']:
        target=channel['target']
        ref=values(anim['samplers'][channel['sampler']]['output'])
        if target['path']=='translation':
            assert np.max(abs(ref-pos))<1.e-6
        else:
            rot=q[:,target['node']]
            err=np.minimum(abs(ref-rot).max(axis=1),abs(ref+rot).max(axis=1))
            assert err.max()<1.e-6
    print('PARC_REFERENCE_OK',len(pos),'frames, 16 tracks')


def write(template, pos, q):
    doc={k:template[k] for k in ('scene','scenes','nodes')}
    doc['nodes'][0]['translation']=pos[0].tolist()
    doc.update(asset={'version':'2.0'},accessors=[],bufferViews=[])
    animation=dict(name='moon-turn-143',samplers=[],channels=[])
    doc['animations']=[animation]
    blob=bytearray()
    def add(a,kind):
        idx=len(doc['accessors'])
        doc['bufferViews'].append(dict(buffer=0,byteOffset=len(blob),byteLength=a.nbytes))
        doc['accessors'].append(dict(bufferView=idx,componentType=5126,count=len(a),type=kind,
                                     min=a.min(axis=0).tolist(),max=a.max(axis=0).tolist()))
        blob.extend(a.tobytes())
        return idx
    time=add((np.arange(len(q),dtype='<f4')/60.).reshape(-1,1),'SCALAR')
    for i in range(16):
        rot=i<15
        output=add(q[:,i] if rot else pos,'VEC4' if rot else 'VEC3')
        animation['channels'].append(dict(sampler=i,target=dict(node=i if rot else 0,
                                            path='rotation' if rot else 'translation')))
        animation['samplers'].append(dict(input=time,output=output,interpolation='LINEAR'))
    doc['buffers']=[dict(byteLength=len(blob))]
    header=json.dumps(doc,ensure_ascii=False,separators=(',',':')).encode('utf8')
    header+=b' '*(-len(header)%4)
    out=BANK/'moon-turn-143_sk.glb'
    out.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(header)+len(blob),len(header),b'JSON')
                    +header+struct.pack('<I4s',len(blob),b'BIN\0')+blob)
    print('PARC_OK',out.name,len(pos),'frames')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=Path)
    parser.add_argument('--check',type=Path)
    args=parser.parse_args()
    raw=TEMPLATE.read_bytes()
    length=struct.unpack_from('<I',raw,12)[0]
    model=json.loads(raw[20:20+length])
    if args.check:
        check(model,raw[28+length:],extract(args.check,148))
    write(model,*extract(args.source,143))
