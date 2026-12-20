"""A renderable animation is not proof of a particular connection."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from cell_validation import (EXERCISES, POINTS, selected, sequence, unique_keys,
                             validate_pair, validate_ports, validate_terrain, verify_play)
from cell_report import Field


STAMPS = {"suite": "training", "measure": "rig"}
AIR = sequence("frontflip", 2)
PHASES = ["takeoff", "turn_front", "land"]
PARTS = {k: {"cell": phase, "clip": "ref_061" if i == 1 else "ref_043"} for i, (k, phase) in
         enumerate(zip(AIR, PHASES))}
FIELD = {"version": {"id": "training"}, "open": [10], "names": ["test"] * 32, "compositions": EXERCISES,
         "confined": [], "angles": []}


def playback():
    seams = [{"from": AIR[i], "to": AIR[i + 1], "frame": frame, "degrees": 15, "pelvis_mps": 3,
              "delta_mps": 2, "limb_mm": 50, "surface_mm": 3} for i, frame in enumerate([13, 51])]
    return dict(action="frontflip", mask=2, owner=0, profile="woman", cm=135, hz=60, site="office",
                mode="company", arrival_weight=0, spans=[[0, 12], [13, 50], [51, 71]],
                loaded={"push": [0, 1, 2], "land": [55, 56]}, gap_mm={"push": 4, "land": 5},
                stamp=STAMPS, actual=AIR, parts=AIR, substituted=[AIR[1]], confirmed=[AIR[1]], recovered=True,
                weights=dict.fromkeys(AIR, 1), first_air=14, intervals=84, peak_m=1, end_m=2.87,
                inverted=True, fallback="", seams=seams, degrees=19, pelvis_mps=5, surface_mm=2, delta_mps=2,
                slide_mm=None, contact_pairs=0)


def hill():
    plan = dict(action="frontflip", parts=AIR, carrier=["ref_043"], requested={"turn_front": "scissor"})
    mix = dict(plan=plan, observed=[[t, uid] for uid, t in zip(AIR, [0, 13, 51])], missing=[],
               status="played", configured={"frontflip/turn_front": "scissor"})
    return dict(move="front", station=10, body="woman", hz=60, cm=135, suite_id="training",
                variant="cells=2", land="test", mix=mix, effective={}, result="done", settled=True, pre_run=False,
                command_ticks=84, observed_ticks=84, sequence=[[0, "ref_043"], [72, "ref_001"]],
                seen=["ref_043", "ref_001"], events={"inverted": 25}, joint_deg=18, min_mm=2,
                push_ticks=12, land_ticks=15, push_mm=4., land_mm=5., horizontal_m=2.87, rise_m=0, reason="")


class Catalog(unittest.TestCase):
    def test_missing_duplicate_or_extra(self):
        for values in ([1], [1, 1], [1, 2, 3]):
            with self.assertRaises(ValueError):
                list(unique_keys([{"k": k} for k in values], [(1,), (2,)], ["k"], "sources"))

    def test_port_pose_and_support_are_not_interchangeable(self):
        fields = {"q": [0, 0, 0, 1], "v": [0] * 3, "omega": [0] * 3, "p": [0] * 3}
        part = {"id": AIR[0], "in": {"state": "ground"}, "out": {"state": "air"}}
        p = dict(sole_m=[0, .05], state="ground", support_hint="left", yaw_deg=3,
                 pose={k: deepcopy(fields) for k in POINTS})
        ports = dict(entry=p, exit=dict(p, state="air", support_hint="air"))
        validate_ports(part, ports)
        with self.assertRaises(ValueError):
            validate_ports(part, dict(ports, entry=dict(p, support_hint="both")))
        for key, value in (("q", [0, 0, 0, .5]), ("omega", [0, 0, float("nan")]), ("v", [1, 2])):
            bad = deepcopy(ports)
            bad["exit"]["pose"]["head"][key] = value
            with self.assertRaises(ValueError):
                validate_ports(part, bad)

    def test_connection_direction_and_screening_evidence(self):
        parts = {k: {"id": k, "clip": c, "cell": k, "in": {"state": entry}, "out": {"state": end},
                     "enable": True, "action": "f", "uses": {"f": True}, "first": 0, "limit": 12}
                 for k, c, entry, end in [("a", "left", "ground", "air"), ("b", "right", "air", "air")]}
        allowed = {"a": ["b"]}
        row = {"from": "a", "to": "b", "result": "unlisted"}
        validate_pair(row, parts, {}, 6)
        validate_pair({"from": "b", "to": "a", "result": "incompatible"}, parts, allowed, 6)
        with self.assertRaises(ValueError):
            validate_pair(dict(row, degrees=0), parts, {}, 6)
        ok = dict(row, flags=[], mode="bridge", result="candidate", intervals=6, degrees=28, raw_deg=120,
                  raw_limb_mm=300, raw_pelvis_mm=50, pelvis_mps=4, delta_mps=1,
                  slide_mm=None, contact_pairs=0, surface_mm=None)
        validate_pair(ok, parts, allowed, 6)
        validate_pair(dict(ok, flags=["角度"], result="adapt", degrees=51), parts, allowed, 6)
        for update in (dict(mode="continuous"), dict(contact_pairs=1), dict(intervals=5),
                       dict(degrees=51), dict(surface_mm=0), dict(flags=["角度"])):
            with self.assertRaises(ValueError):
                validate_pair(dict(ok, **update), parts, allowed, 6)


class Live(unittest.TestCase):
    def test_same_selection_from_both_presets(self):
        a = playback()
        b = dict(a, owner=1, mask=5)
        self.assertEqual(selected(a), selected(b))
        for row in (a, b):
            verify_play(row, STAMPS, 60)
        self.assertEqual(sequence("jump", 5), ["A050/takeoff", "R018/flight", "A052/land"])

    def test_nominal_selection_is_insufficient(self):
        case = playback()
        for update in (dict(mask=3), dict(stamp={"suite": "other"}), dict(seams=[]),
                       dict(seams=case["seams"][::-1]), dict(spans=[[0, 9], [13, 50], [51, 71]]),
                       dict(inverted=False), dict(recovered=False), dict(loaded={}),
                       dict(loaded={"push": [0, 2], "land": [55]}), dict(gap_mm={"push": 1, "land": 55}),
                       dict(confirmed=[]), dict(substituted=[], confirmed=[]), dict(weights={}),
                       dict(fallback="支撑不足"), dict(arrival_weight=1), dict(contact_pairs=0, slide_mm=0),
                       dict(degrees=75),
                       dict(actual=sequence("frontflip", 0))):
            with self.assertRaises(ValueError):
                verify_play(dict(case, **update), STAMPS, 60)

    def test_sweep_stale_and_false_positives(self):
        item = hill()
        self.assertEqual(validate_terrain(item, FIELD, PARTS), 2)
        for update in (dict(suite_id="previous"), dict(variant="cells=4"), dict(effective={"jump": "local"}),
                       dict(station_seed=1), dict(min_mm=-4), dict(joint_deg=100), dict(mix=dict(item["mix"], plan={})),
                       dict(mix=dict(item["mix"], observed=[[0, AIR[0]]])),
                       dict(mix=dict(item["mix"], observed=list(reversed(item["mix"]["observed"]))))):
            with self.assertRaises(ValueError):
                validate_terrain(dict(item, **update), FIELD, PARTS)

    def test_same_sequence_can_have_different_travel(self):
        group = Field(FIELD)
        group.add(hill(), 2)
        with self.assertRaises(ValueError):
            group.frequencies()
        with self.assertRaises(ValueError):
            group.add(hill(), 2)
        group.add(dict(hill(), hz=120, horizontal_m=2.565), 2)
        other = hill()
        other["hz"] = 30
        other["mix"]["observed"][1][0] = 7
        group.add(other, 2)
        summary = group.frequencies()
        self.assertEqual(summary["cases"], 1)
        self.assertEqual(sum(group.counts.values()), 3)
        self.assertEqual(sum(summary["differences"].values()), 0)
        self.assertEqual(summary["widest"]["front"]["range_m"], .305)

    def test_obstacle_fallback_is_separate_from_completion(self):
        item = hill()
        trial = item["mix"]
        trial["plan"]["fallback"] = "净空不足"
        trial.update(status="fallback", observed=[[0, AIR[0]], [51, AIR[2]]], missing=[AIR[1]])
        item["station"] = 12
        log = Field(FIELD)
        log.add(item, validate_terrain(item, FIELD, PARTS))
        self.assertEqual(log.results["fallback"]["done"], 1)
        self.assertEqual(log.counts["played"], 0)
        self.assertEqual(sum(log.open.values()), 0)
        good = hill()
        log.add(good, validate_terrain(good, FIELD, PARTS))
        self.assertEqual(log.open_done, 1)
        item["station"] = 10
        with self.assertRaises(ValueError):
            validate_terrain(item, FIELD, PARTS)


if __name__ == "__main__":
    unittest.main()
