"""Check that derived work files still correspond to the live character library."""
import hashlib
import json
import struct
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
LIB=ROOT/'godot/library'
CREATURES=LIB/'creatures'
MOTIONS=LIB/'motions'
WORK=ROOT/'build/actions'
VIEWS=ROOT/'build/views'


def read(path):
    return json.loads(path.read_bytes())


def equal_digest(path,expected,regenerate):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(1<<20),b''):
            h.update(block)
    if h.hexdigest()!=expected:
        raise ValueError(f'{path} differs from the recorded version. Check local edits before {regenerate}.')


def check():
    registry=read(CREATURES/'index.json')
    actions=read(MOTIONS/'humanoid.json')
    report=read(WORK/'validation.json')
    actors={item['profile']:item for item in report}
    assert len(report)==len(actors) and set(actors)==set(registry['order'])==set(registry['profiles'])
    for key,row in actors.items():
        assert row['actions']==len(actions)
        assert row['bones']==len(read(CREATURES/'rigs'/(key+'.json'))['bones'])
        assert row['maximum_pose_matrix_error']<.0001
        assert row['maximum_rest_matrix_error']<.00002
        for source,tag in [(ROOT/'build/bound'/(key+'.glb'),'motion'),
                           (ROOT/'skeleton/blend/models'/(key+'.blend'),'model'),
                           (MOTIONS/(key+'.paths.json'),'path'),
                           (MOTIONS/'humanoid.json','catalog'),(WORK/(key+'.blend'),'file')]:
            equal_digest(source,row[tag+'_sha256'],'motion.ps1 actions')
        body=CREATURES/'humanoid'/(key+'.glb')
        for data in (CREATURES/'measurements'/(key+'.json'),MOTIONS/(key+'.support.json')):
            meta=read(data)
            assert meta['profile']==key
            equal_digest(body,meta['body_sha256'],'motion.ps1 build')
        for name in ([key,key+'_full'] if registry['profiles'][key]['type']=='winged' else [key]):
            d=VIEWS/name
            meta=read(d/'reference.json')
            equal_digest(body,meta['body_sha256'],'motion.ps1 views')
            assert meta['profile']==key and meta['extensions']==(name!=key)
            assert (d/'reference.blend').stat().st_size>0
            for side in ('front','side','back','sheet'):
                with (d/(side+'.png')).open('rb') as image:
                    header=image.read(24)
                assert header.startswith(b'\x89PNG\r\n\x1a\n')
                if side!='sheet':
                    assert list(struct.unpack('>II',header[16:24]))==meta['viewport_px']
        print('SYNC_OK',key,row['actions'],'actions',row['sampled_frames'],'pose checks',flush=True)
    print('WORKBENCH_OK',flush=True)


if __name__=='__main__':
    if not __debug__:
        sys.exit('Run without -O so validation checks are enabled.')
    try:
        check()
    except FileNotFoundError as exc:
        sys.exit(f'Missing {exc.filename}. Run motion.ps1 build, then actions and views.')
    except ValueError as exc:
        sys.exit(str(exc))
