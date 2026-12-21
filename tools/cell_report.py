"""Build the offline Std Cell inspector and its machine-readable evidence."""
from argparse import ArgumentParser
from collections import Counter, defaultdict
from itertools import product
import json
import math
from pathlib import Path

from cell_validation import (EXERCISES, MODES, PHASES, SIZES, atlas, meshes, playback, read,
                             selected, sequence, terrain, terrain_meshes)
from terrain_report import BODIES, HZ, LABEL, PASS, ROOT, require, table

STATUS = {"played": "播到所选段", "fallback": "回到原片", "not_started": "未进入装配", "interrupted": "未播到所选段"}
FOLLOW = {"entered": "已接入", "blocked": "后续受阻", "not_sent": "未发后续键", "missed": "未接入"}
METRICS = ("raw_deg", "degrees", "raw_limb_mm", "raw_pelvis_mm", "pelvis_mps", "delta_mps",
           "surface_mm", "slide_mm", "contact_pairs", "mode", "flags")
NAMES = {"jump": "原地跳", "frontflip": "站定前翻"}


def packed(obj):
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def peak(seq, field):
    return max((row[field] for row in seq if row[field] is not None), default=None)


def live_summary(runs):
    return {"runs": len(runs), "max_step_deg": peak(runs, "degrees"), "max_pelvis_mps": peak(runs, "pelvis_mps"),
            "min_surface_mm": min(x["surface_mm"] for x in runs), "max_delta_mps": peak(runs, "delta_mps"),
            "peak_contact_mm": peak(runs, "slide_mm")}


def index_playback(trials, skins):
    # A *directed* edge gets evidence only from adjacent observed phases.
    # A transition that merely could have played is absent from this index.
    adjacent = defaultdict(list)
    recipes = defaultdict(list)
    for trial in trials:
        k = (trial["action"], selected(trial))
        recipes[k].append(trial)
        for seam in trial["seams"]:
            adjacent[trial["profile"], seam["from"], seam["to"]].append(seam)
    verified = defaultdict(list)
    for (body, a, b), items in sorted(adjacent.items()):
        verified[body].append({"from": a, "to": b, **live_summary(items)})
    result = []
    for action, mask in product(PHASES, range(8)):
        runs = recipes[action, mask]
        samples = [s for s in skins if s["action"] == action and s["mask"] == mask]
        result.append(dict(action=action, mask=mask, parts=sequence(action, mask),
                           substitutions=sum(len(r["confirmed"]) for r in runs),
                           meshes=len(samples), mesh_min_mm=min(r["minimum"][0] for r in samples),
                           mesh_frames=sum(r["frames"] for r in samples), near_cut_mm=peak(samples, "near_cut_mm"),
                           push_mm=peak(samples, "push_mm"), land_mm=peak(samples, "land_mm"),
                           push_step_mm=peak(samples, "push_step_mm"), land_step_mm=peak(samples, "land_step_mm"),
                           land_samples=sum(s["land_step_mm"] is not None for s in samples),
                           **live_summary(runs)))
    return verified, result


def compact_ports(ports):
    result = {}
    for name, port in ports.items():
        pose = port["pose"]["pelvis"]
        result[name] = [port["support_hint"], round(math.hypot(*pose["v"]), 2),
                        round(math.hypot(*pose["omega"]), 1), round(port["yaw_deg"], 1)]
    return result


def compact_rigs(data):
    rigs = {}
    for body, rig in data["rigs"].items():
        join = {r["from"] + ">" + r["to"]: [r[m] for m in METRICS]
                for r in rig["pairs"] if "flags" in r}
        live = {r["from"] + ">" + r["to"]: r for r in rig["verified"]}
        rigs[body] = {"pairs": join, "verified": live,
                      "ports": {uid: compact_ports(p) for uid, p in rig["ports"].items()}}
    return rigs


def compact_runs(trials):
    result = {}
    for r in trials:
        if r["owner"]:
            continue
        key = "|".join(str(r[k]) for k in ("action", "mask", "profile", "cm", "hz", "site", "mode"))
        result[key] = [r["first_air"], round(r["peak_m"], 3), round(r["end_m"], 3), r["intervals"],
                       r["degrees"], r["pelvis_mps"], r["surface_mm"], len(r["confirmed"]),
                       [[s["frame"], s["degrees"], s["pelvis_mps"], s["limb_mm"]] for s in r["seams"]],
                       r["gap_mm"]["push"], r["gap_mm"]["land"], r["arrival_weight"]]
    return result


