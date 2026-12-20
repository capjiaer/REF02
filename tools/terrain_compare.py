"""Pair terrain attempts by actor, pose, site, move, choice and clock."""
import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
import sys
from tempfile import SpooledTemporaryFile

IDENTITY = ("body", "cm", "station", "variant", "move", "hz")
REQUIRED = (*IDENTITY, "result", "clip", "seen", "settled", "inverted", "horizontal_m", "rise_m")
BEFORE = ("station_seed", "start_xz_yaw", "effective", "runup_ticks", "approach", "trigger_clip",
          "trigger_s", "trigger_m", "trigger_pose", "entry_mps", "run_entry", "pre_run")
SUMMARY = ("result", "reason", "follow_up", "inverted", "settled", "horizontal_m", "rise_m", "end_m")
MISSING = "<未记录>"


def rows(path, wanted=None):
    found = {}
    version = None
    with path.open(encoding="utf8") as data:
        for line_no, raw in enumerate(data, 1):
            row = json.loads(raw)
            for k in REQUIRED:
                if k not in row:
                    raise ValueError(f"{path.name} 第 {line_no} 行缺少 {k}")
            key = tuple(row[k] for k in IDENTITY)
            stamp = row.get("suite_id", "legacy")
            if not isinstance(stamp, str) or not stamp:
                raise ValueError(f"{path.name} 第 {line_no} 行的测试版本无效")
            if version is not None and stamp != version:
                raise ValueError(f"{path.name} 混入不同测试版本")
            version = stamp
            if wanted is not None and key not in wanted:
                continue
            if key in found:
                raise ValueError(f"{path.name} 不能配对重复的 {key}")
            found[key] = row
    if not found and wanted is None:
        raise ValueError(f"{path.name} 缺少测试数据")
    return found, version


def reference_rows(folder, trials):
    """Find every requested key exactly once, even across separate matrix files."""
    wanted = set(trials)
    matched = {}
    version = None
    for hz in sorted({r["hz"] for r in trials.values()}):
        if hz not in (30, 60, 120):
            raise ValueError(f"未知物理频率 {hz}")
        groups = ["all", "angles", "variants", "rim"]
        if any(key[3].startswith("cells=") for key in wanted):
            groups.append("cells")
        for group in groups:
            path = folder / f"mountain-{group}-{hz}.jsonl"
            if not path.is_file():
                continue
            selected, stamp = rows(path, wanted)
            if not selected:
                continue
            if any(row["hz"] != hz for row in selected.values()):
                raise ValueError(f"{path.name} 含其他频率的记录")
            if version is not None and version != stamp:
                raise ValueError("参照组包含多个测试版本")
            repeated = matched.keys() & selected.keys()
            if repeated:
                raise ValueError(f"参照组出现重复样本 {min(repeated)}")
            matched.update(selected)
            version = stamp
    missing = wanted - matched.keys()
    if missing:
        raise ValueError(f"参照组缺少 {len(missing)} 条，例如 {min(missing)}")
    return matched, version


def changes(before, after, include_new=True):
    """Compare the shared observation, never the version label itself.

    During schema migration --baseline permits adding evidence. Removal of an
    existing field, and any change to an existing value, still count.
    """
    fields = set(before) - {"suite_id"}
    if include_new:
        fields.update(set(after) - {"suite_id"})
    diff = {}
    for field in sorted(fields):
        a, b = before.get(field, MISSING), after.get(field, MISSING)
        if field in before and field in after and a == b:
            continue
        if field in ("events", "request", "mix", "plan") and isinstance(a, dict) and isinstance(b, dict):
            for part, value in changes(a, b, include_new or field == "events").items():
                diff[field + "." + part] = value
        else:
            diff[field] = [a, b]
    return diff


def first_difference(diff):
    """Report the earliest observed evidence, not an inferred root cause."""
    for k in BEFORE:
        if k in diff:
            return "触发前", k, None
    for k in ("mix.configured", "mix.plan.requested", "mix.plan.parts", "mix.plan.carrier",
              "request.clip", "request.origin_m", "request.facing_degrees", "request.speed_mps", "request.side", "clip"):
        if k in diff:
            return "选片", k, None
    timeline = []
    for k, pair in diff.items():
        if k.startswith("events."):
            timeline.extend((tick, k) for tick in pair if isinstance(tick, int))
    # A donor can change or disappear while the driver animation and
    # final mechanical outcome remain identical. Date that difference too.
    for key in ("sequence", "mix.observed"):
        if key not in diff:
            continue
        a, b = diff[key]
        if isinstance(a, list) and isinstance(b, list):
            offset = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            timeline.extend((steps[offset][0], key) for steps in (a, b) if offset < len(steps))
    if timeline:
        frame, field = min(timeline)
        return "逐帧", field, frame
    for k in ("mix.plan.fallback", "mix.status", "mix.missing", *SUMMARY):
        if k in diff:
            return "出口", k, None
    return "观测", min(diff), None


