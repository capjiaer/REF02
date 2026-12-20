"""Run with python -m unittest discover -s tests -p test_terrain_compare.py."""
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from terrain_compare import changes, first_difference, main, rows, run

ROW = dict(body="woman", cm=120, station=21, variant="company", move="front", hz=60,
           result="seek", clip="", seen=["ref_017", "ref_018"], inverted=False, settled=True,
           horizontal_m=0., rise_m=0., events={"launch": 0, "off_floor": 5}, suite_id="before")


class Comparison(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name)

    def sample(self, name, *records):
        path = self.folder / name
        path.write_text("".join(json.dumps(row) + "\n" for row in records), encoding="utf8")
        return path

    def test_order_and_version_independent(self):
        left = self.sample("old", ROW, dict(ROW, hz=30))
        right = self.sample("new", dict(ROW, hz=30, suite_id="new"), dict(ROW, suite_id="new"))
        with redirect_stdout(StringIO()):
            self.assertEqual(run([(left, right)]), 0)

    def test_extra_event_precedes_landing(self):
        diff = changes(ROW, dict(ROW, events={"launch": 0, "blocked": 2, "off_floor": 6}, result="blocked"), False)
        self.assertEqual(first_difference(diff), ("逐帧", "events.blocked", 2))

    def test_first_repeated_clip(self):
        before = dict(ROW, sequence=[[0, "a"], [3, "b"], [7, "a"]])
        after = dict(ROW, sequence=[[0, "a"], [3, "b"], [8, "a"]])
        self.assertEqual(first_difference(changes(before, after)), ("逐帧", "sequence", 7))

    def test_new_columns_and_missing_observations(self):
        more = dict(ROW, observed_ticks=90)
        self.assertFalse(changes(ROW, more, False))
        self.assertIn("observed_ticks", changes(more, ROW, False))
        self.assertIn("observed_ticks", changes(ROW, more))

    def test_no_overwrite_or_incomplete_pairing(self):
        with self.assertRaises(ValueError):
            rows(self.sample("duplicate", ROW, ROW))
        with self.assertRaises(ValueError):
            rows(self.sample("mixed", ROW, dict(ROW, station=22, suite_id="other")))
        with self.assertRaises(ValueError):
            rows(self.sample("empty"))
        with self.assertRaises(ValueError):
            run([(self.sample("a", ROW), self.sample("b", dict(ROW, cm=165)))])

    def test_all_sample_keys_must_be_found_once_in_a_reference_directory(self):
        left = self.sample("mountain-angles-60.jsonl", ROW, dict(ROW, station=22))
        shelf = dict(ROW, station=32)
        right = self.sample("sample", shelf, ROW)
        with self.assertRaises(ValueError):
            run([(self.folder, right)])
        self.sample("mountain-rim-60.jsonl", shelf)
        with redirect_stdout(StringIO()):
            self.assertEqual(run([(self.folder, right)]), 0)
        self.sample("mountain-all-60.jsonl", ROW)
        with self.assertRaises(ValueError):
            run([(left.parent, right)])

    def test_single_run_cannot_mix_reference_versions(self):
        self.sample("mountain-angles-60.jsonl", ROW)
        self.sample("mountain-rim-60.jsonl", dict(ROW, station=32, suite_id="other"))
        trial = self.sample("sample", ROW, dict(ROW, station=32))
        with self.assertRaises(ValueError):
            run([(self.folder, trial)])

    def test_no_partial_output_on_incomplete_input(self):
        left = self.sample("old", ROW, dict(ROW, station=22))
        right = self.sample("new", dict(ROW, result="blocked"))
        output = self.folder / "delta.jsonl"
        args = [str(left), str(right), "--out", str(output)]
        with redirect_stdout(StringIO()), redirect_stderr(StringIO()):
            self.assertEqual(main(args), 2)
            self.assertFalse(output.exists())
            self.sample("new", dict(ROW, result="blocked"), dict(ROW, station=22))
            self.assertEqual(main(args), 1)
            report = output.read_bytes()
            self.assertEqual(json.loads(report)["field"], "result")
            self.assertEqual(main(args), 2)
            self.assertEqual(output.read_bytes(), report)

    def test_assembly_is_visible_when_carrier_and_outcome_are_identical(self):
        track = [[0, "R043/takeoff"], [13, "R061/turn_front"], [51, "R043/land"]]
        before = dict(ROW, variant="cells=2", clip="ref_043", result="done",
                      mix=dict(status="played", plan={"carrier": ["ref_043"]}, observed=track))
        self.sample("mountain-cells-60.jsonl", before)
        after = dict(before, mix=dict(before["mix"], observed=[track[0], [13, "R043/turn_front"], track[2]],
                                      status="fallback"))
        output = StringIO()
        with redirect_stdout(StringIO()):
            self.assertEqual(run([(self.folder, self.sample("trial", after))], output=output), 1)
        diff = json.loads(output.getvalue())
        self.assertEqual((diff["stage"], diff["field"], diff["frame"]), ("逐帧", "mix.observed", 13))
        after["mix"]["plan"] = {"carrier": ["ref_061"]}
        self.assertEqual(first_difference(changes(before, after)), ("选片", "mix.plan.carrier", None))

    def test_detailed_report(self):
        output = StringIO()
        with redirect_stdout(StringIO()):
            status = run([(self.sample("a", ROW), self.sample("b", dict(ROW, result="blocked")))], output=output)
        self.assertEqual(status, 1)
        self.assertEqual(json.loads(output.getvalue())["changes"]["result"], ["seek", "blocked"])


if __name__ == "__main__":
    unittest.main()