class Field:
    """Keep the outcome of the input separate from the pose actually played."""
    def __init__(self, spec):
        self.spec = spec
        self.sites = sorted(spec["open"] + spec["confined"] + spec["angles"] + [32])
        self.trials = {}
        self.by_site = defaultdict(Counter)
        self.conditions = defaultdict(dict)
        self.open = Counter()
        self.open_done = 0
        self.by_move = defaultdict(Counter)
        self.results = defaultdict(Counter)
        self.reasons = Counter()
        self.outcomes = Counter()
        self.counts = Counter()
        self.strings = {}

    def intern(self, value):
        return self.strings.setdefault(value, len(self.strings))

    def add(self, row, mask):
        mix = row["mix"]
        move, lane, result = row["move"], row["station"], row["result"]
        flag = mix["status"]
        key = "|".join(str(x) for x in (move, mask, row["body"], row["cm"], row["hz"], lane))
        require(key not in self.trials, f"重复地形样本 {key}")
        description = row["reason"]
        if flag == "fallback":
            why = mix["plan"]["fallback"]
            self.reasons[why] += 1
        elif flag == "not_started":
            why = row.get("request", {}).get("result") or LABEL[result]
        elif flag == "interrupted":
            why = "未观察到 " + "、".join(mix["missing"])
        else:
            why = ""
        if lane in self.spec["open"]:
            self.open[flag] += 1
            self.open_done += int(flag == "played" and result in PASS)
        self.by_site[lane][flag] += 1
        self.by_move[move][flag] += 1
        self.results[flag][result] += 1
        self.outcomes[result] += 1
        self.counts[flag] += 1
        identity = move, mask, row["body"], row["cm"], lane
        next_key = row["events"].get("follow")
        gain = row.get("request", {}).get("gain_m")
        seq = tuple(uid for _, uid in mix["observed"])
        self.conditions[identity][row["hz"]] = (flag, result, seq, row.get("follow_up"), row["horizontal_m"])
        trace = " → ".join(f"{uid.split('/')[0]} ({tick})" for tick, uid in mix["observed"])
        self.trials[key] = [self.intern(flag), self.intern(result), self.intern(why), self.intern(trace),
                            self.intern(description), self.intern(row.get("follow_up", "")), row["horizontal_m"],
                            row["rise_m"], row["min_mm"], row["joint_deg"],
                            row["push_mm"] if row["push_ticks"] else None, row["land_mm"] if row["land_ticks"] else None,
                            next_key, round(gain, 3) if gain is not None else None]

    def frequencies(self):
        """Compare the same actor, input and launch site. Sampling times can differ."""
        changed = Counter()
        widest = {}
        for key, rates in sorted(self.conditions.items()):
            require(set(rates) == set(HZ), f"缺少同条件物理频率 {key}")
            for i, label in enumerate(("selection", "result", "sequence", "follow_up")):
                changed[label] += int(len({v[i] for v in rates.values()}) > 1)
            dist = [rates[hz][4] for hz in HZ]
            delta = round(max(dist) - min(dist), 3)
            move, mask, body, cm, lane = key
            if move not in widest or delta > widest[move]["range_m"]:
                widest[move] = dict(mask=mask, body=body, cm=cm, lane=lane, distances_m=dist, range_m=delta)
        return dict(hz=HZ, cases=len(self.conditions), differences=dict(changed), widest=widest)

    def summary(self):
        return {"sites": {k: self.spec["names"][k - 1] for k in self.sites},
                "exercise": self.spec["compositions"], "total": len(self.trials),
                "status": STATUS, "counts": dict(self.counts), "results": dict(self.results),
                "open_sites": self.spec["open"], "open_counts": dict(self.open), "open_completed": self.open_done,
                "by_site": dict(self.by_site), "by_move": dict(self.by_move),
                "fallback": dict(self.reasons)}

    def compact(self):
        return {**self.summary(), "commands": {k: self.spec["commands"][k] for k in EXERCISES},
                "bindings": {k: dict(self.spec["bindings"])[k] for k in EXERCISES},
                "trial": self.trials, "labels": LABEL, "follow": FOLLOW, "strings": list(self.strings)}


