"""Independent checks for segmented motion evidence. No Godot import cache is needed."""
from collections import Counter
from hashlib import sha256
from itertools import product
import json
import math
import re

from terrain_report import BODIES, HZ, PASS, ROOT, require, validate_observation

SIZES = (0, 120, 135, 150, 165, 180)
COURSES = ("office", "local")
MODES = {"company": "公司衔接", "instant": "即时衔接", "direct": "按片段播放"}
PHASES = {"frontflip": ("takeoff", "turn_front", "land"), "jump": ("takeoff", "flight", "land")}
SOURCES = {
    "frontflip": (("R043", "R043", "R043"), ("R061", "R061", "R061")),
    "jump": (("R017", "R018", "R019"), ("A050", "A051", "A052")),
}
POINTS = {"pelvis", "spine_03", "head", "hand_l", "hand_r", "foot_l", "foot_r", "ball_l", "ball_r"}
EXERCISES = {
    "front": ["frontflip", "scissor", list(range(1, 8))],
    "jump": ["jump", "local", list(range(1, 8))],
    "front_roll": ["frontflip", "scissor", [2]],
    "air_q": ["jump", "local", [4]],
}


def read(path):
    return json.loads(path.read_bytes())


def lines(path):
    with path.open(encoding="utf8") as stream:
        for line in stream:
            require(line.endswith("\n"), f"{path} 有未写完的记录")
            yield json.loads(line)


def unique_keys(rows, wanted, identity, what):
    """Fail closed on missing, duplicated or unexpected trials, even if counts agree."""
    remaining = set(wanted)
    for r in rows:
        key = tuple(r[k] for k in identity)
        require(key in remaining, f"{what} 多出或重复 {key}")
        remaining.remove(key)
        yield r
    require(not remaining, f"{what} 缺少 {len(remaining)} 项，例如 {next(iter(remaining), None)}")


def suite_stamp(version, root=ROOT):
    """Recompute the exact engine and source fingerprints emitted by the probes."""
    def list_in(filename, name):
        script = (root / "tests" / filename).read_text(encoding="utf8")
        match = re.search(r"const\s+" + name + r"\s*:=\s*\[(.+?)\]", script, re.S)
        require(match, f"未找到版本清单 {filename}")
        return json.loads("[" + match.group(1) + "]")

    def digest(path):
        return sha256(path.read_bytes()).hexdigest()

    engine = {k: version[k] for k in ("engine", "revision", "space")}
    parts = [json.dumps(engine, ensure_ascii=False, sort_keys=True, separators=(",", ":"))]
    paths = ["../tests/" + name for name in list_in("terrain_version.gd", "INPUTS")]
    game = root / "godot"
    for leaf in game.rglob("*"):
        if leaf.suffix in {".gd", ".godot", ".tscn", ".tres", ".json", ".res", ".glb"} and leaf.is_file():
            item = leaf.relative_to(game)
            if not any(tag.startswith(".") for tag in item.parts[:-1]):
                paths.append(item.as_posix())
    parts.extend(f"res://{path}={digest(game / path)}" for path in sorted(paths))
    suite = sha256("\n".join(parts).encode()).hexdigest()
    probes = [digest(root / "tests" / k) for k in list_in("cell_stamp.gd", "PROBES")]
    return {"suite": suite, "measure": sha256("|".join([suite] + probes).encode()).hexdigest()}


def finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def validate_ports(part, ports):
    for edge, key in (("entry", "in"), ("exit", "out")):
        p = ports[edge]
        g = p["sole_m"]
        require(len(g) == 2 and all(map(finite, g)) and finite(p["yaw_deg"]), part["id"])
        mode = part[key]["state"]
        hint = ("air" if mode == "air" else "both" if abs(g[0] - g[1]) < .024
                else "left" if g[0] < g[1] else "right")
        require(p["state"] == mode and p["support_hint"] == hint, f"{part['id']} 接触标记错位")
        require(p["pose"].keys() == POINTS, f"{part['id']} 端点关节缺失")
        for name, bone in p["pose"].items():
            for field, n in (("q", 4), ("p", 3), ("v", 3), ("omega", 3)):
                require(len(bone[field]) == n and all(map(finite, bone[field])), f"{part['id']} {name}/{field}")
            require(abs(math.hypot(*bone["q"]) - 1) < .0001, f"{part['id']} {name} 旋转失效")


