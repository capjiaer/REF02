"""Fit MakeHuman's CC0 topology to a body profile in metres, +Y up, +Z front.

Run with Blender's Python or CPython + NumPy. Only graphical asset data is
read. No addon is required. Proxies use the original HM08 vertex ordering and measurements.
"""
from collections import defaultdict
import gzip
import json
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SOURCE = ROOT / 'assets' / 'human'
LIBRARY = ROOT / 'godot' / 'library'
PROFILES = json.loads((HERE / 'profiles.json').read_text(encoding='utf-8'))


def read_obj(path):
    coords, tex, faces, polys, labels = [], [], [], [], []
    group = ''
    with open(path, encoding='utf-8-sig', errors='replace') as src:
        for line in src:
            if line.startswith('v '):
                coords.append([float(n) for n in line.split()[1:4]])
            elif line.startswith('vt '):
                tex.append([float(n) for n in line.split()[1:3]])
            elif line.startswith('g '):
                group = line.split()[1]
            elif line.startswith('f '):
                items = [n.split('/') for n in line.split()[1:]]
                faces.append(tuple(int(n[0])-1 for n in items))
                polys.append(tuple(int(n[1])-1 for n in items if len(n) > 1 and n[1]))
                labels.append(group)
    return np.array(coords), np.array(tex), faces, polys, labels


def weights4(it):
    result = sorted(((n, f) for n, f in it if f > .0001), key=lambda p: -p[1])[:4]
    total = sum(x for _, x in result)
    return {n: float(f / total) for n, f in result}


def mix_weights(rows, factors):
    total = defaultdict(float)
    for w, f in zip(rows, factors):
        for name, x in w.items():
            total[name] += f * x
    return weights4(total.items())


def ramp(t):
    t = np.clip(t, 0., 1.)
    return t*t*(3.-2.*t)