def inspector(data, trials, field):
    blob = {"bodies": BODIES, "version": data["stamp"]["suite"][:12], "hz": HZ, "sizes": SIZES,
            "cells": data["rules"]["cells"], "abut": data["rules"]["abut"], "parts": data["parts"], "modes": MODES,
            "rigs": compact_rigs(data), "metrics": METRICS, "recipes": data["recipes"], "options": NAMES,
            "play": compact_runs(trials), "field": field.compact()}
    html = (ROOT / "tools/cell_lookup.html").read_text(encoding="utf8")
    require(html.count("__CELL_PAYLOAD__") == 1, "子动作查询模板无效")
    return html.replace("__CELL_PAYLOAD__", packed(blob).replace("<", "\\u003c"))


def outputs(folder):
    meta = read(folder / "mountain.json")
    spec = meta["suite"]
    data, rules = atlas(folder, spec["version"])
    trials = playback(folder, data["stamp"])
    skins = meshes(folder, data["stamp"], trials)
    hills = terrain_meshes(folder, meta)
    field = Field(spec)
    for r, mask in terrain(folder, spec, data["parts"]):
        field.add(r, mask)
    verified, recipes = index_playback(trials, skins)
    for body, rig in data["rigs"].items():
        rig["verified"] = verified[body]
    data.update(engine=spec["version"], rules=rules, recipes=recipes, terrain=field.summary(),
                frequency_comparison=field.frequencies(),
                units={"p": "m", "q": "xyzw", "v": "m/s", "omega": "deg/s",
                       "first": "inclusive", "limit": "exclusive", "pose": "rebased rig, source path included"})
    return {"子动作库.json": packed(data) + "\n",
            "子动作实测.md": document(data, trials, skins, hills, field),
            "子动作查询.html": inspector(data, trials, field)}


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "build/validation")
    parser.add_argument("--target-dir", type=Path, default=ROOT / "docs")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    files = outputs(args.data)
    if not args.check:
        args.target_dir.mkdir(parents=True, exist_ok=True)
    for name, content in files.items():
        path = args.target_dir / name
        if args.check:
            require(path.read_bytes() == content.encode("utf8"), f"{name} 需要更新")
        else:
            path.write_text(content, encoding="utf8", newline="\n")
    print("CELL_REPORT_OK", *files)