def validate_part_specs(parts, rules, catalog):
    seen = set()
    for action, rule in rules["actions"].items():
        for take in rule["takes"]:
            roles = rule["chain"]
            for i, clip in enumerate(take):
                asset = catalog[clip]
                segmented = len(take) != len(roles)
                cuts = [0]
                if segmented:
                    cuts += [t for name, t in asset["markers"] if name in ("离地", "触地")]
                cuts.append(asset["frames"])
                stages = roles if segmented else [roles[i]]
                require(len(cuts) == len(stages) + 1 and cuts == sorted(set(cuts)), clip)
                for stage, a, b in zip(stages, cuts, cuts[1:]):
                    unit = rules["cells"][stage]
                    uid = asset["code"] + "/" + stage
                    expected = dict(id=uid, code=asset["code"], clip=clip, cell=stage, action=action,
                                    first=a, limit=b, title=asset["title"], source=asset["source"],
                                    rate=asset.get("play_rate", 1), loop=asset["loop"], note=asset.get("note", ""),
                                    enable=unit["enable"], uses=unit["uses"],
                                    **rules["composition"]["interfaces"][stage])
                    expected["in"] = {"state": unit["input"], "frame": a}
                    expected["out"] = {"state": unit["output"], "frame": b - 1}
                    require(uid not in seen and parts.get(uid) == expected, f"来源区间不符 {uid}")
                    seen.add(uid)
    require(seen == parts.keys(), "目录夹杂了未登记的区间")


def validate_pair(row, parts, abut, frames):
    a, b = parts[row["from"]], parts[row["to"]]
    label = a["id"] + " → " + b["id"]
    output = a["out"]["state"]
    if output != b["in"]["state"]:
        expected = "incompatible"
    elif b["cell"] not in abut.get(a["cell"], []):
        expected = "unlisted"
    elif any(not p["enable"] or not p["uses"].get(p["action"]) for p in [a, b]):
        expected = "disabled"
    else:
        expected = "adapt" if row["flags"] else "candidate"
    require(row["result"] == expected, f"接续关系不符 {label}")
    if expected not in ("candidate", "adapt"):
        require(set(row) == {"result", "from", "to"}, f"被拒项不能有测量值 {label}")
        return
    adjacent = a["clip"] == b["clip"] and a["limit"] == b["first"]
    require(row["mode"] == ("continuous" if adjacent else "bridge"), label)
    require(frames == row["intervals"] <= b["limit"] - b["first"], label)
    for k in ("degrees", "raw_deg", "raw_limb_mm", "raw_pelvis_mm", "pelvis_mps", "delta_mps"):
        require(finite(row[k]) and row[k] >= 0, f"{label} 缺少 {k}")
    ground = output == "ground"
    n = row["contact_pairs"]
    require(type(n) is int and 0 <= n <= 2 * frames and (ground or n == 0), label)
    require(finite(row["surface_mm"]) if ground else row["surface_mm"] is None, label)
    require(finite(row["slide_mm"]) and row["slide_mm"] >= 0 if n else row["slide_mm"] is None, label)
    # Godot rounds the stored values after its strict comparison. At a
    # rounded threshold either outcome is possible, never away from it.
    flags = set(row["flags"])
    limits = {"角度": row["degrees"] - 50, "骨盆速度": row["pelvis_mps"] - 16}
    if ground:
        limits["低于支撑平面"] = -3 - row["surface_mm"]
        limits["未测到连续承重"] = 1 if not n else -1
        if n:
            limits["支撑脚偏移"] = row["slide_mm"] - 25
    require(flags.issubset(limits) and len(flags) == len(row["flags"]) and
            all((v >= 0 if k in flags else v <= 0) for k, v in limits.items()), f"超限原因不符 {label}")


