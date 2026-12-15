"""Local, offline integrity checks. Run --record only after reviewing new sources."""
import hashlib
import json
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parent.parent
BANK=ROOT/'assets'
LOCK=BANK/'inputs.sha256'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def record():
    include=[path for path in BANK.rglob('*') if path.is_file() and path!=LOCK
             and path.name!='来源.md' and path.parent!=BANK]
    include.extend((ROOT/'skeleton'/'source'/name for name in ['motion.bin','reference.json']))
    rows=[f'{digest(path)}  {path.relative_to(ROOT).as_posix()}' for path in sorted(include)]
    LOCK.write_text('\n'.join(rows)+'\n',encoding='utf8')


def verify():
    targets=set()
    problems=[]
    for row in LOCK.read_text(encoding='utf8').splitlines():
        expected,name=row.split('  ',1)
        path=(ROOT/name).resolve()
        if not path.is_relative_to(ROOT) or name in targets:
            raise ValueError(name)
        targets.add(name)
        if not path.is_file() or digest(path)!=expected:
            problems.append(name)
    if problems:
        raise ValueError('Missing or changed motion inputs: '+', '.join(problems))
    base=json.loads((ROOT/'skeleton/source/reference.json').read_bytes())
    assert base['source_sha256']==digest(BANK/'mesh2motion/rig-human.blend')
    assert base['motion_sha256']==digest(ROOT/'skeleton/source/motion.bin')
    assert len(base['bones'])==66
    print('INPUTS_OK',len(targets),'pinned source files',flush=True)


if __name__=='__main__':
    if '--record' in sys.argv:
        record()
    verify()
