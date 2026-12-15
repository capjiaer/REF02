"""Adapter for the pinned REF02 action bank.

Read the donor's A rest, undo its arm offset in world axes, then apply the
same canonical T→A correction used by the local optical library. Only the
pelvis translates. The target keeps its own limb lengths and extra branches.
"""
import json
from functools import lru_cache

import numpy as np
from body import ROOT
from pose import Pose, V, Q, X, Y, Z, step, rot, sat

BANK = ROOT/'assets/ref02'
INDEX = json.loads((BANK/'index.json').read_bytes())
DATA = np.fromfile(BANK/'bank.bin',dtype='<f4')
VARIANTS = json.loads((BANK/'variants.json').read_bytes())['tracks']
ALT = np.fromfile(BANK/'variants.bin',dtype='<f4')
EXTRA = {'ref_060_old':'compare/Jog', 'ref_043_flow':'flow/JogToFlip',
         'ref_043_flow_r':'flow/JogToFlip_R', 'ref_061_flow':'flow/ScissorFlip',
         'ref_061_flow_r':'flow/ScissorFlip_R'}
SAMPLES = {'ref_043_root':('JogToFlip',37,30), 'ref_144':('Side144',145,60)}
BONES = INDEX['bones']
BASE = {int(k):v for k,v in INDEX['movements'].items()}
PREFIX = 'ref_'
COMBO = 'ref_slide'
# Distinct roles enter the preferred groups. Every remaining donor curve
# is also baked for all body profiles and exposed under its original number.
GROUPS = {
    '基本步态': [60,55],
    '面向镜头前方': [6,7,8,9],
    '低姿移动': [27,30,31],
    '翻滚与闪步': [65],
    '空翻': [58,59,61],
    '特技': [56,57],
    '障碍': [62],
    '攀附移动': range(35,42),
    '贴墙跑跳': range(49,53),
    '滑铲分段': range(46,49),
}
# Local +X is character left. Vertical and lateral climbing cycles use
# the same convention as ground movement.
AXES = {2:Z,3:X,4:-X,5:-Z,10:Z,23:Z,24:-Z,25:X,26:-X,28:Z,29:-Z,6:(Z+X).normalized(), 7:(Z-X).normalized(), 8:(X-Z).normalized(),
        9:(-X-Z).normalized(), 30:X, 31:-X, 38:Y, 39:-Y, 40:X, 41:-X, 49:Z, 50:Z, 60:Z}
CMU = {56:'90_02', 57:'90_02', 58:'90_08', 59:'90_08', 60:'09_01', 61:'85_06'}
UAL2 = {*range(2,10),13,14,17,18,19,34,42,43,*range(46,53),62,63,64}
FLIPS = (43,44,58,59,61)
CART = (56,57)
FLOOR_SKILLS = (*FLIPS,*CART,45,53,54,65)
ORDER = []
TAKES = {}
TITLES = {}
LOOPS = set()


def register(number, group, suffix='', extra=''):
    key = f'{PREFIX}{number:03}'+suffix
    ORDER.append((key,group))
    TAKES[key] = number
    TITLES[key] = BASE[number]['title']+extra
    if BASE[number]['loop']:
        LOOPS.add(key)


for group, members in GROUPS.items():
    for number in members:
        register(number,group)
        if number==61:
            register(number,group,'_r',' · 换脚')
ORDER.append((COMBO,'翻滚与闪步'))
TITLES[COMBO] = '滑铲 · 入地到收身'
TAKES[COMBO] = 46
PRIMARY = set(TAKES)
for group, subset in {
    '对照 · 基础步态': [1,2,3,4,5,10,11,12,13,14,15,16],
    '对照 · 蹲姿匍匐': [20,21,22,23,24,25,26,28,29,32,33],
    '对照 · 跳跃翻滚': [17,18,19,43,44,45,53,54],
    '对照 · 攀越': [34,42,63,64],
}.items():
    for number in subset:
        register(number,group)
        if number in (43,44):
            register(number,group,'_r',' · 换脚')