def atlas(folder, version):
    result = read(folder / "cell_ports.json")
    rules = read(ROOT / "godot/library/std_cells.json")
    catalog = read(ROOT / "godot/library/motions/humanoid.json")
    require(result["schema"] == 1 and result["hz"] == 60 and result["window"] == 6, "版本或采样频率有误")
    require(result["stamp"] == suite_stamp(version) and result["stamp"]["suite"] == version["id"],
            "测试版本与当前项目不一致，需重跑 test 和地形矩阵")
    parts = result["parts"]
    validate_part_specs(parts, rules, catalog)
    require(result["rigs"].keys() == BODIES.keys(), "身体数量不符")
    for who, rig in result["rigs"].items():
        require(rig["ports"].keys() == parts.keys(), f"{who} 端口缺项")
        for uid, part in parts.items():
            validate_ports(part, rig["ports"][uid])
        for row in unique_keys(rig["pairs"], product(parts, parts), ("from", "to"), who):
            validate_pair(row, parts, rules["abut"], result["window"])
        require(Counter(r["result"] for r in rig["pairs"]) == rig["counts"], f"{who} 初筛总数不符")
    return result, rules


def sequence(action, mask):
    return [SOURCES[action][(mask >> i) & 1][i] + "/" + role
            for i, role in enumerate(PHASES[action])]


def selected(row):
    """Normalize a mask relative to the current preset to the company baseline."""
    return row["mask"] ^ (7 if row["owner"] else 0)


def verify_play(row, stamp, hz):
    action = row["action"]
    mask = selected(row)
    wanted = sequence(action, mask)
    changed = [uid for i, uid in enumerate(wanted) if ((mask >> i) ^ mask) & 1]
    key = action, row["profile"], row["cm"], hz, row["site"], row["mode"], mask
    require(row["stamp"] == stamp and row["hz"] == hz and not row["fallback"], f"非当次实播 {key}")
    require(row["actual"] == wanted and row["parts"] == (wanted if row["mask"] else []), f"实际来源错位 {key}")
    require(row["substituted"] == changed and sorted(row["confirmed"]) == sorted(changed),
            f"缺少关节替换证据 {key}")
    require(row["weights"] == (dict.fromkeys(wanted, 1) if changed else {}), f"没有采到替换姿势 {key}")
    weight = row["arrival_weight"]
    require(finite(weight) and 0 <= weight <= 1 and (weight > 0) == (action == "jump" and bool(changed)),
            f"触地准备缺失或作用在其他动作上 {key}")
    require(row["recovered"] and 0 <= row["first_air"] < row["intervals"] and row["peak_m"] > .025
            and row["inverted"] == (action == "frontflip"), f"起跳或结束缺失 {key}")
    require(0 <= row["degrees"] <= max(50, 3000 / hz) and 0 <= row["pelvis_mps"] <= 16
            and row["surface_mm"] >= -3 and row["delta_mps"] >= 0, f"运动指标异常 {key}")
    require((finite(row["slide_mm"]) and row["slide_mm"] >= 0) if row["contact_pairs"] else row["slide_mm"] is None,
            f"脚部接触证据不符 {key}")
    require(len(row["seams"]) == 2, f"缺少切换帧 {key}")
    windows = row["loaded"]
    require(windows.keys() == row["gap_mm"].keys() == {"push", "land"}, f"缺少支撑窗口 {key}")
    for phase, ids in windows.items():
        require(ids and ids == sorted(set(ids)) and ids == list(range(ids[0], ids[-1] + 1))
                and 0 <= ids[0] <= ids[-1] < row["intervals"] and 0 <= row["gap_mm"][phase] <= 24,
                f"脚底支撑不连续 {key} {phase}")
    require(windows["push"][-1] < windows["land"][0], f"蹬地与落地顺序错误 {key}")
    spans = row["spans"]
    require(len(spans) == 3 and all(0 <= start <= end < row["intervals"] for start, end in spans),
            f"来源采样区间不符 {key}")
    prior = -1
    for j, seam in enumerate(row["seams"]):
        require(spans[j][1] + 1 == seam["frame"] == spans[j + 1][0], f"接缝前后不是连续实播帧 {key}")
        require([seam["from"], seam["to"]] == wanted[j:j + 2] and prior < seam["frame"] < row["intervals"],
                f"接缝来源或次序有误 {key}")
        prior = seam["frame"]
        for field in ("degrees", "pelvis_mps", "delta_mps"):
            require(0 <= seam[field] <= row[field], f"接缝测量超出整段范围 {key} {field}")
        require(seam["limb_mm"] >= 0 and seam["surface_mm"] >= row["surface_mm"], f"接触越界 {key}")


