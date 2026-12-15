"""Public action data shared by the preview studio, player and import checks.

The library stores playback variants as clips. Mirror, cuts and composites
keep their real source names so a clip count is never a count of recordings.
"""
import json
from body import HERE, LIBRARY, PROFILES
from links import LINKS, EXTRAS, GEARS, LEVELS, angle, corner_curve
import parkour
import traversal
import athletic
import ground_skills
import roll_contact
import roundoff
import tricking
import ref02
from directional import CYCLES,PIVOTS

GROUPS={
    '基本步态': 'idle walk_start walk walk_stop walk_stop_mirror backstep run_start run parkour_run run_stop run_stop_mirror wave look',
    '转向与变速': 'walk_to_run walk_to_run_mirror run_to_walk run_to_walk_mirror walk_left_turn walk_right_turn walk_turn run_left_turn run_right_turn run_turn',
    '面向镜头前方': ' '.join([*CYCLES,*PIVOTS]),
    '低姿移动': 'crouch_enter crouch_idle crouch_walk crouch_exit '+' '.join(LEVELS)+' crouch_to_prone crawl_enter crawl crawl_back crawl_exit prone_to_crouch',
    '跳跃': 'jump_start jump_air jump_land '+' '.join(athletic.MOVING_JUMPS),
    '翻滚与闪步': 'roll run_roll landing_roll step_left step_right',
    '空翻': 'frontflip run_frontflip backflip run_backflip sideflip_left run_sideflip_left sideflip run_sideflip roundoff_backflip run_roundoff_backflip',
    '障碍': 'vault run_vault mantle mantle_down mantle_drop wall wall_down wall_drop ledge_brace ledge_recover',
    '特技': 'moon_twist run_moon_twist wall_rebound',
}
for key,group in ref02.ORDER:
    GROUPS[group]=(GROUPS.get(group,'')+' '+key).strip()
ORDER=[(name,group) for group,entries in GROUPS.items() for name in entries.split()]

SOURCES={
    'idle':('ACCAD · Female1 A01','双脚固定，按实录转移重心'),
    'look':('ACCAD · Female1 A04','停留后环顾，动作和移动可随时打断'),
    'walk':('ACCAD · Male2 B3','按实际位移推进步相'),
    'run':('ACCAD · Female1 C03','常规跑步循环，按速度调节步频'),
    'parkour_run':('Parkour · 119','取单手飞越前的助跑，按支撑脚衔接'),
    'crouch_idle':('ACCAD · Female1 A01 + 半蹲约束','半蹲停步，沿用站立时的微小重心变化'),
    'crouch_walk':('CMU · 136_09','保留实录屈膝与换重心节奏'),
    'crawl':('ACCAD · Female1 A11','三段周期提取节奏，前臂、膝与脚尖适配'),
    'crawl_back':('ACCAD · Female1 A12','反向支撑与移重，狭窄处保持面朝前方'),
    'crouch_enter':('ACCAD · Female1 A07','站姿进入半蹲'),
    'crouch_exit':('ACCAD · Female1 A07','下蹲片段反向适配'),
    'crouch_to_prone':('ACCAD · Female1 A07 / A08','膝盖着地，再交给前臂'),
    'prone_to_crouch':('ACCAD · Female1 A10','撑起后转半蹲'),
    'crawl_enter':('ACCAD · Female1 A07 / A08','先下蹲，再俯身趴下'),
    'crawl_exit':('ACCAD · Female1 A10 / A07','先撑地，再反向接起身'),
    'wave':('Mesh2Motion · Greeting','沿用双腿站立支撑'),
    'wall':('Mesh2Motion · Ledge Climb Up','高墙双手支撑与脚底落点适配'),
    'mantle':('Quaternius · ClimbUp 1m','按绿台高度重算单手与足底支撑'),
    'ledge_brace':('CMU · 01_08 / Mesh2Motion','使用实录移重，双手固定在台沿'),
    'ledge_recover':('Mesh2Motion · Ledge Climb Up','从扶边姿态重新撑上台面'),
    'roll':('CMU · 127_23','短垫步切入肩背翻滚'),
    'run_roll':('CMU · 127_23','保留跑入和出滚段'),
    'landing_roll':('Parkour · 148 / CMU · 127_23','前翻屈膝承重，右脚支撑后接肩背滚翻'),
}

