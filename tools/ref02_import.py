"""Extract only the reviewed REF02 motion data. No scene import or repo code execution.

Run with Python 3.10+ and a checkout of the pinned commit. No network, bpy,
pickle or Godot project required. The animation bank is 30 Hz in local bone
space. Each record stores one pelvis vector followed by xyzw quaternions.
"""
from pathlib import Path
from hashlib import sha256
import json
import math
import re
import struct
import sys

OUT = Path(__file__).resolve().parents[1] / 'assets/ref02'
PIN = '0809743c87cc0b60e7a599585482d9fd33cbc31b'
FILES = {
    'Godot/REF02.glb': '7b621c3d0dec33728b9727905fd8eaa72a1b80c4f0e17944816f4303fc34c8f9',
    '动作索引.json': 'c108fb45d77d570ecc6d09314fe56010d5aaf1eeab8ccdea03935e791baf7f4e',
    'Godot/library/fit/heights.tres': 'ee85ea7b261eaa25b38fb3e59bb91599f710dda0b041aac215462319a22104ea',
    'Godot/library/links/flow_clips.gd': '3fbe9577a0274704f9b1b45c76c3f8ef2c5130844d16bd46bffaec37b89ad807',
}


def checked(path, key):
    raw = (path / key).read_bytes()
    if sha256(raw).hexdigest() != FILES[key]:
        raise ValueError(f'Unexpected source {key}. Use {PIN} with core.autocrlf=false')
    return raw


REFERENCES = {
    '动作工具/JogToFlip.glb': '7f28353e2d41dfcc8d5b9a385e0396550486896c85a19f79deeee17f3280668e',
    '动作工具/侧翻参考/Side144.glb': '6633eb7cab8fac776c715c470ab7301e7c287ea5a703644b9f5adf33877c7fe5',
}


def reference_motion(checkout):
    # Keep the two reference takes in their authored rest space. Discard the
    # mannequin, inverse binds, mesh data, materials and other non-animation data.
    for name, digest in REFERENCES.items():
        raw=(checkout/name).read_bytes()
        if sha256(raw).hexdigest()!=digest:
            raise ValueError('Unexpected comparison clip '+name)
        size=struct.unpack_from('<I',raw,12)[0]
        doc=json.loads(raw[20:20+size])
        anim,=doc['animations']
        assert not doc.get('images') and len(doc['buffers'])==1
        content=memoryview(raw)[28+size:]
        nodes=doc['nodes']
        joints=set(doc['skins'][0]['joints'])
        assert joints==set(range(65))
        arm=nodes[-1]
        assert arm['name'] in ('REF00_Rig','Armature')
        root=next(i for i in joints if nodes[i]['name']=='root')
        result={'asset':{'version':'2.0'},'scene':0,'scenes':[{'nodes':[root]}],
                'nodes':nodes[:65],'accessors':[],'bufferViews':[],'animations':[anim]}
        data=bytearray()
        mapping={}
        for channel in anim['channels']:
            assert channel['target']['node'] in joints
        for s in anim['samplers']:
            for key in ('input','output'):
                i=s[key]
                if i not in mapping:
                    src=doc['accessors'][i]
                    view=doc['bufferViews'][src['bufferView']]
                    assert not src.get('byteOffset') and not view.get('byteStride')
                    start=view.get('byteOffset',0)
                    length=view['byteLength']
                    data.extend(bytes(-len(data)%4))
                    result['bufferViews'].append(dict(buffer=0,byteOffset=len(data),byteLength=length))
                    data.extend(content[start:start+length])
                    mapping[i]=len(result['accessors'])
                    result['accessors'].append(dict(src,bufferView=len(result['bufferViews'])-1))
                s[key]=mapping[i]
        result['buffers']=[{'byteLength':len(data)}]
        text=json.dumps(result,separators=(',',':')).encode()
        text+=b' '*(-len(text)%4)
        data.extend(bytes(-len(data)%4))
        header=struct.pack('<4sIII4s',b'glTF',2,28+len(text)+len(data),len(text),b'JSON')
        binary=struct.pack('<I4s',len(data),b'BIN'+bytes(1))+data
        (OUT/Path(name).name).write_bytes(header+text+binary)