def playback(folder, stamp):
    rows, stock = [], {}
    identity = ("profile", "site", "cm", "action", "owner", "mask")
    for hz, mode in product(HZ, MODES):
        expected = product(BODIES, COURSES, SIZES, PHASES, range(2), range(8))
        trials = lines(folder / f"cell-play-{mode}-full-{hz}.jsonl")
        for trial in unique_keys(trials, expected, identity, f"实播 {hz} {mode}"):
            require(trial["mode"] == mode, f"衔接模式错误 {mode}")
            verify_play(trial, stamp, hz)
            rows.append(trial)
            if trial["mask"] == 0:
                stock[carrier_id(trial)] = trial
    for trial in rows:
        reference = stock[carrier_id(trial)]
        for field in ("first_air", "peak_m", "end_m", "intervals"):
            require(math.isclose(trial[field], reference[field], abs_tol=1e-5, rel_tol=0),
                    f"换姿势改变了起跳、位移或时钟 {carrier_id(trial)} {field}")
    return rows


def carrier_id(r):
    return r["profile"], r["site"], r["cm"], r["hz"], r["mode"], r["action"], r["actual"][0]


def check_skin(row, label):
    require(row["minimum"][0] >= -3 and row["turn"][0] <= 50 and row["frames"] > 0,
            f"蒙皮越限 {label}")
    for phase in ("push", "land", "support"):
        if phase + "_mm" in row:
            require(0 < row[phase + "_frames"] <= row["frames"] and 0 <= row[phase + "_mm"] <= 24,
                    f"脚底接触越限 {label} {phase}")


def meshes(folder, stamp, trials):
    identity = ("profile", "cm", "action", "mask", "mode")
    required = {tuple(t[k] for k in identity): t for t in trials
                if t["site"] == "office" and t["hz"] == 120 and t["owner"] == 0}
    rows = read(folder / "cell_skin.json")
    for row in unique_keys(rows, required, identity, "装配蒙皮"):
        label = tuple(row[k] for k in identity)
        trial = required[label]
        require(row["stamp"] == stamp and row["frames"] == trial["intervals"], f"蒙皮样本时钟不符 {label}")
        for stage in ("push", "land"):
            require(stage + "_mm" in row and row[stage + "_frames"] == len(trial["loaded"][stage]),
                    f"蒙皮支撑窗口缺失 {label} {stage}")
        check_skin(row, label)
        require(row["close_pairs"] > 0 and finite(row["step_mm"]) and row["step_mm"] >= 0, label)
        for field in ("near_cut_mm", "push_step_mm", "land_step_mm"):
            sample = row[field]
            require(sample is None or 0 <= sample <= row["step_mm"], label)
        if row["action"] == "jump":
            require(row["land_step_mm"] is None or row["land_step_mm"] <= 25, f"原地跳落地脚移动过大 {label}")
    return rows