def describe(name):
    if name in tricking.TAKES:
        note={'moon_twist':'上步转髋，单脚起跳，空中转体后反向落地',
              'run_moon_twist':'从加速步切入，转体后反向落地',
              'wall_rebound':'原录制为斜面蹬翻，右脚支点改到蓝墙正面，放脚后向后撤出'}
        return 'Parkour · '+tricking.TAKES[name].file,note[name]
    if name in PIVOTS:
        return 'CMU · '+PIVOTS[name].take,'依次换脚转向，原地保持重心'
    if name in CYCLES:
        source='ACCAD · Male2 B5' if name=='walk_back' else 'CMU · '+CYCLES[name].take
        return source,'顺向播放倒走实录，按脚底接触推进' if name.endswith('_back') else '同一段记录中单独截取这一侧的步法'
    if name in SOURCES:
        return SOURCES[name]
    if name in LINKS or name in EXTRAS:
        entry=(LINKS if name in LINKS else EXTRAS)[name]
        source=' '.join(entry[0].split('_')[:2])
        note='镜像支撑脚' if name.endswith('_mirror') else '步相对齐' if name in LINKS else '进入目标步态'
        return 'ACCAD · '+source,note
    if name.startswith('jump_'):
        return 'CMU · 16_03','原地纵跳，腾空高度由重力与时长决定'
    if name in athletic.MOVING_JUMPS:
        _,mirror,gear=athletic.MOVING_JUMPS[name]
        return ('ACCAD · Male2 '+('C19' if gear=='run' else 'B18'),
                ('镜像脚' if mirror else '原始脚')+'，按起跳前的步相选择')
    if name==athletic.BRAKE:
        return 'CMU · 127_05 / 88_05','急停接体操后空翻，向后撤出'
    if name in roundoff.FIRST:
        return 'Parkour · '+roundoff.TAKE,'踺子接后空翻，同一段实录，落地转向'
    if name in parkour.FLIPS:
        note='保留助跑' if name.startswith('run_') else '保留短垫步' if name!='backflip' else '原地蓄力'
        return 'Parkour · '+parkour.FLIPS[name][0],note+('，镜像' if name.endswith('_left') else '')+'，延展腾空段'
    if name in ground_skills.VAULTS:
        return 'Parkour · '+ground_skills.VAULTS[name][0],('单手支撑' if name=='run_vault' else '双手支撑')+'，按栏面适配'
    if name in traversal.TICKS and name.endswith('_down'):
        return 'ACCAD B15 / Mesh2Motion / CMU 01_08','实录转身，反向移重至双手，再接悬垂落地'
    if name in traversal.TICKS and name.endswith('_drop'):
        return 'Quaternius · GetOffWall 2m / CMU 16_03','向前蹬出，按落差计算腾空时间'
    raise KeyError(name)

