"""Build the generated runtime library in an isolated, verified project copy.

Invoked via Blender's Python. Paths deliberately stay relative to the checkout
so that the regular offline tests and the editor project use the same files.
"""
import hashlib
import json
from pathlib import Path
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
LIB = 'godot/library/'
BANK = LIB + 'creatures/'
MOVES = LIB + 'motions/'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def project_files(mode):
    pinned = ROOT / 'assets/inputs.sha256'
    result = {'assets/inputs.sha256', 'godot/project.godot', LIB + 'traversal.json',
              MOVES + 'expressions.json'}
    for line in pinned.read_text(encoding='utf8').splitlines():
        result.add(line.split('  ', 1)[1])
    for pattern in ('skeleton/*.py', 'skeleton/*.json', 'tests/*.py', 'tests/*.gd',
                    'godot/*.gd', 'godot/*.tscn', 'godot/*.uid', LIB+'*.gd',
                    LIB+'*.gdshader', LIB+'*.uid', LIB+'links/*.tres', LIB+'links/*.gd', LIB+'links/*.uid'):
        result.update(p.relative_to(ROOT).as_posix() for p in ROOT.glob(pattern) if p.is_file())
    if mode == 'motions':
        for key in profiles():
            result.update([BANK+'humanoid/'+key+'.glb', BANK+'rigs/'+key+'.json'])
    return sorted(result)


def profiles():
    keys = list(json.loads((ROOT / 'skeleton/profiles.json').read_bytes()))
    if not keys or any(not re.fullmatch(r'[A-Za-z][a-zA-Z0-9_-]*', k) for k in keys):
        raise ValueError('Expected a list of safe creature identifiers')
    return keys


def generated(mode):
    result = [BANK+'index.json', MOVES+'humanoid.json']
    for key in profiles():
        if mode == 'build':
            result.extend(['skeleton/blend/rigs/'+key+'.blend', 'skeleton/blend/models/'+key+'.blend',
                           BANK+'rigs/'+key+'.json', BANK+'humanoid/'+key+'.glb'])
        result.extend([BANK+'measurements/'+key+'.json', 'build/bound/'+key+'.glb',
                       MOVES+key+'.paths.json', MOVES+key+'.support.json', MOVES+key+'.res'])
    return result


def within(root, name):
    path = root / name
    if path.resolve() != path or not path.is_relative_to(root):
        raise ValueError(f'Path escapes the project or is a link: {path}')
    return path


def prepare(work, mode):
    work.mkdir(parents=True, exist_ok=False)
    sources = {}
    for name in project_files(mode):
        source, target = within(ROOT, name), within(work, name)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        sources[name] = digest(target)
    manifest = dict(mode=mode, sources=sources, originals={
        name: digest(within(ROOT, name)) for name in generated(mode)})
    (work / 'snapshot.json').write_text(json.dumps(manifest), encoding='utf8')
    print('STAGE_OK', work.name, mode, flush=True)


def publish(work, mode):
    snapshot = json.loads((work / 'snapshot.json').read_bytes())
    if (snapshot['mode'] != mode or set(snapshot['originals']) != set(generated(mode))
            or set(snapshot['sources']) != set(project_files(mode))):
        raise ValueError('Build inputs changed. Rebuild before publishing.')
    for group in ('sources', 'originals'):
        for name, expected in snapshot[group].items():
            if digest(within(ROOT, name)) != expected:
                raise ValueError('Changed during the build: ' + name)
    # Test traces are diagnostic. Do not publish caches, edit-time import
    # metadata or anything from the user's independent asset browser.
    validation = within(work, 'build/validation')
    report = json.loads((validation / 'surface_report.json').read_bytes())
    if not report or {item['profile'] for item in report} != set(profiles()):
        raise ValueError('Surface tests did not finish for this set of bodies')
    traces = [p.relative_to(work).as_posix() for p in validation.iterdir()
              if p.is_file() and p.suffix in {'.bin', '.json'}]
    updates = []
    for name in generated(mode) + traces:
        source, dest = within(work, name), within(ROOT, name)
        if source.stat().st_size == 0:
            raise ValueError('Empty staged file: ' + name)
        if dest.exists() and not dest.is_file():
            raise ValueError('Output path is not a file: ' + name)
        if dest.is_file() and digest(source) == digest(dest):
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        backup = within(work, 'previous/' + name)
        if dest.is_file():
            backup.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(dest, backup)
        updates.append((source, dest, backup))
    # Every candidate already passed the full suite. Same-volume replaces
    # avoid a truncated resource. Restore prior files on a publication error.
    done = []
    try:
        for source, dest, backup in updates:
            source.replace(dest)
            done.append((source, dest, backup))
    except BaseException:
        for source, dest, backup in reversed(done):
            dest.replace(source)
            if backup.is_file():
                backup.replace(dest)
        raise
    print('PUBLISH_OK', work.name, len(done), 'changed files', flush=True)
    if work.resolve() == work and work.parent == ROOT / 'build' / 'staging':
        shutil.rmtree(work)


if __name__ == '__main__':
    operation, identifier, kind = sys.argv[sys.argv.index('--') + 1:]
    if not re.fullmatch('[0-9a-f]{32}', identifier) or kind not in ('build', 'motions'):
        raise ValueError('Invalid staging arguments')
    location = within(ROOT, 'build/staging/' + identifier)
    {'prepare': prepare, 'publish': publish}[operation](location, kind)
