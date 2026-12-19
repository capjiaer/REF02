"""Independently skin both soles against the finite platform, at 120 Hz.

A centre ray misses the lip in this fixture. A vertical gap is valid only
when the vertex is above the deck's actual XZ bounds. Keep the ordinary
signed box distance for penetration even during take-off and departure.
"""
import json
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import DIRECTORY, Imported
from office_surface import SIZES, box_gap
from terrain_contacts import capture

STANDS = tuple(f"stand{i}" for i in (*range(8), 10, 12, 14, 17))
EXITS = ("walk", "in", "out", "jump", "duck", "front", "back", "right")
HZ = 120


class Soles:
    """Cache the subset of actual GLB weights used for this measurement."""
    def __init__(self, model):
        use = (model.parts == "Mannequin") & np.isin(model.joint, ("ball_l", "foot_l", "ball_r", "foot_r"))
        index = use.cumsum() - 1
        self.left = np.char.endswith(model.joint[use], "_l")
        assert self.left.any() and not self.left.all()
        self.groups = [(j, index[i][use[i]], v[use[i]]) for j, i, v in model.groups if use[i].any()]

    def skin(self, frames):
        xyz = np.zeros((len(self.left), len(frames), 3), dtype=np.float32)
        for joint, rows, vertices in self.groups:
            xyz[rows] += (vertices @ frames[:, joint]).transpose(1, 0, 2)
        return xyz.transpose(1, 0, 2)


def measure(model, feet, cm, case):
    info, frames = capture(model, f"rim{cm}_{case}", cm)
    lo, hi = np.asarray(info["top"])
    assert (lo < hi).all()
    xyz = feet.skin(frames)
    minimum = float(box_gap(xyz, lo, hi).min())
    clearance = np.minimum(xyz - lo, hi - xyz)[:, :, (0, 2)].min(axis=2)
    height = xyz[:, :, 1] - hi[1]
    contact = np.where(clearance >= 0, height, np.inf)
    row = {"actor": model.id, "suite_id": info["suite_id"], "cm": cm, "case": case, "frames": len(frames),
           "minimum_mm": round(1000 * minimum, 3)}
    if case in STANDS:
        # Let the weight transfer finish. During the look-around include
        # every frame of the switch, on the two feet separately.
        start = HZ // 2
        assert len(frames) >= start + HZ // 4
        if case == "stand0":
            assert "look" in info["clips"]
        for side, mask in (("left", feet.left), ("right", ~feet.left)):
            gap = contact[start:, mask].min(axis=1)
            row[side + "_mm"] = round(1000 * float(gap.max()), 3)
        y = height[start:]
        sole = y <= y.min(axis=1, keepdims=True) + .018 * info["ratio"]
        row["edge_mm"] = round(1000 * float(clearance[start:][sole].min()), 3)
    elif case == "walk":
        # Through start, gait and braking, require a supporting foot.
        assert len(frames) > int(1.35 * HZ)
        row["walk_mm"] = round(1000 * float(contact[:int(1.35 * HZ)].min(axis=1).max()), 3)
    return row


def verify():
    results = []
    for actor in ("dragonkin", "woman", "man"):
        model = Imported(actor)
        feet = Soles(model)
        rows = [measure(model, feet, cm, c) for cm in (0, *SIZES) for c in STANDS + EXITS]
        print("RIM_SKIN", actor, len(rows), "min mm", min(r["minimum_mm"] for r in rows), flush=True)
        results.extend(rows)
    bad = [r for r in results if r["minimum_mm"] < -3 or r.get("edge_mm", 0) < 0
           or max(r.get("left_mm", 0), r.get("right_mm", 0)) > 12 or r.get("walk_mm", 0) > 24]
    if bad:
        raise AssertionError(f"Deck contact failure ({len(bad)}): {bad[:4]}")
    path = DIRECTORY / "ledge_skin.json"
    path.write_text(json.dumps(results, indent=2, allow_nan=False) + "\n", encoding="utf8")
    print("RIM_SKIN_OK", len(results), sum(r["frames"] for r in results))


if __name__ == "__main__":
    verify()
