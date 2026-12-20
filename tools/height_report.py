"""Summarize a complete multi-height run from the controller logs and skin reports."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build'
BODIES = {'dragonkin': '白龙娘', 'woman': '女性', 'man': '男性'}
SIZES = (120, 135, 150, 165, 180)
RATES = (30, 60, 120)
STATIONS = set('wall angle bar run duck crawl dash step flush rail rail_brake lintel low rise11 rise12 rise14 jump16 jump17'.split())


def require(ok, detail):
    if not ok:
        raise ValueError(f'Incomplete or failed height run: {detail}')


def read_log(folder, stem, rate, success):
    name = f'{stem}-{rate}' if rate is not None else stem
    path = folder / f'{name}.log'
    raw = path.read_text(encoding='utf-8')
    require(success in raw and not re.search(r'^(?:SCRIPT ERROR|ERROR):', raw, re.M), path)
    return raw


def metrics(folder, stem, rate, tag, success):
    raw = read_log(folder, stem, rate, success)
    lines = [s for s in raw.splitlines() if s.startswith(tag+' ')]
    require(len(lines) == 1, (stem, rate))
    items = dict(field.split('=', 1) for field in lines[0].split()[1:])
    require(items['hz'] == str(rate) and items.get('errors', items.get('failures')) == '0', lines[0])
    return items


def balance_summary(logs, report):
    lines = [
        '## 站在台沿', '',
        '在山地训练场按 Shift + ]，观察台内的脚和原本伸出台外的脚。站稳后向内走、沿边走、走下台面，再分别试原地跳、半蹲和三个方向的空翻。按 0 复位。',
        '',
        '三套灰模各用原身高和五档测试身高。每种组合在长边试八个方向，在外角另试四个方向。站稳半秒后，双脚分别检查脚跟和前掌。另测旋转台面、连续拼缝和只能放下一只脚的窄台。',
        '',
        '| 物理频率 | 站姿 | 其他台面 | 离台与动作 | 双脚最大间隙 mm | 沿边支撑脚 mm | 站立水平漂移 mm |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    profiles = len(BODIES) * (len(SIZES) + 1)
    for hz in RATES:
        row = metrics(logs, 'balance', hz, 'RIM_BALANCE', 'OFFICE_OK')
        require(tuple(int(row[k]) for k in ('stands', 'controls', 'departures')) ==
                (profiles * 12, profiles * 3, profiles * 8), row)
        require(int(row['samples']) >= profiles * .60 * hz, row)
        require(float(row['max_mm']) <= 12 and float(row['walk_mm']) <= 24 and float(row['drift_mm']) < 4, row)
        lines.append(f"| {hz} Hz | {row['stands']} | {row['controls']} | {row['departures']} | "
                     f"{row['max_mm']} | {row['walk_mm']} | {row['drift_mm']} |")
    skin = json.loads((report / 'ledge_skin.json').read_bytes())
    counts = Counter((r['actor'], r['cm']) for r in skin)
    require(counts == Counter({(model, h): 20 for model in BODIES for h in (0, *SIZES)}), counts)
    require(len(set((r['actor'], r['cm'], r['case']) for r in skin)) == len(skin), 'duplicate deck record')
    both = [r for r in skin if 'edge_mm' in r]
    walking = [r['walk_mm'] for r in skin if 'walk_mm' in r]
    require(len(both) == profiles * 12 and len(walking) == profiles, 'incomplete deck readings')
    worst = max(max(r['left_mm'], r['right_mm']) for r in both)
    margin = min(r['edge_mm'] for r in both)
    minimum = min(r['minimum_mm'] for r in skin)
    require(worst <= 12 and margin >= 0 and minimum >= -3 and max(walking) <= 24, 'deck contact')
    return lines + [
        '',
        f"120 Hz 下独立检查 {len(skin)} 段，共 {sum(r['frames'] for r in skin):,} 帧。按实际足部网格复算，"
        f"站稳双脚最大间隙 {worst:.2f} 毫米，沿台边走时支撑脚最大间隙 {max(walking):.2f} 毫米。"
        f"站稳后，鞋底接近地面的顶点距台边至少 {margin:.2f} 毫米。",
        '',
        f"全部受检帧中，脚部到台体的最小有符号距离为 {minimum:.2f} 毫米。负值表示局部穿入，"
        '验收下限为 −3 毫米。收脚、摆腿、腾空与离台后下落不要求两脚贴地。详见 '
        '[足部复核](../tests/ledge_surface.py) 和 [动作验证](动作与验证.md)。', '',
    ]


def entry_summary(logs, expected):
    lines = [
        '## 冲刺接本地前后翻', '',
        '沿用公司庭院的平地和身高切换，选择本地前翻、后翻。常规奔跑、跑酷冲刺和公司冲刺各等分为 20 个步相。每个步相分别按 Q 或 E，下一帧松开方向。按键当帧必须选中跑动片段并推进动作时钟。',
        '',
        '每次测到切入后 0.22 秒。脚底间距使用实时蒙皮采样点，整体抬高指脚底校正给灰模增加的高度。最大转速取骨盆和双腿在角色骨架坐标系中的相邻帧转角除以物理步长。另用本地场记录做完整顶点检查。',
        '',
        '| 频率 | 切入次数 | 脚底最小间距 mm | 最大整体抬高 mm | 最大转速 °/s |',
        '| --- | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'entries', hz, 'ENTRY_OK')
        runs = re.findall(r'^ENTRY_SIZE (\w+) (\d+) n=(\d+) .* errors=0$', raw, re.M)
        require(Counter((name, int(cm)) for name, cm, _ in runs) == Counter(expected), (hz, 'entries'))
        require([int(n) for _, _, n in runs] == list(range(120, 1801, 120)), hz)
        row = metrics(logs, 'entries', hz, 'FLIP_ENTRY', 'ENTRY_OK')
        require(int(row['count']) == len(expected)*3*20*2, (hz, row))
        require(float(row['minimum']) >= 0 and float(row['lift']) <= 50 and float(row['turn']) <= 1800, row)
        lines.append(f"| {hz} Hz | {row['count']} | {row['minimum']} | {row['lift']} | {row['turn']} |")
    return lines + ['', '明细见 `build/logs/entries-30.log`、`entries-60.log`、`entries-120.log`。', '']


def selected_action(report, row, size):
    """Pair the actual played actions with the corresponding mesh verification."""
    label = 'court_' + row['station']
    path = report / f"{row['profile']}.{label}.json"
    take = json.loads(path.read_bytes())
    require(isinstance(take, dict) and isinstance(take.get('clips'), dict)
            and isinstance(take.get('height'), (int, float)), path)
    require(take.get('name') == label and take.get('hz') == 120 and take.get('frames') == row['frames']
            and abs(take['height'] * 100 - size) < .01, path)
    names = {'ref_062': '迈阶', 'ref_063': '扶沿', 'ref_064': '高攀'}
    clips = take['clips']
    matches = names.keys() & clips.keys()
    require(len(matches) == 1, path)
    action = matches.pop()
    target = {'ref_062': 'sole_r', 'ref_063': 'palm_l'}.get(action)
    require(row.get('support', {}).get('limb') == target, path)
    return ('跳＋' if 'ref_017' in clips else '') + names[action]


def stair_summary(logs, report, expected):
    lines = [
        '## 坡顶和楼梯',
        '',
        '普通跳一栏全程不按 F。F6 从 42 厘米台阶接到最后 34 厘米的坡顶。F10 连跳四级 60 厘米台阶，最后跨过 23 厘米的间隙，再向上跳 68 厘米到绿边墙顶。另测 6 号斜坡、F8 侧面平台、F7 过高平台及无方向原地跳。',
        '',
        '| 物理频率 | 普通跳 | 其中跨级期间按下 | 其中仅前脚有支撑 | 最慢离地 | 走或跑上坡顶 | 另测绿顶 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'stairs', hz, 'OFFICE_OK')
        runs = re.findall(r'^STAIR_HEIGHT (\w+) t(\d+)_ checks=\d+ errors=0$', raw, re.M)
        require(Counter((name, int(cm)) for name, cm in runs) == Counter(expected), (hz, 'stairs'))
        values = metrics(logs, 'stairs', hz, 'STAIR_RESULT', 'OFFICE_OK')
        total, edge, toe, walks = (int(values[k]) for k in ('jumps', 'edge', 'toe', 'walks'))
        delay = round(float(values['slowest'].removesuffix('s')) * 1000)
        require((total, edge, walks, int(values['summit'])) == (585, 360, 30, 225) and 120 <= toe <= edge, (hz, values))
        lines.append(f'| {hz} Hz | {total} | {edge} | {toe} | {delay} ms | {walks} | 225 |')
    lines += [
        '',
        '离地要求角色上升超过 1.5 厘米且仍在上升。跨级检查覆盖慢走和冲刺，在四级台阶的前脚接触帧及其后约 50、100 毫秒按跳。前脚支撑只统计胶囊中心尚未到达台面的情况。',
        '',
        '下表汇总 120 Hz 下每档身高的三套灰模，每套取 10 条路线做逐帧检查。F8 一栏指从该站点按 W 和空格，含冲刺和非冲刺两种。最小间距和最大转角取本档所有路线的极值，转角检查包含双腿。',
        '',
        '| 身高 | F6 坡顶 | F10 连跳 | F8 侧面 84 cm | 检查帧数 | 最小间距 mm | 最大单帧转角 |',
        '| --- | --- | --- | --- | ---: | ---: | ---: |',
    ]
    shots = {f"{route}_{gait}" for route in ("stairs", "last", "high", "side")
             for gait in ("walk", "sprint")} | {"series", "edge"}
    seen = Counter()
    groups = defaultdict(list)
    for row in json.loads((report / "stair_skin.json").read_bytes()):
        tag, shot = row["station"].split("_", 1)
        size = int(tag[1:])
        require(tag == f't{size}' and shot in shots, row)
        seen[row["profile"], size, shot] += 1
        path = report / f"{row['profile']}.court_{row['station']}.json"
        take = json.loads(path.read_bytes())
        require(take["name"] == 'court_' + row['station'] and take["hz"] == 120 and
                take["frames"] == row["frames"] > 0 and abs(take["height"] * 100 - size) < .01, path)
        require(not {'ref_062', 'ref_063', 'ref_064'} & take["clips"].keys(), path)
        require(row["minimum"][0] >= -3. and row["turn"][0] <= 50., row)
        groups[size].append(row)
    require(seen == Counter((name, size, shot) for name, size in expected for shot in shots), 'stair captures')
    for size in SIZES:
        rows = groups[size]
        frames = sum(r["frames"] for r in rows)
        gap = min(r["minimum"][0] for r in rows)
        turn = max(r["turn"][0] for r in rows)
        side = '改用 F' if size == 120 else '跳上'
        lines.append(f'| {size} cm | 走、跑和跳均通过 | 连上四级再到绿顶 | {side} | {frames} | {gap:.2f} | {turn:.2f}° |')
    lines += [
        '',
        'F7 正对 1.60 米的直壁，五档普通起跳都应被挡住。站着够不到时可以跳起后按 F。F10 连跳从最低一级开始，逐级向上，每级单独按一次空格。Shift + F10 可直接到白色最后一级。另测绿顶时，每套灰模按五档身高和三个方向，分别试冲刺跳、空格后约 60 毫秒再按 W、地面 F、空中 F 和地面 Q。',
        '',
    ]
    return lines


def contact_summary(logs, report, expected):
    lines = [
        '## 潜行、匍匐和障碍接触',
        '',
        '公司庭院和本地场都测稳定步速。两套动作、三种灰模各测原身高和五档身高，包含前进、后退、左右移动和两条对角线。潜行取同一角色向前步行的 80%，匍匐取 70%。周期误差比较播放进度换算的路程和控制器实走距离，不能代替手脚接触点检查。每档频率另做 36 次庭院通道进退，检查两套动作都能通过、顶板下不能起身和换向时的翼根转角。',
        '',
        '| 频率 | 速度对照 | 最大速度误差 m/s | 周期误差 mm | 接触场景 | 坡侧直接登顶 | 坡侧跳接 | 提示先跳 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    heights = expected | {(rig, 0) for rig in BODIES}
    for hz in RATES:
        raw = read_log(logs, 'low-gaits', hz, 'OFFICE_OK')
        passes = re.findall(r'^LOW_PASSAGE (\w+) count=12 max_wing_deg=([\d.e+-]+)$', raw, re.M)
        require(Counter(actor for actor, _ in passes) == Counter(BODIES.keys())
                and all(0. <= float(deg) < 12.*120./hz for _, deg in passes), (hz, passes))
        pace = metrics(logs, 'low-gaits', hz, 'LOW_GAITS', 'OFFICE_OK')
        require(int(pace['samples']) == len(heights)*2*2*2*6 and
                max(float(pace[k]) for k in ('speed_error', 'stride_error')) < .001, (hz, pace))
        v = metrics(logs, 'contacts', hz, 'CONTACT_TEST', 'OFFICE_OK')
        require(tuple(int(v[k]) for k in ('cases', 'direct', 'jumped', 'too_high', 'local')) ==
                (833, 250, 252, 2, 54), (hz, v))
        lines.append(f"| {hz} Hz | {pace['samples']} | {pace['speed_error']} | "
                     f"{float(pace['stride_error'])*1000.:.3f} | {v['cases']} | {v['direct']} | "
                     f"{v['jumped']} | {v['too_high']} |")
    routes = ('regain', 'late', 'kick', 'incline_l', 'incline_r', 'incline_l_air', 'incline_r_air',
              'grade585_l', 'grade585_r', 'face_q', 'face_e', 'face_q_w', 'face_e_w', 'cap_q', 'cap_e',
              'gap_flush', 'gap_middle', 'gap_right', 'gap_left')
    rows = json.loads((report/'contact_skin.json').read_bytes())
    targets = Counter((name, f't{cm}_{route}') for name, cm in heights for route in routes)
    require(Counter((r['profile'], r['station']) for r in rows) == targets, 'contact captures')
    for r in rows:
        name = r['station']
        cm, route = name[1:].split('_', 1)
        path = report / f"{r['profile']}.court_{name}.json"
        take = json.loads(path.read_bytes())
        require(take['name'] == 'court_'+name and take['hz'] == 120 and
                take['frames'] == r['frames'] > 0 and take['height'] == r['height'] and
                (int(cm) == 0 or abs(take['height']*100-int(cm)) < .01), path)
        require(r['minimum'][0] >= -3. and r['turn'][0] <= 50., r)
        if route in ('late', 'regain'):
            require(r['hand_mm'] <= 40. and r['step_mm'] <= 120., r)
        if route.startswith('gap_'):
            require('ref_044' in take['clips'] and 'ref_018' not in take['clips'], path)
    lines += [
        '',
        '在绿台夹缝分别从两处记录点和两个斜向姿势按 E，要求后翻出现倒置、保持按键方向并站稳在 87 厘米台面。另测临时出现的墙、低顶、面墙跳接前后翻、斜坡两侧七个高度、两张地图的连续松手再抓与蹬墙离开。每轮检查骨骼缩放有没有漂移。',
        '',
        f"120 Hz 对 {len(rows)} 条接触录像的 {sum(r['frames'] for r in rows):,} 帧做主灰模顶点复核。"
        f"最小净空 {min(r['minimum'][0] for r in rows):.2f} mm，最大单帧关节转角 "
        f"{max(r['turn'][0] for r in rows):.2f}°。重新抓回后两手距墙的最坏值 "
        f"{max(r.get('hand_mm', 0.) for r in rows):.2f} mm，接入时手部中心最大单帧位移 "
        f"{max(r.get('step_mm', 0.) for r in rows):.2f} mm。",
        '',
    ]
    return lines


def reach_summary(logs, report):
    lines = [
        '## 侧翻和飞跃距离', '',
        '公司庭院和本地场分别跑三套灰模的原身高及五档身高。按站立和冲刺两种入口向左、向右侧翻，对照同一角色 R044 的离地至触地位移、最高点和滞空时间。快速响应保留 R058 / R059 蹬地前最后 11 帧，移动时保留 9 帧，按原片 60 Hz 计。检查 100 毫秒内侧移超过 9 厘米、离地时机和完整收步。统计高度和位移使用碰撞体底部。',
        '',
        '平地跳跃逐对比较原地、步行、冲刺和冲刺起跳后松方向。按空格约 0.14 秒后接 Q，另在庭院横跳和斜跳时约 0.28 秒接入。移动时以普通跳的 1.20 倍为目标，静止时向前约 0.38 米，随身高缩放。检查第一次离地到落地的竖向轨迹、转向漂移、触地帧和落地瞬时速度。',
        '',
        '| 频率 | 侧翻 | 空中水平差 mm | 最高点差 mm | 滞空时间差 ms | 平地跳对照 | 飞跃距离误差 mm | 受限场景 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'flight-reach', hz, 'OFFICE_OK')
        runs = re.findall(r'^REACH_PROFILE (\w+) (\d+) (\d+) errors=0$', raw, re.M)
        require(Counter(k for k, _, _ in runs) == Counter(BODIES.keys()) and
                [(int(s), int(p)) for _, s, p in runs] == [(48, 60), (96, 120), (144, 180)], runs)
        wall = metrics(logs, 'flight-reach', hz, 'WALL_TURN', 'OFFICE_OK')
        require(int(wall['cases']) == 72 and int(wall['errors']) == 0, wall)
        v = metrics(logs, 'flight-reach', hz, 'FLIGHT_REACH', 'OFFICE_OK')
        require(tuple(int(v[k]) for k in ('sides','pairs','limits','retained','drops','guards')) == (144,180,108,54,36,72)
                and float(v['distance_mm']) < 3. and float(v['peak_mm']) < 8.
                and float(v['time_ms']) < 1600./hz and float(v['gain_mm']) < 3., (hz,v))
        lines.append(f"| {hz} Hz | {v['sides']} | {v['distance_mm']} | {v['peak_mm']} | {v['time_ms']} | {v['pairs']} | {v['gain_mm']} | {v['limits']} |")
    walls = json.loads((report / 'wall_turn_skin.json').read_bytes())
    expected = Counter((key, f'along{cm}_{i}') for key in BODIES for cm in (0,*SIZES) for i in range(4))
    require(Counter((r['profile'], r['station']) for r in walls) == expected, 'wall turn captures')
    for r in walls:
        require(r['frames'] == 240 and r['minimum'][0]>=-3. and r['turn'][0]<=50., r)
        require(r['wall_mm'] > 0. and min(r['wall_mm'],r['floor_mm']) == r['minimum'][0], r)
    records = json.loads((report / 'side_skin.json').read_bytes())
    expected = Counter((profile, f'side{cm}_{mode}_{clip}') for profile in BODIES for cm in (0,*SIZES)
                       for mode in ('stand','run','drop') for clip in ('ref_058','ref_059'))
    require(Counter((r['profile'], r['station']) for r in records) == expected, 'side flip captures')
    for r in records:
        path = report / f"{r['profile']}.court_{r['station']}.json"
        data = json.loads(path.read_bytes())
        cm = int(r['station'].split('_')[0][4:])
        require(data['name'] == 'court_'+r['station'] and data['hz'] == 120
                and data['frames'] == r['frames'] > 120 and r['station'][-7:] in data['clips']
                and (not cm or abs(data['height']*100-cm) < .01), path)
        require(r['minimum'][0]>=-3. and r['turn'][0]<=50., r)
        require(r['contact_pairs']>=3 and r['push_slide_mm']<(250 if '_run_' in r['station'] else 90), r)
    stand_slip = max(r['push_slide_mm'] for r in records if '_run_' not in r['station'])
    run_slip = max(r['push_slide_mm'] for r in records if '_run_' in r['station'])
    lines += [
        '',
        f"在按键后前 0.2 秒内，跟踪连续两帧都离地不足 14 毫米的蹬地脚顶点。逐帧取水平位移分量的中位数，再累加长度。原地和白阶侧翻最大 {stand_slip:.2f} 毫米，冲刺接侧翻最大 {run_slip:.2f} 毫米。这个值包含脚底滚动和脚步调整。",
        '',
        '受限场景包含侧墙、偏离起点的横梁、断边、过低的顶板，以及只在正常距离或飞跃距离有支撑的独立平台。前三种应完整做完短侧翻，顶板过低时应留在地面。两座平台分别验证保距前翻和增程前翻。',
        '',
        '每档频率另测 36 次白阶左右侧翻，要求越过相邻台角、保持侧向并在低 84 厘米的地面站稳。另有 72 次对照，分别测试横梁、窄落点、落点消失和途中出现的墙。',
        '',
        f"每档频率检查 {len(walls)} 次沿墙翻。从两个方向斜向前翻，另测后翻落地展臂和摆臂前的微小侧移。核对沿墙位移、向外让位量、倒置和落稳。另测第一帧手臂受阻及同一碰撞体的转角。120 Hz 共检查 {sum(r['frames'] for r in walls):,} 帧，主灰模离墙最近 {min(r['wall_mm'] for r in walls):.2f} 毫米，离地最近 {min(r['floor_mm'] for r in walls):.2f} 毫米，相邻帧最大转角 {max(r['turn'][0] for r in walls):.2f}°。",
        '',
        f"120 Hz 检查 {len(records)} 段侧翻，共 {sum(r['frames'] for r in records):,} 帧。主身体蒙皮到地面或台阶的最小间距 {min(r['minimum'][0] for r in records):.2f} 毫米，相邻帧最大转角 {max(r['turn'][0] for r in records):.2f}°。",
        '',
    ]
    return lines


def air_summary(logs, report, expected):
    lines = [
        '## 普通跳和空中接翻',
        '',
        '每组沿同一方向、同一速度跳两次。第二次在按空格的同一帧、蹬地或离地后按 Q 或 E。检查接入前的轨迹、之后的竖向运动、倒置姿势和落地支撑。后翻、未增程的前翻及按晚的普通跳逐帧对照全部位置。平地触地帧必须相同，上坡允许在更高处先落脚。',
        '',
        '| 频率 | 对照 | 同帧输入 | 完成翻转 | 增程前翻 | 保距前翻 | 未接入 | 轨迹误差 mm | 最大落点预测误差 mm |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'air-flips', hz, 'OFFICE_OK')
        runs = re.findall(r'^AIR_HEIGHT (\w+) a(\d+)_ trials=\d+ errors=0$', raw, re.M)
        require(Counter((k, int(cm)) for k, cm in runs) == Counter(expected), (hz, 'air-flips'))
        v = metrics(logs, 'air-flips', hz, 'AIR_PATH', 'OFFICE_OK')
        require(tuple(int(v[k]) for k in ('pairs','turns','fallback','chords')) == (360,345,15,60)
                and int(v['extended'])+int(v['retained']) == 255 and int(v['flat']) == 45
                and float(v['drift_mm']) < 3. and float(v['aim_mm']) < 30. and float(v['flat_mm']) < 3., (hz, v))
        lines.append(f"| {hz} Hz | {v['pairs']} | {v['chords']} | {v['turns']} | {v['extended']} | {v['retained']} | {v['fallback']} | {v['drift_mm']} | {v['aim_mm']} |")
    shots = Counter()
    rows = json.loads((report / 'air_skin.json').read_bytes())
    for row in rows:
        tag, route, command = row['station'].split('_')
        size = int(tag[1:])
        name = row['profile']
        path = report / f"{name}.court_{row['station']}.json"
        take = json.loads(path.read_bytes())
        prefix = 'ref_044' if command.startswith('e') else 'ref_043'
        require(take['name'] == 'court_'+row['station'] and take['hz'] == 120 and
                take['frames'] == row['frames'] > 0 and abs(take['height']*100-size) < .01 and
                any(c.startswith(prefix) for c in take['clips']), path)
        require(row['minimum'][0] >= -3. and row['turn'][0] <= 50., row)
        shots[name,size,route,command] += 1
    cases = ['bar_q50','close_q50','side_q50','side_e50','top_q150','ramp_q150','tread_q150','close_e50']
    require(shots == Counter((name, size, *c.split('_')) for name, size in expected
                             for c in cases), 'air captures')
    lines += [
        '',
        '覆盖平地、坡面、坡顶、楼梯、白阶到绿顶的两种距离、84 厘米台阶和两道低栏。每档有 15 组在绿顶前约 420 毫秒才按 Q，剩余时间不足，保留普通跳。120 厘米角色面向 84 厘米台阶时，可在台阶前接前翻或后翻，落回起跳侧。',
        '',
        f"120 Hz 另取 {len(rows)} 段空中接翻，共 {sum(r['frames'] for r in rows):,} 帧。按灰模主身体的蒙皮顶点检查，最小有符号间距 {min(r['minimum'][0] for r in rows):.2f} 毫米，最大相邻帧转角 {max(r['turn'][0] for r in rows):.2f}°。不含角、翼或服装。",
        '',
    ]
    return lines


def verify_cell_sources(logs, hz, clips):
    raw = read_log(logs, 'cell-sources', hz, 'OFFICE_OK')
    rows = re.findall(r'^CELL_SOURCES (\w+) hz=(\d+) clips=(\d+) moves=(\d+) denied=(\d+) errors=0$', raw, re.M)
    seen = re.findall(r'^CELL_CLIPS (\w+) (.+)$', raw, re.M)
    for group in (rows, seen):
        require(Counter(row[0] for row in group) == Counter(BODIES.keys()), (hz, 'cell source actors'))
    for body, series in seen:
        require(Counter(json.loads(series)) == Counter(clips), (hz, body, 'unplayed or duplicate take'))
    # Nine action variants, three link modes. Check both directions for side
    # flips, three sprint loops from either lead, then three walking variants.
    comparisons = 9 * 3
    moves = comparisons + 2 * 3 + comparisons * 3 * 2 + 3 * 2
    for body, rate, count, opened, denied in rows:
        require((int(rate), int(count), int(opened), int(denied)) == (hz, len(clips), moves, comparisons),
                (hz, body, 'incomplete preset comparisons'))
    return sum(int(row[3]) for row in rows), sum(int(row[4]) for row in rows)


def cell_summary(logs, expected):
    rules = json.loads((ROOT / 'godot/library/std_cells.json').read_bytes())
    catalog = json.loads((ROOT / 'godot/library/motions/humanoid.json').read_bytes())
    raw = read_log(logs, 'cell-spec', None, 'STD_CELL ')
    matched = re.findall(r'^STD_CELL clips=(\d+) bound=(\d+) split=(\d+) ranges=(\d+) checks=\d+ errors=0$', raw, re.M)
    require(len(matched) == 1, 'cell-spec')
    clips, bound, split, segments = map(int, matched[0])
    takes = {clip for action in rules['actions'].values() for take in action['takes'] for clip in take}
    require(clips == len(catalog) and bound == len(takes) and segments == clips + 2 * split, 'cell binding count')
    ui = read_log(logs, 'cell-menu', None, 'CELL_MENU ')
    require(re.search(r'^CELL_MENU checks=\d+ errors=0$', ui, re.M), 'cell-menu')
    cells = rules['cells']
    approved = {src+'>'+dst for src, targets in rules['abut'].items() for dst in targets}
    lines = [
        '## 标准单元与有向衔接', '',
        f"动作库共 {clips} 个片段，{bound} 个用于本轮规则，其中 {split} 个按离地和触地分段。含其他保留完整的片段，共 {segments} 段。检查源帧无遗漏、无重叠，F4 预览和场内开关隔离，确认保存、取消和读取旧版配置。",
        '',
        '| 物理频率 | 逐身高校验的有序组合 | 常规动作组 | 空中接翻 | 关闭后拒绝或回退 | 其中单帧触地接跑 |',
        '| --- | ---: | ---: | ---: | ---: | ---: |',
    ]
    total = Counter()
    trials = rejected = direct_count = early_count = 0
    for hz in RATES:
        opened, denied = verify_cell_sources(logs, hz, takes)
        trials += opened
        rejected += denied
        raw = read_log(logs, 'cells', hz, 'OFFICE_OK')
        runs = re.findall(r'^CELL_HEIGHT (\w+) (\d+) pairs=(\d+) errors=0$', raw, re.M)
        require(Counter((k, int(cm)) for k, cm, _ in runs) == Counter(expected)
                and all(int(n) == len(approved) for _, _, n in runs), (hz, 'cell sizes'))
        v = metrics(logs, 'cells', hz, 'CELL_ABUT', 'OFFICE_OK')
        counts = tuple(int(v[k]) for k in ('checked', 'moves', 'linked', 'denied', 'contacts'))
        require(counts == tuple(len(expected)*n for n in (len(cells)**2, 7, 2, 16, 1)), (hz, v))
        evidence = re.findall(r'^CELL_EDGES (.+)$', raw, re.M)
        require(len(evidence) == 1, (hz, 'cell edges'))
        weights = json.loads(evidence[0])
        require(set(weights) == approved and len(weights) == int(v['pairs'])
                and min(weights.values()) >= len(expected), (hz, weights))
        recorded = {}
        for label in ('ADJACENT', 'EARLY'):
            entries = re.findall(r'^CELL_' + label + r' (.+)$', raw, re.M)
            require(len(entries) == 1, (hz, label))
            recorded[label] = Counter(json.loads(entries[0]))
        direct, early = recorded['ADJACENT'], recorded['EARLY']
        contact = Counter({'turn_front>land': counts[-1], 'land>stride': counts[-1]})
        require(set(direct) == approved and min(direct.values()) >= len(expected)
                and direct + contact == Counter(weights), (hz, 'direct playback evidence'))
        require(sum(early.values()) == 2 * len(expected) and
                all(sum(early[f'{src}>{dst}'] for src in ('takeoff', 'flight')) == len(expected)
                    for dst in ('turn_front', 'turn_back')), (hz, 'early airborne evidence'))
        direct_count += sum(direct.values())
        early_count += sum(early.values())
        total.update(weights)
        lines.append(f"| {hz} Hz | " + " | ".join(map(str, counts)) + " |")
    lines += [
        '',
        '从左栏接到上栏。数字为测试观察到的连接次数。× 表示前一单元结束时的接触条件不符合下一单元的入口。— 表示条件相符但没有登记该方向，保持关闭。数量只代表已跑过的组合，不能说明所有姿势都适合混合。',
        '',
        '| 从 ↓ 到 → | ' + ' | '.join(c['title'] for c in cells.values()) + ' |',
        '| --- |' + ' ---: |'*len(cells),
    ]
    for src, unit in cells.items():
        values = []
        for dst, other in cells.items():
            count = total[src+'>'+dst]
            values.append(str(count) if count else ('×' if unit['output'] != other['input'] else '—'))
        lines.append('| '+unit['title']+' | '+' | '.join(values)+' |')
    return lines + [
        '',
        f"以上共记录 {sum(total.values())} 条衔接，其中 {direct_count} 条为相邻帧实播，{sum(total.values())-direct_count} 条为触地接跑事件。另有 {early_count} 次刚离地时接翻，独立记录前一段实际片源，不充当腾空段实播证据。另在三套灰模的原始身高分别切换 9 个动作版本。冲刺切入时交叉测试 3 条跑姿、3 种衔接模式与左右领步。三档频率合计执行 {trials} 次动作和 {rejected} 次禁用测试。每套模型在每档频率均实际播放了登记的 {bound} 个片段，包含步行跨跳、镜像前翻和冲刺侧翻。仅统计通过输入选中的片段。",
        '',
        '冲刺前翻可在触地当帧进入下一步，按实际触地、支撑脚和跑步入口记录。跳起后接翻沿用这次起跳，独立检查空中是否允许翻转。总开关在动作中途改变时，不中断在途的碰撞和落地处理。',
        '',
    ]


def edge_summary(logs, report, expected):
    heights = set(expected) | {(name, 0) for name in BODIES}
    routes = ('lower', 'arm', 'left', 'corner', 'off', 'gap', 'rise38', 'rise42', 'rise50', 'rise54', 'rise')
    lines = [
        '## 贴边起翻',
        '',
        '三套灰模各测原始身高和五档缩放。起点包括贴右侧楼梯、离开侧壁 26 厘米、镜像贴左侧、绿台棱角、落脚中心越出台面和双台之间的狭缝。白阶顶另从距相邻台面侧壁 38、42、50、54 和 57 厘米处向后翻，逐帧检查双腕转角。检查确实翻转、沿起始方向前进、没有异常位移并重新着地。侧偏统计截止到转入自由下落前，碰撞后的滑移单独交给物理处理。',
        '',
        '| 物理频率 | 起翻次数 | 台面外转下落 | 最大侧偏 mm | 双腕最大单帧转角 |',
        '| --- | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'edges', hz, 'OFFICE_OK')
        runs = re.findall(r'^SIDE_HEIGHT (\w+) b(\d+)_ count=\d+ errors=0$', raw, re.M)
        require(Counter((name, int(size)) for name, size in runs) == Counter(heights), (hz, 'edges'))
        v = metrics(logs, 'edges', hz, 'SIDE_EDGE', 'OFFICE_OK')
        require(int(v['attempts']) == len(routes)*len(heights) and int(v['exits']) == len(heights)
                and float(v['drift_mm']) < 3. and 0 < float(v['wrist_deg']) <= max(50., 3000. / hz), (hz, v))
        lines.append(f"| {hz} Hz | {v['attempts']} | {v['exits']} | {v['drift_mm']} | {v['wrist_deg']}° |")
    shots = Counter()
    rows = json.loads((report / 'edge_skin.json').read_bytes())
    for row in rows:
        name = row['profile']
        tag, route = row['station'].split('_')
        size = int(tag[1:])
        path = report / f"{name}.court_{row['station']}.json"
        take = json.loads(path.read_bytes())
        prefix = 'ref_044' if route.startswith('rise') or route in ('lower', 'arm', 'left') else 'ref_043'
        require(take['name'] == 'court_'+row['station'] and take['hz'] == 120 and
                take['frames'] == row['frames'] == 270 and
                (abs(take['height']*100-size) < .01 if size else abs(take['ratio']-1.) < .001) and
                any(c.startswith(prefix) for c in take['clips']), path)
        require(row['minimum'][0] >= -3. and row['turn'][0] <= 50., row)
        wrist = row['wrist']
        require(take['events'][1][0] == wrist['cut'] and wrist['step_mm'] < (150. if route == 'off' else 60.)
                and wrist['change_mm'] < 75., row)
        shots[name, size, route] += 1
    require(shots == Counter((name, size, route) for name, size in heights for route in routes), 'edge captures')
    grounded = max(r['wrist']['step_mm'] for r in rows if not r['station'].endswith('_off'))
    falling = max(r['wrist']['step_mm'] for r in rows if r['station'].endswith('_off'))
    lines += [
        '',
        f"从片段切换前 3 个采样点起一直量到结束，双腕相邻帧最大位移在普通收势时为 {grounded:.2f} 毫米，在台外转下落时为 {falling:.2f} 毫米。两种上限分别为 60 和 150 毫米。下落时世界速度较大，还检查相邻两步位移向量之差，最大 {max(r['wrist']['change_mm'] for r in rows):.2f} 毫米，上限 75 毫米。这些是当前灰模的回归阈值。",
        '',
        f"120 Hz 检查 {len(rows)} 段，共 {sum(r['frames'] for r in rows):,} 帧。主身体与地面和相邻实体之间的最小有符号间距为 {min(r['minimum'][0] for r in rows):.2f} 毫米，受测关节最大相邻帧转角 {max(r['turn'][0] for r in rows):.2f}°。未计角、翼和服装。",
        '',
    ]
    return lines


# Coverage per body, independent of the aggregate printed by Godot. New
# assertions are welcome. A larger unrelated group cannot hide a missing one.
FRAMEWORK_MINIMUM = {
    'compound_body': 7, 'edge_east_first': 12, 'edge_north_first': 12,
    'ray_volume': 3 * 2 * 2 * 3 * 2, 'round_corner': 5 * 5 * 2,
    'delayed_feedback': 3, 'landing_edge': 14, 'equivalent_surfaces': 32,
    'air_shapes': 12, 'moved_wall': 4, 'removed_wall': 4, 'finite_faces': 9,
}


def validate_framework(raw, total):
    rows = re.findall(r'^MOVEMENT_SECTION (\w+) (\w+) checks=(\d+)$', raw, re.M)
    measured = {}
    for body, section, n in rows:
        key = body, section
        require(body in BODIES and key not in measured, ('framework duplicate or unknown body', key))
        measured[key] = int(n)
    sections = set(FRAMEWORK_MINIMUM) | {section for _, section in measured}
    for body in BODIES:
        for section in sections:
            n = measured.get((body, section), 0)
            require(n >= FRAMEWORK_MINIMUM.get(section, 1), ('framework coverage', body, section, n))
    require(sum(measured.values()) == total, ('framework total', total, sum(measured.values())))


def terrain_summary(logs, report, expected):
    lines = [
        '## 空翻、抓沿和地形变化', '',
        '每档身高都覆盖公司庭院与本地场的前、后翻。庭院抓沿登顶与松手另外计数。每个频率另有 15 次从 F7 转镜头、按 S 倒步、松开后按 E 抓沿和 C 松手的检查。最大轨迹偏差取庭院空翻期间实际位置与计划位置的距离。框架检查包含等尺寸盒子、凸包和三角网格的动作与落脚位置一致性、前方立柱对手腕轨迹的影响、同一物体多块碰撞形状、台沿落脚误差、外角斜撞时的沿墙分量、共边墙体的两种创建顺序、相差 1 毫米的遮挡，以及支撑移走和删除。每套身体分别核对各类检查数量。',
        '',
        '| 物理频率 | 庭院空翻 | 本地场路线 | 庭院抓沿登顶 | 庭院抓沿松手 | 最大轨迹偏差 mm | 框架检查 | 生成地形 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'flips', hz, 'OFFICE_OK')
        runs = re.findall(r'^FLIP_HEIGHT (\w+) f(\d+)_ count=\d+ errors=0$', raw, re.M)
        require(Counter((name, int(cm)) for name, cm in runs) == Counter(expected), (hz, 'flips'))
        v = metrics(logs, 'flips', hz, 'FLIP_TERRAIN', 'OFFICE_OK')
        q = metrics(logs, 'terrain', hz, 'TERRAIN_RESULTS', 'OFFICE_OK')
        c = metrics(logs, 'framework', hz, 'MOVEMENT_CONTRACT', 'OFFICE_OK')
        require(tuple(int(v[k]) for k in ('attempts','correct','local','grabs','releases')) ==
                (531,531,60,30,30) and int(v['turned']) == len(expected), (hz, v))
        require(int(q['seed']) == 42013 and int(q['count']) == 6*9*2*len(expected), (hz, q))
        validate_framework(read_log(logs, 'framework', hz, 'OFFICE_OK'), int(c['checks']))
        drift = float(v['drift'])*1000.
        lines.append(f"| {hz} Hz | {v['correct']} | {v['local']} | {v['grabs']} | {v['releases']} | "
                     f"{drift:.1f} | {c['checks']} | {q['count']} |")
    lines += [
        '',
        '从种子 42013 开始连续取六组。每组包含矮栏、宽台、坡面、落差、低顶、途中出现墙、深断崖、途中失去落点和斜向跨坡顶接缝，各试向前与向后两个方向。生成场景检查运动结果，未对每个随机地形做逐顶点测量。',
        '',
        '以下是 120 Hz 固定路线的逐帧结果。用灰模身体网格检查与地形的间距，允许 3 mm 误差。抓沿还检查双手的支撑距离和滑动范围。角、翼、衣物等附加部位不参与这组判定。',
        '',
        '| 身高 | 片段 | 帧数 | 最小间距 mm | 最大单帧转角 | 手掌最大离面 mm | 手掌最大滑动 mm |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    counts = Counter()
    groups = defaultdict(list)
    palms = defaultdict(list)
    for row in json.loads((report / 'flip_skin.json').read_bytes()):
        tag, route, mode = row['station'].split('_')
        size = int(tag[1:])
        name = row['profile']
        key = (name, size, route, mode)
        require(tag == f'f{size}' and (name, size) in expected and row['frames'] > 0, key)
        require(row['minimum'][0] >= -3 and row['turn'][0] <= 50, key)
        counts[key] += 1
        groups[size].append(row)
        if route in ('climb', 'letgo'):
            grip = row['grip']
            hands = grip['hands']
            require(grip['depth_mm'] >= 5. and sorted(p['limb'] for p in hands) == ['hand_l','hand_r'], key)
            require(all(p['samples'] >= 48 and -3. <= p['gap_mm'] <= 15. and p['span_mm'] <= 6.
                        for p in hands), key)
            palms[size].extend(hands)
    shots = Counter()
    for name, size in expected:
        routes = 'up down cross away flush stair first side bar55 bar80'.split()
        if size >= 135:
            routes.append('bar105')
        shots.update((name,size,r,m) for r in routes for m in 'qes')
        shots.update((name,size,r,m) for r in ('climb','letgo') for m in '01')
        shots.update((name,size,r,'q') for r in ('seam','posts','barSprint'))
    require(counts == shots, ('flip_skin', shots-counts, counts-shots))
    for size in SIZES:
        rows = groups[size]
        frames = sum(row['frames'] for row in rows)
        gap = min(row['minimum'][0] for row in rows)
        angle = max(row['turn'][0] for row in rows)
        hand_gap = max(p['gap_mm'] for p in palms[size])
        slide = max(p['span_mm'] for p in palms[size])
        lines.append(f'| {size} cm | {len(rows)} | {frames} | {gap:.2f} | {angle:.2f}° | {hand_gap:.2f} | {slide:.2f} |')
    return lines + ['', '逐帧明细保存在 build/validation/flip_skin.json。', '']


def summarize(build):
    logs = build / 'logs'
    report = build / 'validation'
    expected = {(name, size) for name in BODIES for size in SIZES}
    previews = read_log(logs, 'preview-sizes', None, 'PREVIEW_SIZES_OK ')
    summaries = re.findall(r'^PREVIEW_SIZES_OK episodes=(\d+) per_profile=(\d+) checks=\d+$', previews, re.M)
    require(len(summaries) == 1, 'missing preview counts')
    total, per_profile = map(int, summaries[0])
    require(per_profile > 0 and total == per_profile * len(expected), 'preview total')
    batches = re.findall(r'^PREVIEW_SIZE (\w+) (\d+) total=(\d+) errors=0$', previews, re.M)
    require(Counter((name, int(size)) for name, size, _ in batches) == Counter(expected), 'preview sizes')
    require([int(row[2]) for row in batches] == list(range(per_profile, total + 1, per_profile)), 'preview count')
    peaks = defaultdict(list)
    lines = [
        '# 公司庭院 · 五档身高回归',
        '',
        '三套独立绑定的成人灰模，各自按比例缩放到五档身高。使用公司全套动作，输入由测试脚本发送。每档物理频率都跑相同的组合。相邻输入时机在低频率下可能落到同一帧。',
        '',
        '## 输入与衔接',
        '',
        '| 频率 | 墙前起跳 | 最慢离地 | 抓蓝墙 | 登台 | 其中按 F 前已上台 | 登台峰值速度 | 指定身高衔接 | 原身高衔接 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    for hz in RATES:
        raw = read_log(logs, 'sizes', hz, 'OFFICE_OK')
        results = re.findall(r'^SIZE (\w+) (\d+) jump=([\d.]+) failures=(\d+)$', raw, re.M)
        require(Counter((name, int(size)) for name, size, _, _ in results) == Counter(expected), hz)
        for name, size, peak, failures in results:
            require(failures == '0', (hz, name, size))
            peaks[name, int(size)].append(f'{float(peak):.3f}')
        wall = metrics(logs, 'wall-jumps', hz, 'WALL_INPUT', 'WALL_INPUT_OK')
        roof = read_log(logs, 'wall-jumps', hz, 'WALL_INPUT_OK')
        require(roof.count(f'WALL_ROOF hz={hz} clear=6 blocked=9 retries=9\n') == 1, (hz, 'roof'))
        air = metrics(logs, 'air-transfers', hz, 'AIR_TRANSFER', 'AIR_TRANSFER_OK')
        pairs = [int(metrics(logs, key, hz, 'FLOW_RESULT', 'SEQUENCES_OK')['pairs'])
                 for key in ('sized-pairs', 'combinations')]
        caught = int(air['caught'])
        reached = int(air['total']) - caught
        delay = round(float(wall['launch'].removesuffix('s')) * 1000)
        require((int(wall['count']), caught, reached, *pairs) == (1680, 180, 900, 810, 162), hz)
        speed = float(air['peak'].removesuffix('m/s'))
        lines.append(f"| {hz} Hz | {wall['count']} | {delay} ms | {caught} | {reached} | {air['landed_first']} | {speed:.3f} m/s | {pairs[0]} | {pairs[1]} |")
    lines += [
        '',
        '离地取控制器比起点高 1.5 厘米的时刻。若按 F 时已经跳到目标高度，还须验证此前实际腾空及按 F 后仍站稳目标台面。登台速度按进入动作到落地期间的控制器位移计算。各次起跳还须实际升高超过 32 厘米。这些数值不包含设备和显示延迟。',
        '',
        '另测同一面墙上方距地 2.45 米的临时顶板。每档物理频率下，三套角色共 6 次可跳（120、135 厘米），9 次被拦住（150、165、180 厘米）。移开顶板后，9 次都等到再次按键才起跳。这些用例单独计数。',
        '',
        f'F4 预览另测 {len(BODIES)} 个角色 × {len(SIZES)} 档身高 × {per_profile} 组动作与衔接，共 {total:,} 组。',
        '',
        '## 各角色的实测结果',
        '',
        '跳高按 30 / 60 / 120 Hz 列出，单位为米。其余列来自 120 Hz 下统一灰模的完整蒙皮。每组检查 18 条路线，帧数不包括额外的输入时机压力测试。',
        '',
        '| 角色 | 身高 | 贴墙跳高度 | 帧数 | 最小净空 mm | 扶沿间隙 mm | 迈阶间隙 mm | 支撑平移 mm |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
    ]
    rows = json.loads((report / 'height_skin.json').read_bytes())
    by_actor = defaultdict(dict)
    for row in rows:
        tag, station = row['station'].split('_', 1)
        require(re.fullmatch('h[0-9]+', tag), tag)
        key = row['profile'], int(tag[1:])
        require(station not in by_actor[key], (key, station))
        require(row['frames'] > 0 and row['minimum'][0] >= -3 and row['turn'][0] <= 50, (key, station))
        by_actor[key][station] = row
    require(set(by_actor) == expected, 'body × height')
    total_frames = 0
    for name, title in BODIES.items():
        for size in SIZES:
            group = by_actor[name, size]
            require(set(group) == STATIONS, (name, size, set(group) ^ STATIONS))
            frames = sum(r['frames'] for r in group.values())
            total_frames += frames
            floor = min(r['minimum'][0] for r in group.values())
            support = [r['support'] for r in group.values() if 'support' in r]
            require(support and all(r['gap_mm'] <= 15 and r['span_mm'] <= 6 for r in support), (name, size))
            def maximum(limb):
                values = [r['gap_mm'] for r in support if r['limb'] == limb]
                return f'{max(values):.2f}' if values else '—'
            motion = max(r['span_mm'] for r in support)
            jumps = ' / '.join(peaks[name, size])
            lines.append(f"| {title} | {size} cm | {jumps} | {frames:,} | {floor:.2f} | "
                         f"{maximum('palm_l')} | {maximum('sole_r')} | {motion:.2f} |")
    lines += [
        '',
        f'共检查 {len(rows)} 条角色、身高与路线组合，合计 {total_frames:,} 帧。净空是采样顶点与地面或相应障碍表面的最小有符号间距，负数表示穿入。',
        '',
        '扶沿和迈阶取 R063 左手、R062 右脚承重阶段内离台面最大的间隙。支撑平移取该阶段手或脚的蒙皮中心在水平面上移动范围的包围盒对角线长度。破折号表示该组未触发相应承重动作。',
        '',
    ]
    deepest = min(rows, key=lambda r: r['minimum'][0])
    distance, frame, _, joint, clip = deepest['minimum']
    negative = sum(row['minimum'][0] < 0 for row in rows)
    lines += [
        f"按每条路线的最小值统计，{negative} 条出现负间距。此组验收容差为 3 毫米。最小间距 {distance:.2f} 毫米，"
        f"发生在{BODIES[deepest['profile']]} `{deepest['station']}` 第 {frame} 帧，片段 `{clip}`，顶点主要绑定到 `{joint}`。帧号从 0 起，按 120 Hz 计。",
        '',
        '## 实际选中的动作',
        '',
        '取 120 Hz 的播放记录。迈阶为 R062，扶沿为 R063，高攀为 R064。“跳＋”表示按空格起跳后再按 F。F7、F8 和 F10 先在地面尝试 F，站着够不到时再跳。两条绿色通道一律从外侧起跳。空中选择会随按键时机变化。',
        '',
        '| 角色 | 身高 | F10 台阶 60 cm | F8 平台 84 cm | F7 高台 160 cm | 左括号 142 cm | 右括号 87 cm |',
        '| --- | ---: | --- | --- | --- | --- | --- |',
    ]
    for name, title in BODIES.items():
        for size in SIZES:
            group = by_actor[name, size]
            actions = [selected_action(report, group[k], size)
                       for k in ('rise14', 'rise12', 'rise11', 'jump16', 'jump17')]
            lines.append(f"| {title} | {size} cm | " + " | ".join(actions) + " |")
    lines += [
        '',
        '同样身高下，三套角色的缩放比例可能不同。地面选动作沿用每套原骨架的身高比例，空中还会扣除已上升的距离。比如 F10 可对照 165 厘米的三套灰模。触及范围尚未按独立臂长或腿长重算。',
        '',
        '在仓库根目录运行 `.\\tools\\motion.ps1 test` 重新生成。明细见 `build/validation/height_skin.json`，汇总见 `build/validation/height_summary.md`。',
        '',
    ]
    lines += entry_summary(logs, expected)
    lines += stair_summary(logs, report, expected)
    lines += reach_summary(logs, report)
    lines += air_summary(logs, report, expected)
    lines += contact_summary(logs, report, expected)
    lines += edge_summary(logs, report, expected)
    lines += balance_summary(logs, report)
    lines += cell_summary(logs, expected)
    lines += terrain_summary(logs, report, expected)
    return '\n'.join(lines)


if __name__ == '__main__':
    output = BUILD / 'validation' / 'height_summary.md'
    result = summarize(BUILD)
    output.write_text(result, encoding='utf-8', newline='\n')
    print('HEIGHT_SUMMARY_OK', output.name)
