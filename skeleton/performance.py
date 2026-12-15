"""One shared action list. Named extension layers never replace the torso."""
from locomotion import GAITS, JUMP, upright, gait, crawl, jump
from rig import BASE
import parkour
import traversal
import athletic
import ground_skills
import roundoff
import tricking
import stance
import links
import directional
import resting
import ref02
from leap import JUMPS
from dragon_motion import dragon,limit_tail

TITLES = {'idle':'站立呼吸','look':'环顾','walk':'行走','run':'常规奔跑','parkour_run':'跑酷冲刺','crouch_idle':'半蹲',
          'crouch_walk':'蹲行','crawl':'贴地匍匐','jump_start':'起跳','jump_air':'腾空',
          'jump_land':'落地','frontflip':'前空翻','backflip':'后空翻',
          'sideflip':'右侧空翻','sideflip_left':'左侧空翻','roll':'翻滚',
          'vault':'双手翻越','run_vault':'单手飞越','run_roll':'奔跑翻滚','landing_roll':'触地接滚翻','wall':'攀墙','wave':'挥手'}
TITLES.update({'roundoff_backflip':'踺子后空翻','run_roundoff_backflip':'助跑连翻'})
TITLES.update({'moon_twist':'踢月转体','run_moon_twist':'助跑踢月','wall_rebound':'蹬墙后翻'})
TITLES.update({'walk_crouch':'行进下蹲','crouch_walk_rise':'起身迈步','backstep':'后退调整','crawl_back':'匍匐后退'})
TITLES.update({'walk_start':'迈步','run_start':'起跑','walk_stop':'收步','walk_stop_mirror':'收步',
               'run_stop':'刹停','run_stop_mirror':'刹停','walk_turn':'转身','run_turn':'折返',
               'step_left':'左侧闪步','step_right':'右侧闪步'})
TITLES.update({'walk_to_run':'走转跑','walk_to_run_mirror':'走转跑',
               'run_to_walk':'跑转走','run_to_walk_mirror':'跑转走',
               'walk_left_turn':'向左转弯','walk_right_turn':'向右转弯',
               'run_left_turn':'跑动左转','run_right_turn':'跑动右转',
               'run_crouch':'冲刺压低','crouch_run_rise':'蹲起加速'})
for name in links.LEVELS:
    TITLES[name]=TITLES[name.removesuffix('_mirror')]
TITLES.update({'crouch_enter':'屈膝下蹲','crouch_exit':'起身','crawl_enter':'俯身趴下',
               'crawl_exit':'撑地起身','crouch_to_prone':'蹲转匍匐','prone_to_crouch':'撑地半蹲'})
TITLES.update({'mantle':'攀上平台','wall_down':'扶墙缓降','mantle_down':'扶边下台',
               'wall_drop':'跃下高墙','mantle_drop':'跃下平台',
               'ledge_brace':'扶边停留','ledge_recover':'撑回台面'})
TITLES.update({'run_frontflip':'助跑前翻','run_backflip':'急停后翻',
               'run_sideflip':'冲刺右翻','run_sideflip_left':'冲刺左翻'})
for name,(part,mirror,gear) in athletic.MOVING_JUMPS.items():
    TITLES[name]=('跑跳' if gear=='run' else '跨跳')+('右','左')[int(not mirror)]+('起跳','腾空','落地')[part]
for name,record in {**directional.CYCLES,**directional.PIVOTS}.items():
    TITLES[name]=record.title
LOOPS = ('idle','walk','run','parkour_run','crouch_idle','crouch_walk','crawl','crawl_back','ledge_brace',*directional.CYCLES)
TITLES.update(ref02.TITLES)
LOOPS += tuple(sorted(ref02.LOOPS))


def durations(name):
    if name in ref02.TAKES:
        return ref02.duration(name)
    if name in tricking.TAKES:
        take=tricking.TAKES[name]
        return (take.last-take.first)/60.,0.
    if name in resting.TAKES:
        _,a,b=resting.TAKES[name]
        return (b-a)/30.,0.
    if name in directional.CYCLES:
        cycle=directional.CYCLES[name]
        return cycle.duration,cycle.speed
    if name in directional.PIVOTS:
        return directional.PIVOTS[name].ticks/60.,0.
    if name in roundoff.FIRST:
        return (roundoff.LAST-roundoff.FIRST[name])/60.,0.
    if name in links.EXTRAS:
        return links.EXTRAS[name][3]/60.,0.
    if name in links.LINKS:
        return links.LINKS[name][3]/60.,0.
    if name in stance.TICKS:
        return stance.TICKS[name]/60.,0.
    if name in ground_skills.VAULTS or name in ground_skills.ROLLS:
        return ground_skills.duration(name),0.
    if name in traversal.TICKS:
        return traversal.TICKS[name]/60.,0.
    if name in parkour.SKILLS:
        return parkour.duration(name),0.
    if name in athletic.MOVING_JUMPS:
        return athletic.seconds(name),0.
    if name in GAITS:
        return GAITS[name][:2]
    if name in JUMPS:
        return JUMP[JUMPS.index(name)],0.
    return BASE['clips'][name]['seconds'],0.


def sample(r,name,t):
    if name in parkour.SKILLS:
        pose = parkour.frame(r,name,t)
    elif name in athletic.MOVING_JUMPS:
        pose=athletic.moving_jump(r,name,t)
    elif name in resting.TAKES:
        pose=resting.sample(r,name,t)
    elif name in ('crawl','crawl_back'):
        pose = crawl(r,t,name=='crawl_back')
    elif name in directional.CYCLES:
        pose = directional.moving(r,name,t)
    elif name in GAITS:
        pose = gait(r,t,name)
    elif name in JUMPS:
        pose = jump(r,JUMPS.index(name),t)
    else:
        pose = r.source(name,t)
        if name=='wave':
            rest = upright(r,t)
            for k in ('foot_l','foot_r','thigh_l','thigh_r','calf_l','calf_r','ball_l','ball_r'):
                pose.q[k] = rest.delta(k)
            pose.hip = rest.hip
            pose.q['pelvis'] = rest.delta('pelvis')
    if r.body.winged:
        dragon(pose,'run' if name=='parkour_run' else name,t)
    return pose


def sequence(r,name,frames,surface=None):
    """Finalise a take before converting global deltas to local glTF channels."""
    if name in ref02.TAKES:
        from ref02_fit import sequence as fit_reference
        return fit_reference(r,name,surface)
    if name in tricking.TAKES:
        return tricking.sequence(r,name,surface)
    if name in directional.PIVOTS:
        return directional.pivot(r,name)
    if name in roundoff.FIRST:
        return roundoff.sequence(r,name,surface)
    if name in links.EXTRAS:
        return links.extra(r,name,surface)
    if name in links.LINKS:
        return links.sequence(r,name,surface)
    if name in stance.TICKS:
        return stance.sequence(r,name,surface)
    if name in ground_skills.ROLLS:
        return ground_skills.roll(r,name,surface)
    if name in ground_skills.VAULTS:
        return ground_skills.vault(r,name,surface)
    if name in traversal.TICKS:
        return traversal.sequence(r,name,surface)
    poses=[sample(r,name,i/(frames-1)) for i in range(frames)]
    if name in parkour.SKILLS:
        parkour.filter_joints(poses)
    return poses
