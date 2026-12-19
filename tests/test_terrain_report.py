"""Reject incomplete or contradictory traces even on a successful Godot exit."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from terrain_report import evidence, validate_observation

BASE = dict(body="woman", cm=120, station=32, hz=60, variant="company", move="jog",
            result="fall", settled=True, pre_run=False, command_ticks=84, observed_ticks=101,
            sequence=[[0, "ref_060"], [68, "ref_018"], [88, "ref_019"]],
            seen=["ref_060", "ref_018", "ref_019"], release={"ticks": 84, "airborne": True},
            events={"off_floor": 68, "after_release_floor": 88})


class Evidence(unittest.TestCase):
    def test_release_requires_an_actual_landing(self):
        validate_observation(BASE)
        self.assertIn("第 5 帧触地", evidence(BASE)[0])
        for updates in ({"events": {}}, {"events": {"after_release_floor": 83}},
                        {"observed_ticks": 300}, {"settled": False}, {"release": None}):
            with self.assertRaises(ValueError):
                validate_observation(dict(BASE, **updates))

    def test_incomplete_or_reordered_timeline(self):
        for updates in ({"sequence": []}, {"seen": BASE["seen"][:-1]},
                        {"sequence": [BASE["sequence"][0], *reversed(BASE["sequence"][1:])]}):
            with self.assertRaises(ValueError):
                validate_observation(dict(BASE, **updates))

    def test_blocked_follow_up_preserves_front_flip(self):
        case = dict(BASE, move="front_roll", command_ticks=101, release=None,
                    result="blocked", inverted=True, follow_up="blocked",
                    sequence=[[0, "ref_043"]], seen=["ref_043"],
                    events={"follow": 34, "blocked": 57}, request={
                        "roll_link": [{"stage": "queued"}, {"stage": "blocked"}]})
        validate_observation(case)
        self.assertIn("第 34 帧按 V，第 57 帧受阻", evidence(case)[0])
        for update in ({"inverted": False}, {"events": {"blocked": 57}},
                       {"events": {"follow": 58, "blocked": 57}}, {"request": {"roll_link": []}}):
            with self.assertRaises(ValueError):
                validate_observation(dict(case, **update))

    def test_stationary_still_has_a_side(self):
        case = dict(BASE, move="left", command_ticks=101, release=None,
                    result="stationary", request={"side": {"direction": -1, "arc": "hold_source"}})
        validate_observation(case)
        for bad in ({"direction": 1}, {"arc": "source"}):
            changed = deepcopy(case)
            changed["request"]["side"].update(bad)
            with self.assertRaises(ValueError):
                validate_observation(changed)


if __name__ == "__main__":
    unittest.main()
