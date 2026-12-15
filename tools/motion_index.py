"""Write the public Chinese lookup table from the same clips the inspector loads.

Run with ordinary Python 3.10+ or Blender's bundled Python. Preserve the REF02
base numbers and verify each separately delivered take, including the two
JogToFlip curves which share a name but come from different files.
"""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MOVES = ROOT / 'godot/library/motions/humanoid.json'
DONOR = ROOT / 'assets/ref02'
REFERENCES = {'R043D': 'JogToFlip', 'R144': 'Side144'}


def read(path):
    return json.loads(path.read_bytes())


def validate(records, source, variants):
    codes = {}
    bank, extra, samples = [], [], {}
    for key, row in records.items():
        code = row['code']
        if code in codes or not row['title'] or not row['command']:
            raise ValueError(f'Invalid or duplicate entry {code} ({key})')
        codes[code] = key
        if 'compare' in row and (row['compare'] not in records or row['compare'] == key):
            raise ValueError(f'Broken comparison for {code}')
        if not row.get('company'):
            continue
        name = row['ref_take']
        if code in REFERENCES:
            samples[code] = name
        elif name in variants['tracks']:
            extra.append(name)
        else:
            bank.append(name)
    for group, data in ((bank, source), (extra, variants)):
        if Counter(group) != Counter(data['tracks'].keys()):
            raise ValueError('Missing or repeated donor track')
    if samples != REFERENCES:
        raise ValueError('Missing standalone reference curve')
    for number, entry in source['movements'].items():
        row = records[codes['R' + number]]
        if not row.get('company') or row['ref_take'] != entry['take'] or row['ref_id'] != number:
            raise ValueError(f'Incorrect original ID {number}')
    return codes


def category(row):
    if row.get('company'):
        if row.get('office_only'): return '公司庭院'
        if row.get('selectable'): return '公司可选'
        return '公司原片' if row['preferred'] else '仅检视'
    return '组合' if 'ref_take' in row else '本地主库'


def export(catalog):
    records = read(catalog)
    source = read(DONOR / 'index.json')
    variants = read(DONOR / 'variants.json')
    codes = validate(records, source, variants)
    counts = Counter(category(row) for row in records.values())
    num = len(records)
    company = sum(bool(row.get('company')) for row in records.values())
    primary = sum(bool(row['preferred']) for row in records.values())
    groups = list(dict.fromkeys(row['group'] for row in records.values()))
    selectable = sum(bool(r.get('selectable')) for r in records.values())
    office = sum(bool(r.get('office_only')) for r in records.values())
    inspect = sum(bool(r.get('reference_only')) for r in records.values())
    if primary + selectable + office + inspect != num:
        raise ValueError("Overlapping or unassigned motion categories")
    index = {
        '版本': 2, '主库': 'res://library/motions/humanoid.json',
        '主库摘要': sha256(catalog.read_bytes()).hexdigest(),
        '动作数': num, '分组数': len(groups), '主选片段': primary, '公司片段': company,
        '搭配可选片段': selectable, '公司庭院专用片段': office, '仅检视片段': inspect,
        '原编号数': len(source['movements']), '来源版本': source['commit'], '分类统计': dict(counts),
        '说明': '按统一编号检索。编号与动作键均可用于查找。时长为片段原长，实际速度、位移和落地由训练场控制器决定。',
        '动作': []
    }
    lines = ['# 动作目录', '',
             f'三套灰模共用 **{num} 段**，含 {primary} 段主选、{selectable} 段搭配可选、{office} 段公司庭院专用、{inspect} 段仅检视。'
             f'公司版共 {company} 段，保留全部 {len(source["movements"])} 个原编号。组合动作单列。'
             '同一段适配多种体型只计一次。', '',
             '[公司庭院](公司庭院.cmd) · [动作搭配](动作搭配.cmd) · [公司列表](公司动作.cmd) · [训练场操作](README.md) · [合并依据与试跑路线](docs/REF02整合.md) · '
             '[机器可读索引](动作索引.json) · [素材鸣谢](godot/素材鸣谢.md)', '',
             '在训练场按 **F3** 看公司列表，按 **/** 输入中文名或原编号。'
             '输入 `043` 选择 R043，按回车确认，再按回车可切换到 A070。'
             '对照时保持镜头和播放进度比例。T 换体型，M 返回训练场。', '',
             '表中“对照”是可用回车切换的另一版。“主选”包含自动衔接和组合内部片段。'
             '独立样片和仅供对照的片段可在检视台播放。', '']
    # Put the original sequence first to make the old office index easy to scan.
    sections = [('公司动作与变体', sorted((k for k, r in records.items() if r.get('company')),
                                        key=lambda k: records[k]['code']))]
    for group in groups:
        keys = [k for k, r in records.items() if r['group'] == group and not r.get('company')]
        if keys:
            sections.append((group, keys))
    for label, keys in sections:
        lines += [f'## {label}（{len(keys)}）', '',
                  '| 编号 | 中文名称 | 操作或用途 | 对照 | 秒 | 动作键 | 来源 |',
                  '| --- | --- | --- | --- | ---: | --- | --- |']
        for key in keys:
            r = records[key]
            other = records[r['compare']]['code'] if 'compare' in r else ''
            command = r['command']
            title = r['title']
            seconds = r['seconds']
            lines.append(f"| {r['code']} | {title} | {command} | {other or '—'} | {seconds:.2f} | `{key}` | {r['source']} |")
            row = {
                '编号': r['code'], '名称': title, '动作键': key, '分组': r['group'],
                '类别': category(r), '主选': r['preferred'], '操作': command,
                '对照': other, '时长秒': round(seconds, 6), '循环': r['loop'], '帧数': r['frames'],
                '标记': r['markers'], '来源': r['source'], '备注': r['note']
            }
            if r.get('company'):
                old = source['movements'].get(r['ref_id'], {})
                row.update(公司编号=r['ref_id'], 原名=old.get('title', ''), 原动作键=r['ref_key'],
                           源片段=r['ref_take'], 原帧数=r['ref_frames'], 原参数=r.get('ref_settings', {}))
            elif r['aliases']:
                row['关联原编号'] = r['aliases']
            if key == 'ref_slide':
                row['组成'] = ['R046', 'R047', 'R048']
            index['动作'].append(row)
        lines.append('')
    if len(index['动作']) != len(codes):
        raise ValueError('Incomplete motion directory')
    return {'动作目录.md': '\n'.join(lines), '动作索引.json': json.dumps(index, ensure_ascii=False, indent=2) + '\n'}


def main(args):
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--catalog', type=Path, default=MOVES)
    ns = parser.parse_args(args)
    for name, value in export(ns.catalog).items():
        path = ROOT / name
        data = value.encode('utf-8')
        if ns.check:
            if not path.is_file() or path.read_bytes() != data:
                raise SystemExit(f'Outdated {name}. Run python tools/motion_index.py')
        elif not path.is_file() or path.read_bytes() != data:
            path.write_bytes(data)
    print('INDEX_OK', len(read(ns.catalog)), 'clips')


if __name__ == '__main__':
    main(sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:])
