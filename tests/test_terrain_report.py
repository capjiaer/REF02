"""Reject incomplete or contradictory traces even on a successful Godot exit."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from terrain_report import evidence, validate_observation
from height_report import BODIES, FRAMEWORK_MINIMUM, validate_framework

BASE = dict(body="woman", cm=120, station=32, hz=60, variant="company", effective={}, move="jog",
            result="fall", settled=True, pre_run=False, command_ticks=84, observed_ticks=101,
            sequence=[[0, "ref_060"], [68, "ref_018"], [88, "ref_019"]],
            seen=["ref_060", "ref_018", "ref_019"], release={"ticks": 84, "airborne": True},
            events={"off_floor": 68, "after_release_floor": 88})


class FrameworkCoverage(unittest.TestCase):
    def test_equal_total_cannot_hide_a_missing_body_or_group(self):
        entries = {(body, group): count for body in BODIES for group, count in FRAMEWORK_MINIMUM.items()}
        def logs(values):
            return "\n".join(f"MOVEMENT_SECTION {body} {group} checks={n}" for (body, group), n in values.items())
        total = sum(entries.values())
        validate_framework(logs(entries), total)
        with self.assertRaises(ValueError):
            validate_framework(logs(entries), total + 1)
        duplicate = logs(entries) + "\nMOVEMENT_SECTION man ray_volume checks=72"
        with self.assertRaises(ValueError):
            validate_framework(duplicate, total + 72)
        entries["woman", "ray_volume"] += 1
        validate_framework(logs(entries), total + 1)
        entries["man", "ray_volume"] += entries.pop(("man", "edge_east_first"))
        with self.assertRaises(ValueError):
            validate_framework(logs(entries), total + 1)


class Evidence(unittest.TestCase):
    def test_release_requires_an_actual_landing(self):
        validate_observation(BASE)
        self.assertIn("第 5 帧触地", evidence(BASE)[0])
        for updates in ({"events": {}}, {"events": {"after_release_floor": 83}},
                        {"observed_ticks": 300}, {"settled": False}, {"release": None}):
            with self.assertRaises(ValueError):
                validate_observation(dict(BASE, **updates))

    def test_actual_choices_match_both_turn_controls(self):
        validate_observation(dict(BASE, variant="turn=company", effective={"direction": "free"}))
        validate_observation(dict(BASE, variant="turn=local", effective={"turn": "local", "direction": "free"}))
        for row in (dict(BASE, variant="turn=local", effective={"turn": "local"}),
                    dict(BASE, variant="run=parkour"), dict(BASE, effective={"links": "direct"})):
            with self.assertRaises(ValueError):
                validate_observation(row)

    def test_running_approach_and_trigger_are_connected(self):
        trial = dict(BASE, pre_run=True, runup_ticks=30, trigger_clip="ref_010", approach=["ref_011", "ref_010"])
        validate_observation(trial)
        with self.assertRaises(ValueError):
            validate_observation(dict(trial, trigger_clip="parkour_run"))

    def test_recovery_can_end_in_a_grip(self):
        grip = dict(BASE, result="grip", settled=False, events={"off_floor": 68})
        validate_observation(grip)
        self.assertIn("挂稳", evidence(grip)[0])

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

    def test_no_gain_is_not_a_missing_measurement(self):
        jump = dict(BASE, move="leap_q", release=None)
        self.assertEqual(evidence(dict(jump, request={"gain_m": 0})), ["接翻时预计前向增程 0.000 m"])
        self.assertEqual(evidence(jump), [])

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
