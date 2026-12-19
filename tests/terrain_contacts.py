"""Independent 120 Hz mesh checks for lateral motion, catches and hills."""
import json
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_surface import DIRECTORY, Imported
from flip_surface import grade_distance
from office_surface import LOW, RAMP_STAIRS, SIZES, WALL, box_gap, visible_surface

FILES = {"sides": "side_steps_skin", "grabs": "fall_grabs_skin", "hills": "mountain_skin"}
SIDES = ("green_1", "green_-1", "far_1", "incline_1", "incline_-1", "up_1", "down_-1", "stay_1", "stay_-1")


def capture(model, name, cm, length=None):
    info, frames = model.capture("court_" + name)
    assert info["name"] == "court_" + name and info["hz"] == 120
    assert info["frames"] == len(frames) > 1 and np.isfinite(frames).all()
    if length is not None:
        assert len(frames) == length, (model.id, name, len(frames))
    if cm:
        assert abs(info["height"] * 100 - cm) < .01, (model.id, name)
    return info, frames


def row(model, name, cm, info, minimum, turn, **details):
    return dict(actor=model.id, episode=name, cm=cm, frames=info["frames"],
                minimum=minimum, turn=turn, **details)


def lateral(model):
    for cm in (0, *SIZES):
        for tag in SIDES:
            name = f"side{cm}_{tag}"
            info, frames = capture(model, name, cm, 216)
            mode = tag.split("_")[0]
            boxes = [WALL] if mode == "stay" else LOW if mode in ("green", "far") else RAMP_STAIRS
            surface = grade_distance if boxes is RAMP_STAIRS else None
            assert ("ref_058" if tag.endswith("_-1") else "ref_059") in info["clips"], name
            minimum, turn = visible_surface(model, info, frames, boxes, knees=True, primary=True, surface=surface)
            yield row(model, name, cm, info, minimum, turn)


def catches(model):
    for cm in (0, *SIZES):
        for kind, boxes in (("blue", [WALL]), ("block", RAMP_STAIRS[:1])):
            name = f"fall{cm}_{kind}_walk"
            info, frames = capture(model, name, cm, 240)
            hands = []

            def sample(_, xyz):
                hands.append([xyz[mask].mean(axis=0) for mask in model.hands.values()])

            minimum, turn = visible_surface(model, info, frames, boxes, knees=True, primary=True, sample=sample)
            start = next(i for i, c in info["events"] if c in ("ref_036", "ref_064"))
            during = np.array(hands[max(0, start - 2):start + 36])
            change = float(np.linalg.norm(np.diff(during, axis=0), axis=2).max())
            last = model.skin(frames[-1:])[0]
            gaps = [round(float(box_gap(last[None, mask, :], *boxes[0]).min()) * 1000, 2)
                    for mask in model.hands.values()]
            yield row(model, name, cm, info, minimum, turn, hand_mm=gaps, step_mm=round(change * 1000, 1))


class Surface:
    """Interpolate the two physics triangles, including their shared diagonal."""

    def __init__(self):
        meta = json.loads((DIRECTORY / "mountain.json").read_bytes())
        self.episodes = meta["episodes"]
        self.boxes = meta["walls"]
        self.width = meta["size"]
        self.step = meta["cell"]
        self.h = np.fromfile(DIRECTORY / "mountain.bin", dtype="<f4").reshape((self.width, self.width))
        assert self.width > 1 and self.step > 0 and np.isfinite(self.h).all()
        assert self.boxes and len(set(self.episodes)) == len(self.episodes) > 0

    def gap(self, xyz):
        limit = self.width - 1
        x = xyz[..., 0] / self.step + .5 * limit
        z = xyz[..., 2] / self.step + .5 * limit
        if min(x.min(), z.min()) < 0 or max(x.max(), z.max()) > limit:
            raise AssertionError("Capture leaves the physical terrain")
        i = np.minimum(limit - 1, x.astype(np.int32))
        j = np.minimum(limit - 1, z.astype(np.int32))
        u, v = x - i, z - j
        result = self.h[j, i] * (1 - np.maximum(u, v))
        result += self.h[j + 1, i + 1] * np.minimum(u, v)
        result += self.h[j, i + 1] * np.maximum(u - v, 0)
        result += self.h[j + 1, i] * np.maximum(v - u, 0)
        return xyz[..., 1] - result


def hills(model, terrain):
    # Only the main skinned body. The two visible soles are checked
    # independently of the controller's sparse contact samples.
    feet = [np.flatnonzero((model.parts == "Mannequin") &
                          np.isin(model.joint, ["foot_" + side, "ball_" + side])) for side in "lr"]
    assert all(len(mask) for mask in feet)
    for name in terrain.episodes:
        info, frames = capture(model, name, 0)
        action = name.split("_", 3)[-1]
        loaded = info["loaded"]
        assert set(loaded) == {"push", "land", "step"}
        windows = {"standing": range(24, len(frames))} if action == "idle" else {}
        for key, ids in loaded.items():
            if ids:
                assert sorted(set(ids)) == ids and 0 <= ids[0] <= ids[-1] < len(frames)
                windows["support" if key == "step" else key] = ids
        gauges = np.empty((len(frames), 2))

        def sample(index, xyz):
            gauges[index] = [terrain.gap(xyz[foot]).min() * 1000 for foot in feet]

        minimum, turn = visible_surface(model, info, frames, terrain.boxes, knees=True,
                                        primary=True, sample=sample if windows else None, surface=terrain.gap)
        details = {}
        for key, ids in windows.items():
            # A swinging foot is allowed to lift. Standing needs *both*.
            mm = gauges[ids]
            assert len(mm) and np.isfinite(mm).all()
            gap = mm.max() if key == "standing" else mm.min(axis=1).max()
            details[key + "_mm"] = round(float(gap), 2)
            details[key + "_frames"] = len(mm)
        yield row(model, name, 0, info, minimum, turn, suite_id=info["suite_id"], **details)


def failed(item):
    if item["minimum"][0] < -3 or item["turn"][0] > 50:
        return True
    if item.get("standing_mm", 0) > 15 or any(item.get(k, 0) > 24 for k in ("support_mm", "push_mm", "land_mm")):
        return True
    if "hand_mm" in item:
        return len(item["hand_mm"]) != 2 or max(item["hand_mm"]) > 40 or item["step_mm"] > 125
    return False


def main(groups):
    groups = groups or list(FILES)
    assert all(name in FILES for name in groups)
    results = {name: [] for name in groups}
    terrain = Surface() if "hills" in groups else None
    for key in ("dragonkin", "woman", "man"):
        model = Imported(key)
        for name in results:
            cases = dict(sides=lambda: lateral(model), grabs=lambda: catches(model), hills=lambda: hills(model, terrain))
            rows = list(cases[name]())
            results[name].extend(rows)
            print("TERRAIN_SKIN", name, key, len(rows), "min mm", min(r["minimum"][0] for r in rows),
                  "max deg", max(r["turn"][0] for r in rows), flush=True)
    for name, rows in results.items():
        path = DIRECTORY / (FILES[name] + ".json")
        path.write_text(json.dumps(rows, indent=2) + "\n", encoding="utf8")
        bad = [r for r in rows if failed(r)]
        if bad:
            raise AssertionError(f"Terrain clearance or contact failure ({len(bad)}): {bad[:10]}")
        print("TERRAIN_SKIN_OK", name, len(rows), sum(r["frames"] for r in rows), flush=True)


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