for number in (43,61):
    register(number,'助跑衔接','_flow',' · 助跑')
    register(number,'助跑衔接','_flow_r',' · 助跑换脚')
register(60,'独立样片','_old')
register(43,'独立样片','_root')
ORDER.append(('ref_144','独立样片'))
TAKES['ref_144']=59  # use the side aerial's extension gesture, not its body pose
TITLES['ref_060_old']='慢跑 · 旧版对照'
TITLES['ref_043_root']='五米助跑前翻 · 原轨迹'
TITLES['ref_144']='团身侧翻 · 原轨迹'
assert len(set(TAKES.values()))==65 and len(TAKES)==len(ORDER)==76
assert len(PRIMARY)==32


def source_take(name):
    if name in EXTRA:
        return EXTRA[name]
    if name in SAMPLES:
        return SAMPLES[name][0]
    return BASE[TAKES[name]]['take']+('_R' if name.endswith('_r') else '')


def duration(name):
    if name==COMBO:
        return 59/60.,0.
    if name in SAMPLES:
        _,count,hz=SAMPLES[name]
        return (count-1)/hz,0.
    take = (VARIANTS if name in EXTRA else INDEX['tracks'])[source_take(name)]
    return (take['frames']-1)/30.,float(BASE[TAKES[name]]['settings'].get('speed',0.))


def has_clearance(name):
    return name==COMBO or (name not in SAMPLES and TAKES.get(name) in FLOOR_SKILLS)


def metadata(name, group):
    n = TAKES[name]
    rec = BASE[n]
    params = rec['settings']
    label = 'CMU · '+CMU[n] if n in CMU else 'Quaternius · UAL '+('2' if n in UAL2 else '1')
    take = source_take(name)
    note = take.removesuffix('_Loop')
    if name==COMBO:
        note='046 入地 → 047 滑行 → 048 收身'
    if name in SAMPLES:
        return dict(group=group,source=('Parkour · 144' if name=='ref_144' else 'Quaternius · UAL 2')+' · REF02',
                    note='原位移参考 · '+take,markers=[],ref_id='144' if name=='ref_144' else '043',
                    ref_key=take,ref_take=take,ref_frames=SAMPLES[name][1])
    if name=='ref_060_old':
        label='旧版慢跑对照'
    if name.startswith('ref_061_flow'):
        label+=' + UAL 1/2'
    marks = []
    ticks = round(duration(name)[0]*60)
    if n in FLIPS:
        marks = [['离地',round(ticks*params['takeoff'])],['触地',round(ticks*params['touchdown'])]]
    if n in CART:
        marks = [['左手支撑' if n==56 else '右手支撑',44],['右手支撑' if n==56 else '左手支撑',55]]
    if n==65:
        marks = [['压低',14],['收身',42]]
    if name==COMBO:
        marks = [['滑行',24],['收身',41]]
    meta = dict(group=group,source=label+' · REF02',note=note,markers=marks,
                ref_id=f'{n:03}',ref_key=rec['name'],ref_take=take,
                ref_frames=(VARIANTS if name in EXTRA else INDEX['tracks'])[take]['frames'],ref_settings=params)
    if n in AXES:
        meta['preview_axis']=list(AXES[n])
    if has_clearance(name) and name!=COMBO:
        meta['play_rate']=round(duration(name)[0]*params['rate']/params['duration'],6)
    return meta


def quat(v):
    return Q((v[3],v[0],v[1],v[2])).normalized()