class Body:
    def __init__(self, key):
        self.key = key
        self.spec = spec = PROFILES[key]
        self.winged = spec['type'] == 'winged'
        self.male = spec['model'] == 'male'
        self.groups = json.loads((SOURCE / 'mesh_metadata/basemesh_vertex_groups.json').read_bytes())
        self.joints = json.loads((SOURCE / 'rigs/standard/rig.game_engine.json').read_bytes())
        geo = read_obj(SOURCE / "3dobjs/base.obj")
        self.v, self.uv, self.faces, self.fuv, self.groups_face = geo
        self.skin = json.loads((SOURCE / 'rigs/standard/weights.game_engine.json').read_bytes())['weights']
        self.weights = [{} for _ in self.v]
        for name, entries in self.skin.items():
            for i, w in entries:
                self.weights[i][name if name != 'Root' else 'root'] = w
        self.weights = [weights4(w.items()) for w in self.weights]
        self.count = self.groups['body'][0][1]+1
        if not all(self.weights[:self.count]):
            raise ValueError("Base body vertices must have bone weights")
        self._shape()
        self._fit()
        self.points = {}
        self.ends = {}
        self._joints()

    def ids(self, group):
        return np.concatenate([np.arange(a, b+1) for a, b in self.groups[group]])

    def joint(self, group):
        return self.v[self.ids('joint-' + group)].mean(axis=0)

    def _shape(self):
        spec, gender = self.spec, self.spec['model']
        targets = spec['targets'].copy()
        for ethnicity, f in [('asian', .55), ('caucasian', .37), ('african', .08)]:
            targets[f'macrodetails/{ethnicity}-{gender}-young'] = f
        for m, f in [('average', 1-spec['muscle']), ('max', spec['muscle'])]:
            targets[f'macrodetails/universal-{gender}-young-{m}muscle-averageweight'] = f
            sub = f'{gender}-young-{m}muscle-averageweight-idealproportions'
            targets[f'macrodetails/proportions/{sub}'] = f * spec['proportions']
        for name, scale in targets.items():
            with gzip.open(SOURCE / 'targets' / (name + '.target.gz')) as stream:
                if not stream.peek(1):  # Neutral muscle targets are empty.
                    continue
                diff = np.loadtxt(stream, ndmin=2)
            if name.endswith('-ear-shape-pointed') and spec.get('ear_extension_m',0.):
                # MPFB exposes the taper as a vertical/backward displacement.
                # Reorient that same mask out past the sides of long hair.
                sign=1. if '/l-' in name else -1.
                taper=np.maximum(0.,diff[:,2])/diff[:,2].max()
                diff[:,1]+=10.*sign*spec['ear_extension_m']*taper
                diff[:,2]*=.52
                diff[:,3]*=.82
            self.v[diff[:, 0].astype(int)] += scale * diff[:, 1:]
        self.v *= .1

    def _fit(self):
        """Apply the same continuous warp to body, anatomical markers and clothes guides."""
        spec = self.spec
        foot_y = self.v[:self.count, 1].min()
        self.v[:, 1] -= foot_y
        x, y, _ = self.v.copy().T
        hip = self.joint(self.joints['thigh_l']['head']['cube_name'][6:])
        sh = self.joint('l-shoulder')
        ax = abs(x)
        mask = ramp((ax - .085) / .08) * ramp((y-hip[1]+.1) / .24)
        mask = np.maximum(mask, ramp((ax-.165) / .075))
        self.v[:, 0] += np.sign(x)*sh[0]*(spec['shoulders']-1.)*mask
        reach = ramp((ax - sh[0]) / .09)
        pivot = sh.copy()
        pivot[0] = 0
        add = self.v - pivot
        add[:, 0] -= np.sign(x)*sh[0]*spec['shoulders']
        self.v += add * ((spec['arms']-1.)*reach[:, None])
        hipmask = (1.-ramp((y-hip[1]-.04)/.19))*(1.-ramp((ax-.165)/.11))*ramp((y-.19)/.55)
        self.v[:, 0] += x * hipmask * (spec['hips']-1.)
        self.v[:, 1] += (spec['legs']-1.) * np.clip(y-.11, 0., hip[1]-.11)
        if self.winged:
            # Stylised facial proportions on the same adult topology.
            center = self.joint('head')
            head = ramp((self.v[:, 1]-center[1]+.072)/.085) * (1-ramp((ax-.112)/.05))
            self.v += (self.v-center) * np.array([.095, .06, .075]) * head[:, None]
        self.sole = .018
        scale=(spec['height'] - self.sole)/self.v[:self.count, 1].max()
        self.face_scale=scale*(np.array([1.095,1.06,1.075]) if self.winged else np.ones(3))
        self.v *= scale
        ankle = self.joint('l-ankle')
        self.v += [0., self.sole, -ankle[2]-.04]
        self.height = float(self.v[:self.count, 1].max())

    def _joints(self):
        # Keep an anatomical A rest. A virtual T is used by the motion adapter.
        self.points['root'] = np.zeros(3)
        self.ends['root'] = np.array([0., 0., .12])
        for k, d in self.joints.items():
            if k == 'Root':
                continue
            self.points[k] = self.joint(d['head']['cube_name'][6:])
            self.ends[k] = self.joint(d['tail']['cube_name'][6:])
        for side in 'lr':
            self.ends['hand_'+side] = self.points['middle_01_'+side].copy()
            for finger in ('index', 'middle', 'ring', 'pinky', 'thumb'):
                self._leaf(finger+'_03_'+side, finger+'_04_leaf_'+side)
            self._leaf('ball_'+side, 'ball_leaf_'+side)
        self._leaf('head', 'head_leaf')
        assert len(self.points) == 66

    def _leaf(self, name, tip):
        p, q = self.points[name], self.ends[name]
        self.points[tip] = q.copy()
        self.ends[tip] = q+(q-p)*min(.4, .021 / np.linalg.norm(q-p))


if __name__ == '__main__':
    for key in PROFILES:
        b = Body(key)
        print(key, 'height', b.height, 'shoulders', 2*b.points['upperarm_l'][0],
              'hips', 2*b.points['thigh_l'][0])
        if key == 'woman':
            for k, p in b.points.items():
                if not k.endswith('_r') and not ('_0' in k and k.endswith('_l')):
                    print(k, p.round(3), b.ends[k].round(3))
            print('tights', sum(bool(b.weights[i]) for i in b.ids('helper-tights')))
            for g in ('helper-l-eye', 'helper-hair', 'joint-l-eye'):
                v = b.v[b.ids(g)]
                print(g, v.min(0).round(3), v.max(0).round(3))
