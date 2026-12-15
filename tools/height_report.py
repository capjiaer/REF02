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


def summarize(build):
    logs = build / 'logs'
    report = build / 'validation'
    expected = {(name, size) for name in BODIES for size in SIZES}
    previews = read_log(logs, 'preview-sizes', None, 'PREVIEW_SIZES_OK episodes=1440 ')
    batches = re.findall(r'^PREVIEW_SIZE (\w+) (\d+) total=(\d+) errors=0$', previews, re.M)
    require(Counter((name, int(size)) for name, size, _ in batches) == Counter(expected), 'preview sizes')
    require([int(row[2]) for row in batches] == list(range(96, 1441, 96)), 'preview count')
    peaks = defaultdict(list)
    lines = [
        '# 公司庭院 · 五档身高回归',
        '',
        '三套独立绑定的成人灰模，各自按比例缩放到五档身高。使用公司全套动作，输入由测试脚本发送。每档物理频率都跑相同的组合。相邻输入时机在低频率下可能落到同一帧。',
        '',
        '## 输入与衔接',
        '',
        '| 频率 | 墙前起跳 | 最慢离地 | 抓蓝墙 | 登台 | 登台峰值速度 | 指定身高衔接 | 原身高衔接 |',
        '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |',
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
        lines.append(f"| {hz} Hz | {wall['count']} | {delay} ms | {caught} | {reached} | {speed:.3f} m/s | {pairs[0]} | {pairs[1]} |")
    lines += [
        '',
        '离地取控制器比起点高 1.5 厘米的时刻。登台速度按进入动作到落地期间的控制器位移计算。各次起跳还须实际升高超过 32 厘米。这些数值不包含设备和显示延迟。',
        '',
        '另测同一面墙上方距地 2.45 米的临时顶板。每档物理频率下，三套角色共 6 次可跳（120、135 厘米），9 次被拦住（150、165、180 厘米）。移开顶板后，9 次都等到再次按键才起跳。这些用例单独计数。',
        '',
        'F4 预览另测 3 个角色 × 5 档身高 × 96 组动作与衔接，共 1,440 组。',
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
    lines += [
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
    return '\n'.join(lines)


if __name__ == '__main__':
    output = BUILD / 'validation' / 'height_summary.md'
    result = summarize(BUILD)
    output.write_text(result, encoding='utf-8', newline='\n')
    print('HEIGHT_SUMMARY_OK', output.name)