def properties(name,group):
    if name in ref02.TAKES:
        return ref02.metadata(name,group)
    source,note=describe(name)
    marks=[]
    if name=='parkour_run':
        # The first and last samples are the loop seam. Show mid-stance
        # for both feet so the inspector can seek to loaded poses.
        from locomotion import GAITS
        seconds,_,duty=GAITS[name]
        marks=[[side,round((phase+duty*.5)*seconds*60)]
               for side,phase in [('左脚支撑',0.),('右脚支撑',.5)]]
    elif name in tricking.TAKES:
        take=tricking.TAKES[name]
        marks=[['离地',take.launch-take.first],['触地',take.land-take.first]]
        if name=='wall_rebound':
            marks=[['蹬墙',tricking.PRESS[1]-take.first],['离墙',tricking.PRESS[2]-take.first],marks[-1]]
    elif name in roundoff.FIRST:
        marks=[[label,f-roundoff.FIRST[name]] for label,f in [
            ('撑地',roundoff.PALMS['r'][1]),('反弹',roundoff.PUSH),('触地',roundoff.LAND)]]
    elif name in parkour.SKILLS:
        _,push,land=parkour.timing(name)
        extra=parkour.STYLE[name.removesuffix('_left')]['extra_air_frames']
        marks=[['离地',push],['触地',land+extra]]
    elif name in ground_skills.ROLLS:
        shift=roll_contact.LEAD if name=='landing_roll' else (2-ground_skills.ROLLS[name][0])//2
        marks=[['撑地',roll_contact.PLANT[0]+shift],['转肩',53+shift]]
    elif name in traversal.TICKS and name.endswith('_down'):
        marks=[['转身',traversal.TURN],['停留点',traversal.BRACE]]
    elif name in traversal.TICKS and name.endswith('_drop'):
        marks=[['离地',traversal.PUSH]]
    elif name.endswith('_turn'):
        marks=[['转向',LINKS[name][3]//2]]
    meta=dict(group=group,source=source,note=note,markers=marks)
    if name in ('frontflip','run_frontflip'):
        # V on the descending half of the flight hands off at compression.
        impact=land+extra
        meta['roll_window']=[(push+impact)//2,impact+roll_contact.AFTER_IMPACT]
    if name in PIVOTS:
        meta['yaw_degrees']=PIVOTS[name].yaw
    if name in CYCLES:
        meta['travel_axis']=CYCLES[name].axis
    if name.endswith('_down'):
        meta['brace_frame']=traversal.BRACE
    if name in GEARS:
        incoming,outgoing,phase=GEARS[name]
        meta.update(incoming=incoming,outgoing=outgoing,entry_phase=phase)
    if name in LEVELS:
        incoming,outgoing,phase,end=LEVELS[name]
        meta.update(incoming=incoming,outgoing=outgoing,entry_phase=phase,gait_phase=end)
    if angle(name)!=0.:
        meta['yaw_degrees']=angle(name)
        if abs(angle(name))==90.:
            meta['corner']=corner_curve(name)
    return meta

# Roles describe catalog ownership. They do not override the user's loadout.
OFFICE_ONLY = {
    'ref_034': '公司庭院 2 号 · Shift + W 靠近矮栏按 F',
    'ref_042': '公司庭院 3 号 · W 靠近后按 F，持续 W 攀至墙顶',
    'ref_063': '公司庭院 2 号 · 步行靠近矮栏按 F',
    'ref_064': '公司庭院 F7 · 面向高台按 F',
}
REFERENCE_ONLY = {'ref_043_root', 'ref_144'}
PRESET_KEYS = [
    ([1], '站立待机', '松开方向键'),
    ([2], '步行', 'W'),
    ([3,4,5], '横移和倒走', '八向或 L 后按 A / D / S'),
    ([10], '奔跑', 'Shift + W，F2 轮换'),
    ([11,12], '起跑和急停', '冲刺起步或松开方向键'),
    ([13,14], '折返和原地转身', '跟随移动时反向'),
    ([15,16], '折返和原地转身', 'L 后站定并转动镜头'),
    ([17,18,19], '原地跳跃', '原地按空格'),
    ([20,21,22], '蹲下和起立', 'C'),
    ([23,24,25,26], '蹲姿移动', '蹲下后按方向键'),
    ([28,29], '匍匐前进和后退', '趴下后按 W / S'),
    ([32,33], '趴下和起身', 'Z 或 Ctrl'),
    ([43], '前空翻 · 公司团身', 'Q'),
    ([44], '后空翻 · 公司分腿', 'E'),
    ([45], '前滚翻 · 公司肩滚', 'V'),
    ([53,54], '左右闪避 · 公司闪身', 'J 或右键，A 控制向左'),
    ([60], '慢跑 · 公司旧版', 'Alt + W'),
    ([61], '前空翻 · 公司剪式', 'Q'),
]
PRESETS = {n:(title, command) for nums,title,command in PRESET_KEYS for n in nums}

def alternative_command(key, num):
    if key in OFFICE_ONLY:
        return OFFICE_ONLY[key]
    if key in REFERENCE_ONLY:
        return '仅检视 · 保留完整原轨迹'
    label,trigger = PRESETS[num]
    if '_flow' in key:
        trigger = '助跑时按 Q'
    if num in {43,44,61}:
        trigger += '，自动匹配支撑脚'
    return f'F4 {label}，{trigger}'

LABELS=json.loads((HERE/'motion_names.json').read_bytes())
# The primary map retains the original IDs as semantic cross-references.
# Every actual transfer also has a unique address; 043 names the real REF02
# take and A070 names the locally preferred technique.
COUNTERPART={code:k for k,v in LABELS.items() for code in v['aliases'] if k not in ref02.TAKES}
for key in ref02.TAKES:
    if key not in LABELS:
        num=ref02.TAKES[key]
        suffix=key[7:]
        tag={'':'','_r':'B','_flow':'F','_flow_r':'G','_old':'J','_root':'D'}[suffix]
        code=('R144' if key=='ref_144' else f'R{num:03}'+tag)
        label='公司冲刺' if key=='ref_010' else ref02.TITLES[key]
        if not suffix and key not in {'ref_144','ref_010'}:
            label+=' · 公司版'
        LABELS[key]=dict(code=code,title=label,command=alternative_command(key,num),aliases=[])
assert set(LABELS)=={k for k,_ in ORDER}
assert len({v['code'] for v in LABELS.values()})==len(LABELS)
assert sorted(code for v in LABELS.values() for code in v['aliases'])==list(ref02.INDEX['movements'])


# Alternate recordings match the same intent, even when REF02 had no
# number for the local counterpart. Jump-to-flip and run-up stay distinct.
COMPARE={
    'ref_043_flow':'run_frontflip','ref_043_flow_r':'run_frontflip',
    'ref_043_root':'run_frontflip','run_frontflip':'ref_043_flow',
    'ref_058':'sideflip_left','sideflip_left':'ref_058',
    'ref_059':'sideflip','sideflip':'ref_059',
    'ref_144':'run_sideflip','run_sideflip':'ref_144',
    'ref_060_old':'ref_060','ref_060':'ref_060_old',
    'ref_061':'ref_061_flow','ref_061_flow':'ref_061',
    'ref_061_r':'ref_061_flow_r','ref_061_flow_r':'ref_061_r',
}
assert not (set(COMPARE)|set(COMPARE.values()))-set(LABELS)


def info(name,group):
    data=properties(name,group)
    data.update(LABELS[name])
    data['preferred']=name not in ref02.TAKES or name in ref02.PRIMARY
    data['reference_only']=name in REFERENCE_ONLY
    data['office_only']=name in OFFICE_ONLY
    data['selectable']=not data['preferred'] and not data['reference_only'] and not data['office_only']
    if name in ref02.TAKES and name!=ref02.COMBO:
        data['company']=True
        original=data['ref_id']
        if original in COUNTERPART:
            data['compare']=COUNTERPART[original]
    if name not in ref02.TAKES and data['aliases']:
        data['compare']='ref_'+data['aliases'][0]
    if name in COMPARE:
        data['compare']=COMPARE[name]
    data['former']=[ref02.INDEX['movements'][k]['title'] for k in data['aliases']]
    data['former_keys']=[ref02.INDEX['movements'][k]['name'] for k in data['aliases']]
    return data


def write_registry():
    default=[key for key,spec in PROFILES.items() if spec.get('default')]
    if len(default)>1:
        raise ValueError('Only one default avatar is allowed')
    ids=default+[k for k in PROFILES if k not in default]
    data=dict(schema=1,core='humanoid66',order=ids,
              profiles={key:dict(name=PROFILES[key]['name'],height_m=PROFILES[key]['height'],
                                 type=PROFILES[key]['type']) for key in ids})
    out=LIBRARY/'creatures/index.json'
    out.parent.mkdir(parents=True,exist_ok=True)
    out.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