def validate_terrain(row, spec, parts):
    """A requested pose, an observed pose and a completed input are three separate facts."""
    move, lane = row["move"], row["station"]
    action, other, choices = spec["compositions"][move]
    mask = int(row["variant"].removeprefix("cells="))
    key = (row["body"], row["cm"], row["hz"], lane, move, mask)
    require(mask in choices and row["variant"] == f"cells={mask}" and "station_seed" not in row
            and row["suite_id"] == spec["version"]["id"] and row["land"] == spec["names"][lane - 1],
            f"装配样本版本或站位错误 {key}")
    picked = {role: other for i, role in enumerate(PHASES[action]) if mask & (1 << i)}
    sources = {action + "/" + role: option for role, option in picked.items()}
    validate_observation(row, cell_sources=sources)
    mix = row["mix"]
    plan, observed = mix["plan"], mix["observed"]
    timeline = [k for k, uid in observed]
    seen = [uid for k, uid in observed]
    require(all(uid in parts for uid in seen) and timeline == sorted(set(timeline))
            and all(0 <= t < row["observed_ticks"] for t in timeline)
            and all(a != b for a, b in zip(seen, seen[1:])), f"实播顺序无效 {key}")
    if plan:
        require(plan["action"] == action and plan["requested"] == picked, f"未读回已选来源 {key}")
        require(plan["parts"] == sequence(action, mask), f"装配计划错误 {key}")
    missing = [uid for uid in plan.get("parts", []) if parts[uid]["cell"] in picked and uid not in seen]
    status = ("not_started" if not plan else "fallback" if plan.get("fallback") else
              "interrupted" if missing else "played")
    require(status == mix["status"] and mix["missing"] == missing, f"回退、未进入或实播分类不符 {key}")
    if status == "played":
        require(plan["carrier"][0] == parts[plan["parts"][0]]["clip"] and plan["carrier"][0] in row["seen"],
                f"物理片源未起动 {key}")
        requested = [uid for uid in plan["parts"] if parts[uid]["cell"] in picked]
        require([uid for uid in seen if uid in requested] == requested, f"未按顺序播到选段 {key}")
        if row["result"] in PASS:
            if move in ("front", "jump"):
                require(seen == plan["parts"], f"正常收势的三段不完整 {key}")
            elif move == "air_q":
                require(row["follow_up"] == "entered" and any(parts[uid]["cell"] == "turn_front" for uid in seen),
                        f"跳接前翻缺少实播翻转 {key}")
            elif move == "front_roll":
                require(row["follow_up"] == "entered", f"前翻未接滚翻 {key}")
    if row["result"] in PASS:
        for name in ("push", "land"):
            require(row[name + "_ticks"] >= 0 and row[name + "_mm"] <= 24, f"支撑超限 {key} {name}")
    if lane == 10:
        require(status == "played" and row["result"] in PASS, f"空地没有实播 {key}")
    if lane in spec["open"]:
        require(row["result"] in PASS, f"开阔地未完成输入 {key}")
    require(row["joint_deg"] <= max(50, 3000 / row["hz"]) and (row["min_mm"] is None or row["min_mm"] >= -3),
            f"收势或脚底越限 {key}")
    return mask


def terrain(folder, spec, parts):
    require(spec["compositions"] == EXERCISES and tuple(spec["cm"]) == SIZES, "装配测试登记改变")
    sites = [*spec["open"], *spec["confined"], *spec["angles"], 32]
    require(len(set(sites)) == len(sites) and spec["names"][31] == "台沿站姿", "站位有误")
    identity = ("body", "cm", "station", "move", "variant", "hz")
    for hz in HZ:
        expected = ((body, cm, lane, move, f"cells={mask}", hz)
                    for body, cm, lane, move in product(BODIES, SIZES, sites, EXERCISES)
                    for mask in EXERCISES[move][2])
        rows = lines(folder / f"mountain-cells-{hz}.jsonl")
        for row in unique_keys(rows, expected, identity, f"装配地形 {hz}"):
            mask = validate_terrain(row, spec, parts)
            yield row, mask


def terrain_meshes(folder, meta):
    keys = [tag for tag in meta["episodes"] if tag.startswith("mix")]
    require(len(keys) == len(set(keys)) == 30, "山地装配蒙皮清单不完整")
    rows = [r for r in read(folder / "mountain_skin.json") if r["episode"].startswith("mix")]
    for r in unique_keys(rows, product(BODIES, keys), ("actor", "episode"), "山地装配蒙皮"):
        require(r["suite_id"] == meta["suite"]["version"]["id"] and r["cm"] == 0, r["episode"])
        check_skin(r, r["episode"])
    return rows