def pairs(before, after):
    for k in sorted(before.keys() | after.keys()):
        if k not in before or k not in after:
            raise ValueError(f"{'旧' if k not in before else '新'}记录缺少 {k}")
        yield k, before[k], after[k]


def run(files, baseline=False, limit=6, output=None):
    fields, exits, stages = Counter(), Counter(), Counter()
    versions = [set(), set()]
    tested = changed = timing = landing = 0
    for old_file, new_file in files:
        new, new_version = rows(new_file)
        if old_file.is_dir():
            old, old_version = reference_rows(old_file, new)
        else:
            old, old_version = rows(old_file)
        for cohort, version in zip(versions, (old_version, new_version)):
            cohort.add(version)
            if len(cohort) > 1:
                raise ValueError("同一组文件包含多个版本")
        for key, a, b in pairs(old, new):
            tested += 1
            diff = changes(a, b, include_new=not baseline)
            if not diff:
                continue
            changed += 1
            fields.update(diff.keys())
            timing += int(any(k.startswith("events.") or k in ("clip", "sequence", "mix.observed", "seen", "time",
                              "command_ticks", "observed_ticks") for k in diff))
            landing += int(any(k in diff for k in ("horizontal_m", "rise_m", "end_m")))
            stage, first, frame = first_difference(diff)
            stages[stage] += 1
            if a["result"] != b["result"]:
                exits[(a["result"], b["result"])] += 1
            if changed <= limit:
                stamp = f" 第 {frame} 帧" if frame is not None else ""
                print(f"{key}  {stage}{stamp}  {first}  {str(diff[first])[:180]}")
            if output:
                output.write(json.dumps({"case": dict(zip(IDENTITY, key)), "stage": stage,
                                         "field": first, "frame": frame, "changes": diff}, ensure_ascii=False) + "\n")
        del old, new
    if not tested:
        raise ValueError("没有可比样本")
    source, target = (next(iter(s))[:12] for s in versions)
    print(f"{source} → {target}   同条件 {tested:,}   差异 {changed:,}   出口变化 {sum(exits.values()):,}")
    if baseline:
        print("按旧记录已有字段核对，新增字段不计入差异。")
    if changed:
        print(f"片段或事件时序变化 {timing:,}   终点位移变化 {landing:,}")
        print("最早证据", dict(stages), "字段", dict(fields), "出口", dict(exits))
    return int(changed > 0)


def main(argv=None):
    parser = argparse.ArgumentParser(description="成对核对两份山地记录，或两个完整的 validation 目录。")
    parser.add_argument("before", type=Path, help="旧记录或包含主表及台沿各组的参照目录")
    parser.add_argument("after", type=Path, help="新记录或完整目录。用参照目录对照单个试点文件时，要求每个试点唯一匹配")
    parser.add_argument("--baseline", action="store_true", help="兼容旧记录，允许新记录增加字段")
    parser.add_argument("--limit", type=int, default=6, help="屏幕最多显示的差异条数")
    parser.add_argument("--out", type=Path, help="逐条写入新的 JSONL 文件")
    args = parser.parse_args(argv)
    files = [(args.before, args.after)]
    if args.before.is_dir() and args.after.is_dir():
        names = [f"mountain-{g}-{hz}.jsonl" for g in ("all", "angles", "variants") for hz in (30, 60, 120)]
        files = [(args.before / name, args.after / name) for name in names]
    try:
        if args.out:
            if args.out.exists():
                raise ValueError(f"输出文件已存在 {args.out}")
            # Validate the entire pair before publishing. A missing row in
            # the last group must not leave a plausible, partial JSONL file.
            with SpooledTemporaryFile(max_size=4 * 1024 * 1024, mode="w+", encoding="utf8",
                                      dir=args.out.parent) as stream:
                status = run(files, args.baseline, args.limit, stream)
                stream.seek(0)
                with args.out.open("x", encoding="utf8") as result:
                    shutil.copyfileobj(stream, result)
                return status
        return run(files, args.baseline, args.limit)
    except (OSError, ValueError, TypeError, KeyError) as error:
        print(f"对照失败  {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