def channels(raw):
    magic, version, length, size, chunk = struct.unpack_from('<4sIII4s', raw)
    assert (magic, version, length, chunk) == (b'glTF', 2, len(raw), b'JSON')
    doc = json.loads(raw[20:20+size])
    buf = memoryview(raw)[28+size:]
    assert len(doc['buffers']) == 1 and 'uri' not in doc['buffers'][0]

    def values(index):
        acc = doc['accessors'][index]
        view = doc['bufferViews'][acc['bufferView']]
        assert acc['componentType'] == 5126 and not {'byteStride','extensions'} & view.keys()
        width = {'VEC3':3, 'VEC4':4, 'SCALAR':1}[acc['type']]
        start = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
        return list(struct.iter_unpack('<'+'f'*width, buf[start:start+acc['count']*width*4]))

    nodes = doc['nodes']
    joints = set(doc['skins'][0]['joints'])
    order = []
    bones = []
    def visit(i, parent):
        n = nodes[i]
        assert i in joints and 'matrix' not in n
        assert max(abs(x-1.) for x in n.get('scale',[1.]*3)) < .00001
        order.append(i)
        name = n['name'].lower()
        bones.append(dict(name=name, parent=parent, offset=n.get('translation',[0.]*3),
                          rotation=n.get('rotation',[0.,0.,0.,1.])))
        for child in n.get('children', []):
            visit(child, name)
    visit(next(i for i in joints if nodes[i]['name']=='root'), None)
    assert set(order) == joints and len(order) == len(set(b['name'] for b in bones)) == 65
    hip = order[1]
    assert nodes[hip]['name']=='pelvis'
    motion = bytearray()
    takes = {}
    for anim in doc['animations']:
        name = anim['name']
        tracks = {}
        times = {}
        for item in anim['channels']:
            bone, kind = (item['target'][k] for k in ('node','path'))
            sampler = anim['samplers'][item['sampler']]
            rows = values(sampler['output'])
            if kind != 'rotation' and (bone,kind) != (hip,'translation'):
                expected = nodes[bone].get(kind, [1.]*3 if kind=='scale' else [0.]*3)
                assert max(abs(x-y) for row in rows for x,y in zip(row,expected)) < 1e-4
                continue
            if sampler.get('interpolation','LINEAR') != 'LINEAR':
                assert all(row==rows[0] for row in rows)
            times[bone,kind] = [v for v, in values(sampler['input'])]
            tracks[bone,kind] = rows
        count = len(tracks[hip,'translation'])
        keys = [(hip,'translation')] + [(i,'rotation') for i in order]
        assert len(tracks)==len(keys)
        for key in keys:
            grid = times[key]
            assert len(grid)==len(tracks[key]) and len(grid) in (2,count)
            assert all(abs(t-(count-1)/30.*i/(len(grid)-1)) < 1e-5 for i,t in enumerate(grid))
        takes[name] = dict(offset=len(motion)//4, frames=count)
        for i in range(count):
            for key in keys:
                seq = tracks[key]
                if len(seq)==count:
                    xyz = seq[i]
                else:
                    # Blender may reduce a nearly-static channel to two keys.
                    a,b = seq
                    if sum(x*y for x,y in zip(a,b)) < 0.:
                        b = [-v for v in b]
                    assert max(abs(x-y) for x,y in zip(a,b)) < .0005
                    xyz = [x+(y-x)*i/(count-1) for x,y in zip(a,b)]
                assert all(math.isfinite(x) for x in xyz)
                motion.extend(struct.pack('<'+'f'*len(xyz),*xyz))
    return bones,takes,motion


def extract(checkout):
    glb, source, heights, _ = [checked(checkout, name) for name in FILES]
    bones, takes, motion = channels(glb)
    records = {}
    raw_names = set()
    for i, entry in enumerate(json.loads(source)['动作'], 1):
        code, title = entry['名称'].split(maxsplit=1)
        assert code == f'{i:03}'
        key = entry['主库片段']
        if key+'_Loop' in takes:
            key += '_Loop'
        count = takes[key]['frames']
        assert abs((count-1)/30.-entry['时长秒']) < 1e-5
        raw_names.add(key)
        records[code] = dict(name=entry['动作键'], title=title, take=key, loop=entry['循环'],
                             settings=entry['默认参数'], state=entry['源状态组'],
                             enter=entry['进入条件'], exit=entry['收尾条件'])
    assert len(records)==65 and set(takes)-raw_names=={'BackFlip_R','JogToFlip_R','ScissorFlip_R'}
    trajectories = {}
    for key, n in [('cartwheel',49),('aerial',37)]:
        series = re.search(key+r'_roots = (\[[^]]+\])', heights.decode()).group(1)
        trajectories[key] = json.loads(series)
        assert len(trajectories[key])==n and trajectories[key][0]==0
    meta = dict(schema=1, repository='https://github.com/capjiaer/REF02', commit=PIN,
                files={**FILES,**REFERENCES}, rate=30, sha256=sha256(motion).hexdigest(), bones=bones,
                tracks=takes, movements=records, roots=trajectories)
    OUT.mkdir(parents=True, exist_ok=True)
    reference_motion(checkout)
    (OUT/'bank.bin').write_bytes(motion)
    (OUT/'index.json').write_text(json.dumps(meta,indent=2,ensure_ascii=False)+'\n',
                                  encoding='utf8', newline='\n')
    print('REF02_INPUT_OK',len(takes),'original takes,',len(motion),'bytes,',meta['sha256'])


if __name__ == '__main__':
    extract(Path(sys.argv[1]))
