"""Skin the recorded controller output, including the transition poses.
The ground probe tracks the SAME foot vertices within 5 mm of the plane
on two consecutive frames. These are contact candidates, not force data.
"""
import json
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import DIRECTORY, Imported
from office_surface import visible_surface, LOW, HIGH, BAR, WALL


def verify():
    trials = []
    modes = ("company", "instant", "direct")
    for mode in modes:
        data = DIRECTORY / f"cell-play-{mode}-full-120.jsonl"
        batch = [json.loads(s) for s in data.read_text("utf8").splitlines()]
        assert len(batch) == 1152 and all(row["hz"] == 120 and row["mode"] == mode for row in batch)
        trials.extend(batch)
    assert all(row["stamp"] == trials[0]["stamp"] for row in trials)
    result = []
    for body in ("dragonkin", "woman", "man"):
        model = Imported(body)
        masks = [np.flatnonzero((model.parts == "Mannequin") &
                                 np.isin(model.joint, ["foot_" + side, "ball_" + side])) for side in "lr"]
        assert all(mask.size for mask in masks)
        runs = set()
        for row in trials:
            if row["site"] != "office" or row["profile"] != body or row["owner"] != 0:
                continue
            key = (row["mode"], row["action"], row["cm"], row["mask"])
            assert key not in runs
            runs.add(key)
            name = "court_mix_office_{}_{}_{}_0_{}".format(*key)
            info, frames = model.capture(name)
            assert info["name"] == name and info["hz"] == 120 and len(frames) == row["intervals"]
            assert info["cell_stamp"] == row["stamp"], (name, "mismatched capture")
            assert not row["cm"] or abs(info["height"] * 100 - row["cm"]) < .01
            assert row["recovered"] and not row["fallback"] and len(row["seams"]) == 2
            cut = [edge["frame"] for edge in row["seams"]]
            assert info["loaded"] == row["loaded"] and set(info["loaded"]) == {"push", "land"}
            ground = np.full(len(frames), np.inf)
            previous = [None, None]
            motion = []
            seam_motion = []
            windows = {phase: set(indices) for phase, indices in info["loaded"].items()}
            on_floor = {phase: [] for phase in windows}

            def sample(i, xyz):
                for j, ids in enumerate(masks):
                    foot = xyz[ids]
                    ground[i] = min(ground[i], float(foot[:, 1].min()) * 1000)
                    prior = previous[j]
                    previous[j] = foot
                    if prior is None:
                        continue
                    low = (foot[:, 1] <= .005) & (prior[:, 1] <= .005)
                    if not low.any():
                        continue
                    step = np.linalg.norm((foot[low] - prior[low])[:, [0, 2]], axis=1)
                    value = round(float(np.median(step)) * 1000, 3)
                    motion.append(value)
                    for phase, marks in windows.items():
                        if i in marks and i - 1 in marks:
                            on_floor[phase].append(value)
                    if min(abs(i - t) for t in cut) <= 12:
                        seam_motion.append(value)

            worst, rotation = visible_surface(model, info, frames, HIGH + LOW + [BAR, WALL],
                                              primary=True, knees=True, sample=sample)
            assert np.isfinite(worst[0]) and np.isfinite(rotation[0])
            pressure = {}
            for phase, ids in info["loaded"].items():
                assert ids and ids == sorted(set(ids)) and 0 <= ids[0] <= ids[-1] < len(frames)
                pressure[phase + "_mm"] = round(float(ground[ids].max()), 3)
                pressure[phase + "_frames"] = len(ids)
                pressure[phase + "_step_mm"] = max(on_floor[phase], default=None)
            result.append(dict(profile=body, mode=key[0], action=key[1], cm=key[2], mask=key[3],
                               stamp=row["stamp"], minimum=worst,
                               turn=rotation, frames=len(frames), close_pairs=len(motion),
                               step_mm=max(motion, default=None), near_cut_mm=max(seam_motion, default=None),
                               **pressure))
        assert runs == {(mode, action, cm, mask) for mode in modes for action in ("jump", "frontflip")
                        for cm in (0, 120, 135, 150, 165, 180) for mask in range(8)}, body
        print("PART_SKIN", body, len(runs), flush=True)
    target = DIRECTORY / "cell_skin.json"
    target.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf8")
    bad = [r for r in result if r["minimum"][0] < -3 or r["turn"][0] > 50
           or r["push_mm"] > 24 or r["land_mm"] > 24
           or (r["action"] == "jump" and r["land_step_mm"] is not None and r["land_step_mm"] > 25)]
    if bad:
        raise AssertionError((len(bad), bad[:3]))
    print("PART_SKIN_OK", len(result), sum(r["frames"] for r in result), flush=True)


if __name__ == "__main__":
    verify()