def document(data, trials, skins, hills, field):
    units, atlas_rows = data["parts"], data["rigs"]
    count = Counter({k: sum(p["cell"] == k for p in units.values()) for k in data["rules"]["cells"]})
    total = sum((Counter(body["counts"]) for body in atlas_rows.values()), Counter())
    active = {p["clip"] for p in units.values()}
    lines = [
        "# 子动作装配实测", "",
        "[三栏对照](预览/子动作对照.mp4) · [离线查询](子动作查询.html) · [操作与约束](标准动作单元.md) · [全部接口和测量值](子动作库.json) · [山地对照](山地实测.md)", "",
        f"Godot {data['engine']['engine']}，地形与控制器版本 `{data['stamp']['suite'][:12]}`，"
        f"子动作测量版本 `{data['stamp']['measure'][:12]}`。", "",
        "在公司庭院站定，按 F4，选择「公司全套」后按 5。保留团身起跳和落地，只把「向前翻转」换成「剪式 R061」。"
        "用 V 对比单段和完整动作，Enter 应用，再按 Q。F1 可看当前来源，K 可记录问题。", "",
        "![团身起跳、剪式翻转、团身落地](预览/子动作装配.png)", "",
        "## 从规则到实际动作", "",
        f"{len(active)} 个已登记源片段给出 {len(units)} 个区间。" +
        "、".join(f"{data['rules']['cells'][k]['title']} {n} 段" for k, n in count.items()) + "。"
        "每个区间保留原动作编号、来源、启用范围、首尾姿势、各关节线速度和角速度。", "",
        f"对每套原身高灰模分别检查 {len(units)} × {len(units)} 个有向组合，含同段接自己。"
        f"共 {sum(total.values()):,} 项，{total['candidate'] + total['adapt']:,} 项需要实际采样。"
        "地面和空中接口不符先排除。方向未登记的单独列出。", "",
    ]
    table(lines, ["灰模", "接口不符", "未登记", "停用", "需适配", "初筛候选", "装配实播的有向接缝种数"],
          [[BODIES[who], *(atlas_rows[who]["counts"].get(k, 0) for k in
             ("incompatible", "unlisted", "disabled", "adapt", "candidate")), len(atlas_rows[who]["verified"])]
           for who in BODIES])
    sample = next(r for r in atlas_rows["woman"]["pairs"]
                  if r["from"] == "R043/takeoff" and r["to"] == "R061/turn_front")
    lines += [
        f"例如女性灰模 R043 起跳 → R061 向前翻转。直接切片最大关节角差 {sample['raw_deg']:.2f}°。"
        f"对齐原点并用通用姿势过渡后，60 Hz 下接下来 {data['window']} 帧最大单步转角 {sample['degrees']:.2f}°。"
        "初筛逐关节比较 17 个部位，端口文件另存 9 个关键部位的完整姿势和速度。", "",
        "初筛在统一坐标下检查原片连播或六帧过渡。单步转角超过 50°、骨盆速度超过 16 m/s 时标成需适配。"
        "地面接缝还检查低于平面 3 毫米、没有连续近地采样、近地足部水平移动超过 25 毫米。"
        "脚底距平面 16 毫米以内、同脚连续两帧时取踝与前掌中较小的位移。"
        "支撑来自脚底高度推断，没有使用测力数据。空中不假设脚下有平面。", "",
        "初筛没有移动角色碰撞体。实机使用起跳动作的完整轨迹、支撑规则和接触时钟，"
        "允许按剩余腾空时间匹配跳跃姿势，前翻末段提前对齐落地姿势。两种测量结果分别保留。", "",
        "## 两处场地实播", "",
        f"原地跳和站定前翻各有 8 种实际序列，包含各自两种整套基线。"
        f"16 种序列 × 2 套起始预设 × 3 种身体 × 6 种身高（含原身高）× 2 处场地 × 3 种衔接 × 3 档频率，共 "
        f"**{len(trials):,} 次**，记录 {sum(len(r['seams']) for r in trials):,} 条实际相邻接缝。"
        f"其中 {sum(len(r['confirmed']) for r in trials):,} 个与轨迹来源不同的区间，"
        "在实际骨架上确认过上臂或前臂旋转与目标一致，且与底片有可测差异。", "",
        "分别使用公司衔接、即时衔接和按片段播放。逐条对照同场、同身高、同模式、同起跳来源的整套基线。离地采样、最高点、结束水平距离和总采样数均一致。"
        "这里的离地采样取角色首次升高超过 25 毫米的时刻。选择不同的起跳片会改变轨迹。", "",
    ]
    summary = []
    for hz in HZ:
        group = [t for t in trials if t["hz"] == hz]
        edges = [e for t in group for e in t["seams"]]
        summary.append([hz, len(group), len(edges), f"{peak(edges, 'degrees'):.2f}°", f"{peak(group, 'degrees'):.2f}°",
                        f"{peak(group, 'pelvis_mps'):.3f}", f"{min(t['surface_mm'] for t in group):.2f}"])
    table(lines, ["Hz", "次数", "接缝", "换段当帧最大转角", "全程最大单步转角", "骨盆峰值 m/s", "最小间隙 mm"], summary)
    lines += [
        "实机的全程限制按物理步长计算，单步最多 max(50°, 3000°/s ÷ 频率)，"
        "骨盆速度低于 16 m/s，主体地面间隙至少 −3 毫米。单步角度随采样间隔变化，不能直接当成动作流畅度评分。", "",
        "### 16 种实播序列", "",
        "下表以公司全套为起点。编号 0 保持原片，1 换起跳、2 换中段、4 换落地，组合时相加。"
        "7 代表三段都取另一套，物理轨迹跟随新起跳。", "",
    ]
    table(lines, ["动作", "编号", "起跳 → 空中 → 落地", "实播", "独立蒙皮", "最小间隙 mm"],
          [[NAMES[t["action"]], t["mask"], " → ".join(p.split("/")[0] for p in t["parts"]),
            t["runs"], t["meshes"], f"{t['mesh_min_mm']:.2f}"] for t in data["recipes"]])
    landing = [s["land_step_mm"] for s in skins if s["action"] == "jump" and s["land_step_mm"] is not None]
    require(landing, "没有原地跳落地近地顶点样本")
    lines += [
        "原地跳的蹬地与落地窗口取控制器在地面且处于该阶段的连续帧。前翻沿用地形标准，"
        "跳过离地前和触地后各 25 毫秒的换脚区间。每帧测两脚中更靠近地面的一只，避免把摆腿当成承重。"
        "逐一核对采样窗口，间隙上限 24 毫米。", "",
        f"120 Hz 庭院逐顶点复核 {len(skins):,} 段、{sum(s['frames'] for s in skins):,} 帧。"
        f"最低主体间隙 {min(t['minimum'][0] for t in skins):.2f} 毫米，最大单步旋转 {max(t['turn'][0] for t in skins):.2f}°。"
        f"蹬地复核 {sum(s['push_frames'] for s in skins):,} 帧，最大支撑间隙 {peak(skins, 'push_mm'):.2f} 毫米。"
        f"落地复核 {sum(s['land_frames'] for s in skins):,} 帧，最大支撑间隙 {peak(skins, 'land_mm'):.2f} 毫米。"
        "只复核主要身体网格，不含衣物和附属骨骼。", "",
        f"另有 {sum(t['near_cut_mm'] is not None for t in skins)} 段在接缝前后 12 个物理采样内找到了连续两帧均在地面 5 毫米以内的同脚顶点。"
        f"每步先取这些点水平移动的中位数，最大 {peak(skins, 'near_cut_mm'):.2f} 毫米。"
        "这里会采到离地蹬伸和收脚动作。该值提示需要回看的位置，不能单靠它判断滑步，空样本也不能算零。", "",
        f"按相同方法单看原地跳落地窗口，{len(landing)} 段有可比采样，最大单步移动 {max(landing):.2f} 毫米，"
        "检查上限 25 毫米。落脚准备最多提前 125 毫秒，只对齐骨盆和腿。它不改变实际触地时间。", "",
        "前翻包含向前迈步和换脚。下表把蹬地与落地的近地水平移动单列，包含整套原片作为对照。"
        "前翻的极值用于定位需要回看的脚步，不套用原地站稳的水平位移限制。", "",
    ]
    def value(v):
        return "无采样" if v is None else f"{v:.2f}"

    table(lines, ["动作", "序列", "蹬地最大单步 mm", "落地最大单步 mm", "落地可比段数"],
          [[NAMES[t["action"]], " → ".join(p.split("/")[0] for p in t["parts"]),
            value(t["push_step_mm"]), value(t["land_step_mm"]), f"{t['land_samples']} / {t['meshes']}"]
           for t in data["recipes"]])
    def actor(s):
        size = f"{s['cm']} 厘米" if s["cm"] else "原身高"
        return f"{size}{BODIES[s['profile']]}，{MODES[s['mode']]}，{NAMES[s['action']]}编号 {s['mask']}"

    front = [s for s in skins if s["action"] == "frontflip" and s["push_step_mm"] is not None]
    worst = max(front, key=lambda s: (s["push_step_mm"], s["mask"] in (0, 7)))
    no_step = [s for s in skins if s["land_step_mm"] is None]
    lines += [
        f"可以先回看垫步位移最大的一组，{actor(worst)}。蹬地窗口内，连续近地顶点的单步水平移动中位数最高 "
        f"{worst['push_step_mm']:.2f} 毫米。可以在 F4 选对应整套来源，按 P 半速观察前后脚换重。", "",
    ]
    if no_step:
        witness = no_step[0]
        lines += [
            f"有 {len(no_step)} 段缺少可比的连续近地顶点。其中一例使用 {actor(witness)}，"
            f"落地窗口共 {witness['land_frames']} 帧，最大支撑间隙 {witness['land_mm']:.2f} 毫米。"
            "这些帧可以检查离地高度，水平移动项保留为空。", "",
        ]
    lines += [
        "## 地形与接续输入", "",
        f"固定公司衔接，在 {len(field.sites)} 个站位向游戏控制器回放 {len(field.trials):,} 组按键输入，含上坡、下坡、横坡、起伏路、贴墙、"
        "正对墙、内外角及台沿。下表按所选区间是否出现统计。前翻接滚翻和跳接前翻还要单看后续输入的结果。", "",
        f"在 {len(field.spec['open'])} 处开阔地，{field.open_done:,} / {sum(field.open.values()):,} 次播到所选片源并完成。"
        f"合并受限站位后，{field.counts['played']:,} 次播到所选段，{field.counts['fallback']:,} 次回到原片，"
        f"{field.counts['not_started']:,} 次未进入装配，{field.counts['interrupted']:,} 次进入后缺少所选段。"
        "这些数据反映固定站位的覆盖范围，不能作一般地图上的成功率。", "",
    ]
    table(lines, ["操作", "按键", *STATUS.values(), "合计"],
          [[field.spec["commands"][m], dict(field.spec["bindings"])[m], *(field.by_move[m][k] for k in STATUS),
            sum(field.by_move[m].values())] for m in EXERCISES])
    table(lines, ["装配结果", "物理与后续操作结果"],
          [[STATUS[k], "、".join(f"{LABEL[r]} {n:,}" for r, n in field.results[k].most_common()) or "无样本"]
           for k in STATUS])
    lines += [
        "回到原片时，完整动作仍由原控制器决定。未进入装配可能发生在起跳转试抓或直接受阻时。"
        "未播到所选段指有装配计划且未回退，但观察序列缺少所选片段。短翻、受阻和后续按键失败另列。", "",
        "回退记录包括" + "、".join(f"{cause} {n:,} 次" for cause, n in field.reasons.most_common()) + "。", "",
        f"山地在原身高额外复核 {len(hills)} 段、{sum(t['frames'] for t in hills):,} 帧的主要身体顶点。"
        f"最低间隙 {min(t['minimum'][0] for t in hills):.2f} 毫米，最大单步旋转 {max(t['turn'][0] for t in hills):.2f}°。"
        "这些蒙皮样本也列在山地报告中，只计算一次。", "",
    ]
    table(lines, ["站位", *STATUS.values()],
          [[f"{n} · {field.spec['names'][n-1]}", *(field.by_site[n][k] for k in STATUS)] for n in field.sites])
    compare = data["frequency_comparison"]
    d = compare["differences"]
    lines += [
        "## 同一输入在三档物理频率下的表现", "",
        f"按角色、身高、站位、输入和装配编号配对，共 {compare['cases']:,} 组。"
        f"换段状态不同 {d['selection']} 组，实播片段顺序不同 {d['sequence']} 组，"
        f"动作结果不同 {d['result']} 组，后续按键结果不同 {d['follow_up']} 组。"
        "即使片源相同，实际按键时机、水平移动距离也可能不同。", "",
        "每种输入列出水平距离差最大的一组。距离按毫米取整后比较，相同差值只列一个站位。", "",
    ]
    cases = []
    for move, witness in compare["widest"].items():
        n = witness["lane"]
        cm = witness["cm"]
        cases.append([field.spec["commands"][move], witness["mask"], BODIES[witness["body"]],
                      f"{cm} cm" if cm else "原身高", f"{n} · {field.spec['names'][n-1]}",
                      *(f"{x:.3f}" for x in witness["distances_m"]), f"{witness['range_m']:.3f}"])
    table(lines, ["操作", "编号", "角色", "身高", "站位", "30 Hz · m", "60 Hz · m", "120 Hz · m", "极差 m"], cases)
    lines += [
        "在[查询页](子动作查询.html)的地形复测区可以对照同一输入各档的距离。"
        "点「同条件看公司全套」，会打开原版动作的相同身体、身高、频率和站位。可从原版记录反查子动作。"
        "跳接 Q 的后续键按 0.14 秒取最近物理帧，预测增程由当时的位置、速度和支撑面共同决定。", "",
        "## 复测", "",
        "第一条只重放女性灰模 135 厘米在 8 号上坡点的剪式中段。其余命令从头重建并校验本页。", "",
        "```powershell",
        r".\tools\motion.ps1 test-mountain -TerrainSet cells -Body woman -Cm 135 -Rate 60 -Station 8 -Action front -CellMask 2",
        r".\tools\motion.ps1 test",
        "foreach ($hz in 30,60,120) {",
        r"    .\tools\motion.ps1 test-mountain -TerrainSet cells -Rate $hz",
        "}",
        "python tools/cell_report.py", "python tools/cell_report.py --check",
        "```", "",
        "地形循环可以在命令末尾加 `-Resume`，按身体和身高保留完成的批次。详见[续测说明](动作回归指南.md#按身高分批续测)。", "",
        "单测一个频率可用 `.\\tools\\motion.ps1 test-cells -Rate 60`。"
        "完整报告还需要三档装配、地形和 120 Hz 蒙皮结果。"
        "生成器会重新核对源文件、测试脚本、全部有向对、实播顺序、身体和站位，检查不通过时不会写报告。", "",
    ]
    return "\n".join(lines)


if __name__ == "__main__":
    main()