@lru_cache(maxsize=1)
def rig():
    bind,rest,arm = {},{},{}
    for b in BONES:
        k,parent = b['name'],b['parent']
        rest[k] = rest.get(parent,Q()) @ quat(b['rotation'])
        bind[k] = bind.get(parent,V((0.,0.,0.))) + rest.get(parent,Q()) @ V(b['offset'])
        # REF02/动作工具/retarget.py, Blender +Z up converted to glTF +Y up.
        if k.startswith('upperarm_'):
            arm[k]=rot(z=-58. if k.endswith('_l') else 58.) @ rot(x=24.)
        else:
            arm[k]=arm.get(parent,Q())
    return bind,rest,arm


@lru_cache(maxsize=72)
def native(take):
    layout=(VARIANTS if take in VARIANTS else INDEX['tracks'])[take]
    start,count=layout['offset'],layout['frames']
    stride=3+len(BONES)*4
    rows=(ALT if take in VARIANTS else DATA)[start:start+count*stride].reshape(count,stride)
    return [(V(row[:3]),[quat(c) for c in row[3:].reshape(-1,4)]) for row in rows]


def retarget(r,name):
    bind,rest,arm=rig()
    take=source_take(name)
    rows=native(take)
    offsets={k:rest[k].inverted() @ arm[k] @ r.tpose[k] for k in rest}
    scale=r.hip_height/bind['pelvis'].y
    poses=[]
    for i in range(2*len(rows)-1):
        h1,q1=rows[i//2]
        h2,q2=rows[(i+1)//2]
        p=Pose(r)
        world={}
        for j,b in enumerate(BONES):
            k=b['name']
            world[k]=world.get(b['parent'],Q()) @ q1[j].slerp(q2[j],.5)
            if k!='root':
                p.q[k]=(world[k] @ offsets[k]).normalized()
        p.hip=(world['root'] @ h1.lerp(h2,.5))*scale
        poses.append(p)
    return poses


def raw_sample(r,name):
    """Two comparison GLBs. Keep authored root motion separate from pose."""
    from stock import Source, quaternion
    take,count,hz=SAMPLES[name]
    source=Source(BANK/(take+'.glb'))
    anim,=source.doc['animations']
    curves={}
    for channel in anim['channels']:
        key=channel['target']
        if key['path']=='scale':
            continue
        sampler=anim['samplers'][channel['sampler']]
        values=source.array(sampler['output'])
        times=source.array(sampler['input'])[:,0]
        assert len(values) in (2,count) and abs(times[-1]-(count-1)/hz)<1e-5
        if len(values)==2:
            assert np.max(abs(values[0]-values[1]))<.0001
        curves[key['node'],key['path']]=values
    bind,rest,arm=rig()
    step_size=60//hz
    result=[]
    first=None
    for i in range((count-1)*step_size+1):
        frame=i/step_size
        j=min(count-2,int(frame))
        w=frame-j
        track={}
        for (node_id,prop),v in curves.items():
            if len(v)==2 or w==0.:
                value=v[0 if len(v)==2 else j]
            elif prop=='rotation':
                q=quaternion(v[j]).slerp(quaternion(v[j+1]),w)
                value=(q.x,q.y,q.z,q.w)
            else:
                value=v[j]*(1.-w)+v[j+1]*w
            track[node_id,prop]=value
        ps,qs=source.world(track)
        p=Pose(r)
        for k in qs:
            if k=='root':
                continue
            orient=arm[k] if take=='Side144' else Q()
            p.q[k]=qs[k] @ source.rest[k].inverted() @ orient @ r.tpose[k]
        if take=='Side144':
            p.hip=ps['pelvis']*(r.hip_height/bind['pelvis'].y)
            if first is None:
                first=p.hip.copy()
            p.travel=p.hip-first
            p.travel.y=0.
            p.hip-=p.travel
        else:
            p.travel=ps['root']
            p.hip=(ps['pelvis']-p.travel)*(r.hip_height/source.bind['pelvis'].y)
            # The template includes the jump in both the root and pelvis.
            # Keep the original five metre trajectory, count the height once.
            p.hip.y-=p.travel.y
        result.append(p)
    return result
