"""Produce the reproducible mountain matrix from unfiltered Godot runs.

Run after tools/motion.ps1 test-mountain with all, angles and variants
at 30, 60 and 120 Hz. The 120 Hz 'all' command also runs the skin group
and writes its catalogue.
"""
from argparse import ArgumentParser
from collections import Counter, defaultdict
from itertools import product
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HZ = (30, 60, 120)
BODIES = {"dragonkin": "白龙娘", "woman": "女灰模", "man": "男灰模"}
PASS = ("done", "stationary", "short", "braked")
REACH = ("reach", "jump_f")
SIDE = ("left", "right", "sprint_xl", "sprint_x")
AIR = ("air_q", "air_e", "leap_q", "leap_e")
LABEL = {
    "done": "完成", "short": "短翻", "stationary": "原地翻", "stopped": "停步",
    "blocked": "受阻", "no_target": "无目标", "unreachable": "够不到",
    "seek": "转为试抓", "grip": "挂稳", "mount": "登顶", "fall": "接下落",
    "impact": "碰撞收势", "link_missed": "未接入", "braked": "落地收步",
}


def require(test, message):
    if not test:
        raise ValueError(message)


def outcome_detail(r):
    # A two-part input can finish its first clip before the next is refused.
    reason = r["reason"].replace("· 第 ", "· 片源第 ")
    if (r["result"] == "blocked" and r["move"] == "front_roll"
            and r["inverted"] and r["follow_up"] == "blocked"):
        return "前翻已转过，接滚翻时" + (reason or "受阻")
    return reason


def evidence(r):
    """Brief factual explanation for a single replay, shared by both views."""
    text = []
    move, events = r["move"], r["events"]
    if r["pre_run"]:
        text.append(f"触发时 {r['trigger_clip']} · {r['entry_mps']:.2f} m/s")
    request = r.get("request", {})
    if move in ("air_q", "leap_q") and "gain_m" in request:
        text.append(f"接翻时预计前向增程 {request['gain_m']:.3f} m")
    side = request.get("side")
    if side:
        travel = {"extended": "延长腾空", "source": "原片轨迹",
                  "hold_extended": "原地延长腾空", "hold_source": "原地原片轨迹"}
        if "arc" in side:
            text.append(f"{travel[side['arc']]}，从片源第 {side['entry_frame']} 帧切入")
        if side["rejected"]:
            first = side["rejected"][0]
            obstacle = first["reason"].replace("· 第 ", "· 片源第 ")
            text.append(f"首选{travel[first['arc']]}未通过，{obstacle}")
    face = request.get("grip_check", {})
    if face.get("shared_edge"):
        text.append("两墙交线已复核原接触面")
    if move == "front_roll":
        if "follow" in events:
            detail = f"操作第 {events['follow']} 帧按 V"
            for key, label in (("roll", "接入滚翻"), ("blocked", "受阻")):
                if key in events and events[key] >= events["follow"]:
                    detail += f"，第 {events[key]} 帧{label}"
            text.append(detail)
        else:
            text.append("测试期间未发出 V")
    if r.get("release"):
        extra = r["observed_ticks"] - r["command_ticks"]
        if r["result"] == "grip":
            text.append(f"松键后挂稳，共追加观察 {extra} 帧")
        elif r["release"]["airborne"]:
            touch = events["after_release_floor"] - r["command_ticks"] + 1
            text.append(f"松键后第 {touch} 帧触地，共追加观察 {extra} 帧")
        else:
            text.append(f"松键后追加观察 {extra} 帧")
    return text


def validate_observation(r, *, cell_sources=None):
    """Reject partial timing evidence and empty motion outcomes independently of Godot."""
    key = (r["body"], r["cm"], r["station"], r["move"], r["variant"], r["hz"])
    require(r["result"] in LABEL and (r["settled"] or r["result"] == "grip"), f"异常结束 {key}")
    # The exercise label and the options read back from the controller are
    # independent. Turn comparisons deliberately put BOTH takes in free facing.
    expected = {}
    if r["variant"] != "company":
        family, value = r["variant"].split("=", 1)
        if family == "cells":
            require(cell_sources and r.get("mix", {}).get("configured") == cell_sources,
                    f"子动作来源与登记不符 {key}")
        elif r["variant"] != "turn=company":
            expected[family] = value
        if family == "turn":
            expected["direction"] = "free"
    require(r.get("effective") == expected, f"实测搭配与登记不符 {key}")
    if r["pre_run"] and r["runup_ticks"]:
        require(r["trigger_clip"] and r["trigger_clip"] in r["approach"], f"缺少助跑末帧片段 {key}")
    stop, end = r["command_ticks"], r["observed_ticks"]
    require(0 < stop <= end and r["sequence"] and r["sequence"][0][0] == 0, f"缺少动作起点 {key}")
    times = [t for t, _ in r["sequence"]]
    require(times == sorted(set(times)) and times[-1] < end and
            [*dict.fromkeys(c for _, c in r["sequence"])] == r["seen"], f"片段时序不符 {key}")
    require(all(0 <= t < end for t in r["events"].values()), f"事件越界 {key}")
    released = r.get("release")
    require(bool(released) == (end > stop), f"追加观察未记录 {key}")
    if released:
        require(released["ticks"] == stop and end - stop <= 3 * r["hz"], f"松键时刻错误 {key}")
        if released["airborne"] and r["result"] != "grip":
            require(stop <= r["events"].get("after_release_floor", -1) < end and r["settled"],
                    f"松键后没有实际触地 {key}")
    if r["move"] == "front_roll":
        step = r["follow_up"]
        require(step in {"not_sent", "missed", "entered", "blocked"} and
                (step == "not_sent") == ("follow" not in r["events"]), f"V 输入证据冲突 {key}")
        if step in ("entered", "blocked"):
            stages = [e["stage"] for e in r["request"]["roll_link"]]
            frame = r["events"].get("roll" if step == "entered" else "blocked", -1)
            require(stages == ["queued", step] and r["inverted"] and frame >= r["events"]["follow"]
                    and ("landing_roll" in r["seen"]) == (step == "entered"), f"滚翻衔接证据冲突 {key}")
    if r["move"] in SIDE and r["result"] in PASS:
        side = r["request"]["side"]
        require(side["direction"] == (-1 if r["move"] in ("left", "sprint_xl") else 1),
                f"侧翻方向不符 {key}")
        require(side["arc"] in {"extended", "source", "hold_extended", "hold_source"} and
                side["arc"].startswith("hold_") == (r["result"] == "stationary"),
                f"侧翻计划与出口冲突 {key}")


def attempts(counts):
    return sum(counts.values())


def turns(counts):
    return sum(counts[k] for k in PASS)


def share(counts):
    return f"{turns(counts):,} / {attempts(counts):,}"


def notes(counts, omit=("done",)):
    return "、".join(f"{word} {counts[k]:,}" for k, word in LABEL.items()
                    if k not in omit and counts[k]) or "—"


def table(out, columns, rows):
    out.extend(("| " + " | ".join(columns) + " |", "|" + " --- |" * len(columns)))
    for row in rows:
        require(len(row) == len(columns), "表格列数不一致")
        out.append("| " + " | ".join(str(v) for v in row) + " |")
    out.append("")


class Survey:
    def __init__(self, folder):
        self.folder = folder
        meta = json.loads((folder / "mountain.json").read_bytes())
        self.spec = spec = meta["suite"]
        self.version = spec.get("version", {})
        self.suite_id = self.version.get("id")
        require(self.suite_id and len(self.suite_id) == 64, "缺少版本标识，请重跑 120 Hz skin")
        self.names = spec["commands"]
        # The exerciser exports labels and shortcut text from the same rows it executes.
        self.bindings = dict(spec["bindings"])
        require(len(self.bindings) == len(spec["bindings"]) and self.names.keys() == self.bindings.keys()
                and all(self.bindings.values()), "操作按键缺少登记或重复")
        require(spec["results"] == LABEL, "地形结果名称改变，需同步统计范围和完成条件")
        self.moves = [m for m in self.bindings if m not in REACH]
        self.episodes = meta["episodes"]
        self.sites = spec["open"] + spec["confined"] + spec["angles"]
        self.per_cell = len(BODIES) * len(HZ) * len(spec["cm"])
        self.cells = defaultdict(Counter)
        self.by_choice = defaultdict(Counter)
        self.side_choices = Counter()
        self.air_choices = Counter()
        self.trimmed = []
        self.run = Counter()
        self.slower = Counter()
        self.downgraded = Counter()
        self.feet = {}
        self.loading = {}
        self.phase_frames = Counter()
        self.foot_frames = Counter()
        self.rejected = defaultdict(Counter)
        self.total = Counter()
        self.exceptions = {}
        self.slope = defaultdict(list)
        self.by_area = defaultdict(Counter)
        self.checked = Counter()
        self.slot = {profile: i for i, profile in enumerate(product(BODIES, spec["cm"], HZ))}
        self.samples = {}
        self.events = {}
        self.wrists = defaultdict(list)
        self.rim = None

    def capture(self, r):
        # One slot per body/height/rate. Keep missing support distinct from zero.
        key = "/".join((r["variant"], r["move"], str(r["station"])))
        i = self.slot[r["body"], r["cm"], r["hz"]]
        cell = self.samples.setdefault(key, [None] * self.per_cell)
        require(cell[i] is None, f"地形查询样本重复 {key} {i}")
        approach = ""
        if r["pre_run"]:
            approach = "助跑" if r["run_entry"] else "助跑中断"
            if r["run_entry"] and r["jump_from_run"] is False:
                approach = "改原地跳"
        track = r["clip"] or " → ".join(r["seen"])
        event = (r["result"], outcome_detail(r), approach, track, tuple(evidence(r)))
        event_id = self.events.setdefault(event, len(self.events))
        sole = -1
        if r["move"] == "idle" and r["foot_frames"]:
            sole = round(10 * r["standing_mm"])
        elif r["move"] in self.spec["steps"] and r["support_frames"]:
            sole = round(10 * r["support_mm"])

        def phase(k):
            if r["result"] in PASS and r[k + "_ticks"]:
                return round(10 * r[k + "_mm"])
            return -1

        cell[i] = (event_id, round(1000 * r["horizontal_m"]), round(10 * r["slope_deg"]),
                   sole, phase("push"), phase("land"), round(1000 * r.get("brake_trim_m", 0)),
                   round(1000 * r["rise_m"]), round(1000 * r["peak_m"]))

    def load_rim(self):
        # Independent stress test. It does not extend any published matrix cell.
        paths = [(self.folder / f"mountain-rim-{hz}.jsonl", hz) for hz in HZ]
        if not any(p.exists() for p, hz in paths):
            return
        data = {move: [None] * self.per_cell for move in self.names}
        for path, hz in paths:
            require(path.exists(), f"台沿操作缺少 {hz} Hz")
            with path.open(encoding="utf8") as stream:
                for line in stream:
                    r = json.loads(line)
                    require(r.get("suite_id") == self.suite_id and r["hz"] == hz and r["station"] == 32
                            and r["variant"] == "company" and not r["effective"] and "station_seed" not in r
                            and r["runup_ticks"] == (hz // 2 if r["pre_run"] else 0),
                            f"{path.name} 混入不同版本或筛选条件")
                    validate_observation(r)
                    move = r["move"]
                    i = self.slot[r["body"], r["cm"], hz]
                    require(data[move][i] is None, f"台沿操作重复 {move} {i}")
                    data[move][i] = dict(result=r["result"], travel=r["horizontal_m"], rise=r["rise_m"],
                                         reason=outcome_detail(r), info=evidence(r),
                                         extra=r["observed_ticks"] - r["command_ticks"],
                                         clip=r["clip"] or " → ".join(r["seen"]))
        require(all(None not in samples for samples in data.values()), "32 号台沿操作不全")
        self.rim = data

    def frequency_table(self, out):
        # Keep rates as separate samples. Never use a majority vote to hide
        # a different exit, or a mean to conceal one extreme displacement.
        events = list(self.events)
        changes = Counter()
        examples = {}
        maximum = (-1, None)
        groups = 0
        for key, samples in sorted(self.samples.items()):
            variant, move, site = key.split("/")
            for body, cm in product(BODIES, self.spec["cm"]):
                values = [samples[self.slot[body, cm, hz]] for hz in HZ]
                require(all(values), f"缺少频率对照 {key} {body} {cm}")
                labels = [events[cell[0]][0] for cell in values]
                tag = tuple(sorted(set(labels)))
                groups += 1
                travel = [sample[1] for sample in values]
                span = max(travel) - min(travel)
                if len(tag) == 1 and span <= maximum[0]:
                    continue
                subject = BODIES[body] + ("原身高" if not cm else f" {cm} cm")
                choice = "公司全套" if variant == "company" else f"`{variant}`"
                label = f"{site} {self.site(int(site))} · {self.names[move]} · {choice}"
                row = [subject, label] + [f"{LABEL[code]} {d / 1000:.3f}" for code, d in zip(labels, travel)]
                if len(tag) == 1:
                    maximum = (span, row)
                else:
                    changes[tag] += 1
                    examples.setdefault(tag, row)
        require(groups * len(HZ) == sum(self.checked.values()), "跨频率配对不全")
        out.extend(("## 三档频率对照", "",
                    f"固定角色、身高、站位、输入和搭配后共有 {groups:,} 组，"
                    f"其中 {sum(changes.values()):,} 组在不同频率下的结果标签有变化。"
                    "下面每类列一组实测。每格为结果及从发出动作到结束的水平净位移，单位为米。", ""))
        rows = [[f"{count:,}", *examples[pattern]] for pattern, count in changes.most_common()]
        if maximum[1]:
            rows.append(["同结果最大差", *maximum[1]])
        table(out, ["组数", "体型", "站位与搭配", *[f"{hz} Hz" for hz in HZ]], rows)
        out.extend((f"结果相同的组中，三档水平净位移的最大差为 {maximum[0] / 1000:.3f} 米。"
                    "这项比较包含按键时机、助跑和物理步长的共同影响。"
                    "要定位哪一版发生变化，应先在同一频率下对照两次记录。", ""))

    def rim_table(self, out):
        if not self.rim:
            return
        total = len(self.rim) * self.per_cell
        more = sum(item["extra"] > 0 for action in self.rim.values() for item in action)
        out.extend(("## 32 号台沿动作", "",
                    f"在山地按 Shift + ]。公司默认搭配另测 {len(self.rim)} 种输入、{total:,} 次。"
                    f"其中 {more} 次在松键时仍未结束，停止输入后继续观察，直至落稳、挂稳或超时。"
                    "下表单独记录实际出口。接下落表示转入下落后已经恢复。"
                    "前翻接滚翻受阻时，点开[按键实测](山地动作查询.html#rim-actions)可以看 V 是否发出、何时被挡。", ""))
        entries = []
        for move in self.bindings:
            items = self.rim[move]
            results = Counter(item["result"] for item in items)
            entries.append([self.names[move], self.bindings[move], notes(results, ()),
                            str(sum(i["extra"] > 0 for i in items))])
        table(out, ["动作", "按键", f"{self.per_cell} 次的实际结果", "追加观察次数"], entries)

    def ledge(self):
        # Station 32 is a finite shelf, measured from the GLB rather than
        # the continuous height field. Keep this sample count independent.
        path = self.folder / "ledge_skin.json"
        if not path.exists():
            return None
        rows = json.loads(path.read_bytes())
        by_actor = {body: {} for body in BODIES}
        samples = defaultdict(dict)
        for r in rows:
            require(r.get("suite_id") == self.suite_id, "台沿蒙皮与地形目录版本不符")
            key = r["actor"], r["cm"]
            require(r["case"] not in samples[key], f"重复的台沿数据 {key}")
            samples[key][r["case"]] = r
        require(set(samples) == set(product(BODIES, self.spec["cm"])), "台沿身高样本不全")
        for (body, cm), group in samples.items():
            stands = [r for r in group.values() if "edge_mm" in r]
            require(len(group) == 20 and len(stands) == 12 and "stand0" in group and "walk" in group, "台沿片段不全")
            base = group["stand0"]
            item = dict(left=max(r["left_mm"] for r in stands), right=max(r["right_mm"] for r in stands),
                        edge=min(r["edge_mm"] for r in stands), walk=group["walk"]["walk_mm"],
                        station=[base[k] for k in ("left_mm", "right_mm", "edge_mm")],
                        minimum=min(r["minimum_mm"] for r in group.values()),
                        frames=sum(r["frames"] for r in group.values()))
            require(item["minimum"] >= -3 and item["edge"] >= 0 and item["walk"] <= 24
                    and max(item["left"], item["right"]) <= 12, f"台沿接触超限 {body} {cm}")
            by_actor[body][cm] = item
        return {"profiles": by_actor, "cases": len(rows), "frames": sum(r["frames"] for r in rows)}

    def lookup(self):
        def encode(value):
            return json.dumps(value, ensure_ascii=False, allow_nan=False,
                              separators=(",", ":")).replace("<", r"\u003c")

        s = self.spec
        meta = {
            "bodies": BODIES, "profiles": list(self.slot), "cm": s["cm"], "hz": HZ,
            "sites": {str(i): [self.site(i), self.shortcut(i)] for i in self.sites + s["ledges"]},
            "areas": {"base": s["open"] + s["confined"], "angles": s["angles"], "ledges": s["ledges"]},
            "moves": {k: [self.names[k], self.bindings[k]] for k in (*self.moves, *REACH)},
            "options": s["options"], "events": list(self.events), "pass": PASS, "label": LABEL,
            "reach": REACH, "attempts": sum(self.checked.values()), "ledge": self.ledge(),
            "rim": self.rim, "version": self.suite_id[:12],
            "cell_masks": {move: value[2] for move, value in s.get("compositions", {}).items()},
        }
        lines = []
        for key, cell in sorted(self.samples.items()):
            require(None not in cell, f"地形查询样本不全 {key}")
            lines.append(encode(key) + ":" + encode(cell))
        require(len(lines) * self.per_cell == meta["attempts"], "地形查询计数不符")
        template = Path(__file__).with_name("terrain_lookup.html").read_text(encoding="utf8")
        data = '{\n"index":' + encode(meta) + ',\n"cells":{\n' + ",\n".join(lines) + "\n}}"
        require(template.count("<!-- TERRAIN_DATA -->") == 1, "查询模板缺少数据位置")
        return template.replace("<!-- TERRAIN_DATA -->", data)

    def expected(self, group):
        s = self.spec
        if group == "variants":
            for lane in self.sites:
                for value, (_, _, examples) in s["options"].items():
                    for move in examples:
                        yield lane, value, move
        else:
            stations = s["open"] + s["confined"] if group == "all" else s["angles"]
            for lane, move in product(stations, self.names):
                yield lane, "company", move
            if group == "all":
                for lane, move in product(s["ledges"], REACH):
                    yield lane, "company", move

    def load(self, group, hz):
        path = self.folder / f"mountain-{group}-{hz}.jsonl"
        expected = list(self.expected(group))
        require(expected and len(set(expected)) == len(expected), f"{group} 用例为空或重复")
        remaining = {(body, cm, *case) for body, cm, case in product(BODIES, self.spec["cm"], expected)}
        with path.open(encoding="utf8") as stream:
            for index, line in enumerate(stream, 1):
                r = json.loads(line)
                require(r.get("suite_id") == self.suite_id, f"{path.name} 第 {index} 行与地形目录版本不符")
                uid = r["body"], r["cm"], r["station"], r["variant"], r["move"]
                require(uid in remaining and r["hz"] == hz, f"{path.name} 第 {index} 行重复或未登记 {uid}")
                remaining.remove(uid)
                validate_observation(r)
                require(r["land"] == self.site(r["station"]) and r["title"] == self.names[r["move"]],
                        f"旧站点或标题 {uid}")
                require(r["open"] == (r["station"] in self.spec["open"]), f"场地分类错位 {uid}")
                self.record(group, r)
        if remaining:
            raise ValueError(f"{path.name} 缺 {len(remaining)} 条，例如 {min(remaining)}")

    def record(self, group, r):
        lane, key, result = r["station"], r["move"], r["result"]
        require("station_seed" not in r, f"附近复测不属于固定站位 {r}")
        expected_lead = r["hz"] // 2 if r["pre_run"] else 0
        require(r["runup_ticks"] == expected_lead, f"全量表混入了其他助跑时长 {r}")
        if key in SIDE + AIR:
            valid = result == "done" or (key in SIDE and result in ("short", "stationary"))
            require(valid and r["inverted"] and r["settled"], f"固定站位翻转未完成 {r}")
            if group == "variants":
                counts = self.side_choices if key in SIDE else self.air_choices
                counts[result] += 1
        self.checked[group] += 1
        self.capture(r)
        require(r["min_mm"] is None or r["min_mm"] >= -3, f"脚底穿入地面 {r}")
        if result in PASS:
            for phase in ("push", "land"):
                ticks, gap = r[phase + "_ticks"], r[phase + "_mm"]
                if not ticks:
                    continue
                item = phase, group == "variants"
                require(math.isfinite(gap) and gap >= 0, f"落脚采样异常 {r}")
                require(gap <= 24, f"支撑脚离地 {r}")
                self.phase_frames[item] += ticks
                if item not in self.loading or gap > self.loading[item][0]:
                    self.loading[item] = gap, r
        if group == "variants":
            if r["variant"] == "back=local" and r["clip"] in ("backflip", "run_backflip"):
                require(0 < r["wrist_deg"] <= max(50, 3000 / r["hz"]), f"后翻切入手腕读数异常 {r}")
                self.wrists[r["hz"]].append(r)
            if r["open"]:
                require(result in PASS, f"开阔地备选动作没有完成 {r}")
            if r["brake_trim_m"] > 0:
                self.trimmed.append(r)
            self.by_choice[r["variant"], r["open"]][result] += 1
            return
        case = lane, key
        self.cells[case][result] += 1
        if key in REACH:
            return
        self.total[result] += 1
        self.by_area[lane][result] += 1
        if result not in PASS:
            self.exceptions.setdefault((lane, result), r)
            if result == "blocked":
                self.rejected[key][outcome_detail(r).split(" · ")[0] or "未起动"] += 1
        if r["pre_run"]:
            self.run[lane] += 1
            if not r["run_entry"]:
                self.slower[lane] += 1
            elif r["jump_from_run"] is False:
                self.downgraded[lane] += 1
        if key == "idle":
            self.slope[lane].append(r["slope_deg"])
        elif key not in self.spec["steps"]:
            return
        mm = r["standing_mm"] if key == "idle" else r["support_mm"]
        frames = r["foot_frames"] if key == "idle" else r["support_frames"]
        if not frames:
            require(not r["open"], f"无落脚检查 {lane} {key}")
            return
        require(math.isfinite(mm) and 0 <= mm <= (15 if key == "idle" else 24), f"浮空 {r}")
        self.foot_frames[key] += frames
        if key not in self.feet or self.feet[key][0] < mm:
            self.feet[key] = mm, r

    def site(self, lane):
        return self.spec["names"][lane - 1]

    def shortcut(self, lane):
        return self.spec["keys"][str(lane)].replace("BracketLeft", "[").replace("BracketRight", "]")

    @staticmethod
    def subject(row):
        return BODIES[row["body"]] + ("原身高" if not row["cm"] else f" {row['cm']} cm") + f" · {row['hz']} Hz"

    def skin(self):
        items = json.loads((self.folder / "mountain_skin.json").read_bytes())
        require(all(i.get("suite_id") == self.suite_id for i in items), "山地蒙皮与地形目录版本不符")
        expected = set(product(BODIES, self.episodes))
        require({ep.split("_", 3)[-1] for ep in self.episodes} == set(self.names), "有操作未做蒙皮复核")
        require(len(items) == len(expected) and {(i["actor"], i["episode"]) for i in items} == expected,
                "蒙皮检查与预期片段不符")
        minimum = min(i["minimum"][0] for i in items)
        turn = max(i["turn"][0] for i in items)
        require(minimum >= -3 and turn <= 50, "蒙皮复核有越限")
        phases = {}
        for name in ("standing", "support", "push", "land"):
            samples = [i for i in items if name + "_mm" in i]
            require({i["actor"] for i in samples} == set(BODIES), f"{name} 缺少身体样本")
            require(all(0 < i[name + "_frames"] <= i["frames"] and math.isfinite(i[name + "_mm"])
                        for i in samples), f"{name} 采样异常")
            gap = max(i[name + "_mm"] for i in samples)
            require(gap <= (15 if name == "standing" else 24), f"蒙皮复核 {name} 离地 {gap} mm")
            phases[name] = (sum(i[name + "_frames"] for i in samples), gap)
        return len(items), sum(i["frames"] for i in items), minimum, turn, phases

    def document(self):
        s = self.spec
        lengths = [len(s[k]) for k in ("open", "confined", "angles", "ledges")]
        cases, frames, minimum, turn, phases = self.skin()
        nearby = sum(ep.startswith("near") for ep in self.episodes) * len(BODIES)
        mixed = sum(ep.startswith("mix") for ep in self.episodes) * len(BODIES)
        n = self.per_cell
        q = self.checked
        full = q["all"] + q["angles"]
        open_count = sum((self.by_area[lane] for lane in s["open"]), Counter())
        require(turns(open_count) == attempts(open_count), "开阔地未完成的动作需要复查")
        other = self.total - open_count
        by_side = sum((self.cells[lane, key] for lane in self.sites for key in SIDE), Counter())
        chains = sum((self.cells[lane, key] for lane in self.sites for key in AIR), Counter())
        out = [
            "# 山地、墙边和转角实测", "",
            "[按角色和动作筛选](山地动作查询.html)　[打开训练场](../山地训练场.cmd)　[试玩路线](明早试玩.md)　[运动框架](运动框架.md)　[操作登记表](../tests/terrain_actions.gd)", "",
            f"Godot {self.version['engine']} · {self.version['space']} · 测试版本 `{self.suite_id[:12]}`。", "",
            f"公司默认搭配共 **{full:,} 次**，另有 **{q['variants']:,} 次** 备选搭配。"
            f"每种站位与输入组合都测 {n} 次，覆盖白龙娘、女灰模、男灰模，原身高与 "
            + "、".join(str(cm) for cm in s["cm"] if cm) + " 厘米，30、60、120 Hz。", "",
            f"- {lengths[0]} 处开阔地的 {len(self.moves)} 种非抓取操作完成 {share(open_count)}。"
            f"其中有 {open_count['short']:,} 次短翻。",
            f"- {lengths[1] + lengths[2]} 处墙边及拐角完成 {share(other)}。"
            f"其中 {other['stationary']:,} 次改为原地翻，{other['short']:,} 次改为短翻。"
            f"其余按实际响应分开计数。",
            f"- X 左右侧翻和冲刺侧翻完成 {share(by_side)}，其中正常横移 {by_side['done']:,} 次，"
            f"短翻 {by_side['short']:,} 次，原地翻 {by_side['stationary']:,} 次。"
            f"跳接前后翻完成 {share(chains)}。",
            f"- F4 备选搭配中，侧翻完成 {share(self.side_choices)}，"
            f"跳接翻完成 {share(self.air_choices)}。这两组都要求头部翻过骨盆且动作正常结束。",
            "- 折返备选 turn=local 同时启用了自由朝向。比较两种折返时可加 `-TerrainSet variants -Setting turn`，让两组都用自由朝向。",
            "- 另测 F 和跳接 F。矮台、高沿有可用目标。空地和过高的墙保留为对照。",
            f"- [子动作装配](子动作实测.md)另表统计。下方蒙皮复核含 {mixed} 条装配路线，未重复计入上面的操作次数。", "",
            "**怎么看数字**　每格是按这组输入做完动作的次数。侧翻缩短或回到原点也算完成。"
            "冲刺输入先持续半秒。撞墙后已经停住的试次，按实际做出的动作统计，单列在助跑栏。"
            "这里的次数只适用于固定站位，不能换算成任意地图的成功概率。", "",
            "## 哪些操作会受限制", "",
        ]
        cols = ["操作", "按键", "开阔完成", "墙角完成", "墙角完成方式与限制"]
        rows = []
        for key in self.moves:
            field = sum((self.cells[lane, key] for lane in s["open"]), Counter())
            limited = sum((self.cells[lane, key] for lane in s["confined"] + s["angles"]), Counter())
            rows.append([self.names[key], self.bindings[key], share(field), share(limited), notes(limited)])
        table(out, cols, rows)
        if self.rejected:
            out.extend(("### 哪些输入会受阻", "",
                        "统计某一段动作未能起动的原因。前翻已经转过、接滚翻时才受阻的样本会特别标注。", ""))
            table(out, ["操作", "次数", "控制器的首个判断"],
                  [[self.names[k], attempts(v), "、".join(f"{why} {n}" for why, n in v.most_common())]
                   for k, v in self.rejected.items()])
        out.extend((
            "停步表示移动被墙截住或没有走够 20 厘米。受阻表示第一段或后续动作没能起动。碰撞收势表示动作中碰到实体。"
            "落地收步表示翻转已经完成，脚下有支撑，余下位移被墙截住，仍播放落地动作。"
            "试抓表示改为向墙起跳，未挂稳。接下落表示离开原动作进入物理下落。未接入表示第二段没有生效。", "",
            "## 不同站位的侧翻与连招", "",
            f"左右侧翻含普通和冲刺输入，共 {4*n} 次。跳接翻含空格后接 Q 或 E 以及跑跳接翻，共 {4*n} 次。"
            "首列同时给出游戏快捷键。按 0 在同一站位重试。", "",
        ))
        by_lane = []
        for lane in self.sites:
            xs = sum((self.cells[lane, k] for k in SIDE), Counter())
            air = sum((self.cells[lane, k] for k in AIR), Counter())
            by_lane.append([f"{self.shortcut(lane)} {self.site(lane)}", f"{max(self.slope[lane]):.1f}°",
                            share(xs), xs["stationary"], share(air), self.slower[lane], self.downgraded[lane]])
        table(out, ["站位", "起点坡度", "侧翻完成", "其中原地", "跳接翻完成", "助跑中断", "跑起后改原地跳"], by_lane)
        out.extend((
            f"起点坡度取站稳后胶囊下方三角形的最大读数。{sum(self.run.values()):,} 次带助跑的输入中，"
            f"{sum(self.slower.values()):,} 次按动作键前速度已不足，"
            f"另有 {sum(self.downgraded.values()):,} 次虽在跑，起跳空间迫使角色使用原地跳。", "",
            "## 脚底和蒙皮", "",
            f"120 Hz 独立复核 **{cases:,} 段、{frames:,} 帧**。用实际骨骼矩阵和顶点权重还原原身高主身体，"
            f"对照碰撞三角形和障碍物。最小间隙 {minimum:.2f} 毫米，最大相邻帧关节旋转 {turn:.2f}°。"
            f"独立样本覆盖 {len(self.names)} 种输入，其中含未能起动的实测。另抽查公司剪式前翻、本地后翻、跑酷 144 侧翻和自动选片。"
            f"其中 {nearby:,} 段在偏离原起点、朝向也变化的墙边和内角复测。"
            "服饰、角、翼和其他次要部件不参与本次检测。", "",
            "站稳后取左右脚间隙中较大的值。迈步、半蹲、起跳和落地支撑阶段取较小的值，"
            "容许摆动脚抬起。先逐帧算间隙，再取最坏一帧。"
            "跑步腾空、空翻腾空和匍匐不按站姿判断。", "",
            "单翻用片段的离地和触地标记，两端各留 25 毫秒给脚尖离地和首次接触。"
            "助跑可能正好在换步，只查落地。连翻和跳接空翻不套用单次起落标记。"
            "装配样本中的原地跳和跳接前翻另取控制器确认着地的蹬地和缓冲帧，纳入下方独立网格统计。", "",
        ))
        ledge = self.ledge()
        if ledge:
            profiles = [r for by_height in ledge["profiles"].values() for r in by_height.values()]
            out.extend((
                f"**台沿另测**　Shift + ] 到 32 号。120 Hz 下另测 {ledge['cases']} 段、{ledge['frames']:,} 帧，"
                f"含全部身高。站稳后两脚最大间隙 {max(max(r['left'], r['right']) for r in profiles):.2f} 毫米，"
                f"沿边走支撑脚最大间隙 {max(r['walk'] for r in profiles):.2f} 毫米。"
                "这些读数使用台面边界以内的足部顶点，单独计数。"
                "在[查询表](山地动作查询.html#rim)打开「台沿落脚」可对照各身高。"
                "其他频率、窄台与转身下落见[身高实测](身高实测.md#站在台沿)。", "",
            ))
        labels = dict(standing="站立双脚", support="步行与半蹲", push="蹬地支撑", land="落地支撑")
        table(out, ["独立网格复核", "采样帧", "最大间隙 mm", "上限 mm"],
              [[labels[k], f"{count:,}", f"{gap:.2f}", 15 if k == "standing" else 24]
               for k, (count, gap) in phases.items()])
        out.extend(("下表是公司默认搭配的控制器脚底采样，含五档身高和原身高。"
                    "站立和步行略过切入后的前约 0.2 秒。移动时要求角色有支撑且速度超过 0.15 米每秒。", ""))
        feet = []
        for k in ["idle", *s["steps"]]:
            mm, r = self.feet[k]
            feet.append([self.names[k], f"{self.foot_frames[k]:,}", f"{mm:.1f}",
                         self.site(r["station"]), self.subject(r)])
        for phase in ("push", "land"):
            k = phase, False
            mm, r = self.loading[k]
            feet.append([labels[phase], f"{self.phase_frames[k]:,}", f"{mm:.1f}",
                         self.site(r["station"]) + " · " + r["title"], self.subject(r)])
        table(out, ["动作", "采样帧", "最大间隙 mm", "站位", "样本"], feet)
        self.frequency_table(out)
        self.rim_table(out)
        out.extend(("## 抓取", "",
                    "挂稳、登顶分别统计。空地前方没有目标、墙顶太高与抓取中断分开记录。", ""))
        hands = []
        for lane in self.sites + s["ledges"]:
            hands.append([f"{self.shortcut(lane)} {self.site(lane)}",
                          *(notes(self.cells[lane, key], ()) for key in REACH)])
        table(out, ["站位", "F", "空格后按住 F"], hands)
        out.extend(("## 每个动作在每个站位的结果", "",
                    f"✓ 表示 {n} 次均完成。数字是完成次数，包含短翻和原地翻。每格的结果对应上面的按键表。", ""))
        stages = [("开阔地", s["open"]), ("墙边及拐角", s["confined"]),
                  ("左墙、斜向与背向", s["angles"][:7]), ("近距离", s["angles"][7:])]
        for title, lanes in stages:
            out.extend((f"### {title}", ""))
            def mark(lane, key):
                c = self.cells[lane, key]
                require(attempts(c) == n, f"样本不全 {lane} {key}")
                return "✓" if turns(c) == n else str(turns(c))
            table(out, ["操作"] + [self.site(i) for i in lanes],
                  [[self.names[k]] + [mark(i, k) for i in lanes] for k in self.moves])
        out.extend(("## F4 备选搭配", "",
                    "每次先恢复公司全套，再切换对应选项。折返备选还需启用自由朝向。"
                    f"每个替换项对应的输入都测同样的 {len(self.sites)} 处。没有穷举所有选项的交叉组合。", ""))
        variants = []
        for value, (group, title, examples) in s["options"].items():
            free, corner = self.by_choice[value, True], self.by_choice[value, False]
            variants.append([group + " · " + title, "、".join(self.names[k] for k in examples),
                             share(free), share(corner), notes(free + corner)])
        table(out, ["替换项", "操作", "开阔完成", "受限完成", "动作变化与限制"], variants)
        if self.trimmed:
            worst = max(self.trimmed, key=lambda row: row["brake_trim_m"])
            out.extend((
                f"本地冲刺后翻有 {len(self.trimmed):,} 次需要先缩短向前的刹步，"
                f"其中 {sum(row['result'] in PASS for row in self.trimmed):,} 次完成。"
                f"最大缩短量 {worst['brake_trim_m']:.3f} 米，发生在 {self.site(worst['station'])}，{self.subject(worst)}。"
                "按 K 看 `brake_trim_m`。", ""))
        out.extend(("在 F4 选择后空翻的「动捕」后，冲刺遇墙可能先失去速度，再从摆臂切入原地后翻。"
                    "从按 E 前一帧开始，检查进入这两个后翻片段后前 0.24 秒的双手方向。"
                    "下表列出世界空间中任一手腕相邻两帧的最大转角。", ""))
        wrists = []
        for hz in HZ:
            rows = self.wrists[hz]
            require({r["body"] for r in rows} == set(BODIES), f"{hz} Hz 缺少后翻切入样本")
            largest = max(rows, key=lambda r: r["wrist_deg"])
            wrists.append([hz, f"{len(rows):,}", f"{largest['wrist_deg']:.2f}°",
                           self.site(largest["station"]) + " · " + largest["title"], self.subject(largest)])
        table(out, ["物理频率 Hz", "实际切入", "最大单帧转角", "站位", "样本"], wrists)
        out.extend(("备选搭配中有单翻起落标记的片段也保留极值，便于与默认动作对照。", ""))
        loads = []
        for phase in ("push", "land"):
            k = phase, True
            if k in self.loading:
                mm, r = self.loading[k]
                option = s["options"][r["variant"]]
                loads.append([labels[phase], f"{self.phase_frames[k]:,}", f"{mm:.1f}", option[1],
                              self.site(r["station"]) + " · " + r["title"], self.subject(r)])
        table(out, ["备选搭配", "采样帧", "最大间隙 mm", "选项", "站位", "样本"], loads)
        out.extend(("## 可复现的受限样本", "",
                    "每个站位、每类结果各取第一条记录。下表站号可直接填入复测命令。"
                    "若没有具体碰撞原因，优先检查所在方向的墙面、助跑距离和台沿。", ""))
        issues = []
        for (lane, result), r in sorted(self.exceptions.items()):
            issues.append([f"{lane} {self.site(lane)}", self.subject(r), r["move"], LABEL[result],
                           outcome_detail(r).replace("|", " / ") or "—"])
        table(out, ["站号", "身体与频率", "Action", "实际结果", "记录"], issues)
        out.extend((
            "## 重跑", "",
            "在仓库根目录运行。前三条依次试右侧翻、斜对山地内角和偏移后的跳接后翻。接着在同一外角提前 0.1 秒和按默认时机后翻。最后两条比较贴紧和斜向右墙的冲刺右翻。后面的循环会重做三组主表及 32 号台沿，包含 120 Hz 的独立蒙皮检查。", "",
            "```powershell",
            r".\tools\motion.ps1 test-mountain -Body woman -Cm 135 -Rate 60 -Action right",
            r".\tools\motion.ps1 test-mountain -Body man -Cm 180 -Rate 60 -Station 21 -Action sprint_xl",
            r".\tools\motion.ps1 test-mountain -Body woman -Cm 180 -Rate 60 -Station 28 -Seed 87231 -Action air_e",
            r".\tools\motion.ps1 test-mountain -TerrainSet variants -Body dragonkin -Cm 135 -Rate 60 -Station 24 -Action sprint_e -RunUpMs 400",
            r".\tools\motion.ps1 test-mountain -TerrainSet variants -Body dragonkin -Cm 135 -Rate 60 -Station 24 -Action sprint_e",
            r".\tools\motion.ps1 test-mountain -TerrainSet variants -Body man -Cm 0 -Rate 120 -Station 25 -Action sprint_x",
            r".\tools\motion.ps1 test-mountain -TerrainSet variants -Body man -Cm 180 -Rate 120 -Station 31 -Action sprint_x",
            "foreach ($hz in 30,60,120) {",
            "    foreach ($group in 'all','angles','variants','rim') {",
            r"        .\tools\motion.ps1 test-mountain -TerrainSet $group -Rate $hz",
            "    }",
            "}",
            "python tools/terrain_report.py --require-rim",
            "python tools/terrain_report.py --require-rim --check",
            "```", "",
            "生成的[离线查询表](山地动作查询.html)可以直接在本机打开。点击结果格选择身体、身高与频率，"
            "可复制复测命令。选 F4 单项时，同一格也会显示公司全套的对照。"
            "在公司全套的前翻、原地跳、前翻接滚翻和跳接前翻样本中，可打开[同条件子动作记录](子动作查询.html)。", "",
            "用 `-Seed` 在原起点附近复测。相同种子能复现位置和角度。"
            "例如 87231 让角色斜背向山地 L 形角，测试起跳时能否同时识别两面墙。"
            "偏移样本另存，不混进固定站位的完成次数。", "",
            "每次尝试的位移、入场速度、片段、结束状态、脚底间隙和阻挡原因在本机 "
            "`build/validation/mountain-组名-频率.jsonl`。指定筛选条件时写入 replay，不覆盖全量结果。", "",
        ))
        return "\n".join(line.rstrip() for line in out)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "build/validation")
    parser.add_argument("--target", type=Path, default=ROOT / "docs/山地实测.md")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--require-rim", action="store_true", help="要求包含 32 号台沿的三档完整输入")
    options = parser.parse_args()
    report = Survey(options.data)
    report.load_rim()
    if options.require_rim:
        require(report.rim and report.ledge(), "缺少完整台沿输入或蒙皮数据")
    for group in ("all", "angles", "variants"):
        for hz in HZ:
            report.load(group, hz)
    outputs = ((options.target, report.document()),
               (options.target.with_name("山地动作查询.html"), report.lookup()))
    for path, content in outputs:
        if options.check:
            require(path.read_text(encoding="utf8") == content, f"{path.name} 需要更新")
        else:
            path.write_text(content, encoding="utf8", newline="\n")
    print("TERRAIN_REPORT_OK", dict(report.checked), options.target.name)


if __name__ == "__main__":
    main()
