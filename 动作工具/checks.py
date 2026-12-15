"""Run the same checks as the REF02 motion lab without touching player slots."""
from pathlib import Path
from tempfile import mkdtemp
import argparse
import os
import shutil
import subprocess

ROOT = Path(__file__).resolve().parent.parent / "Godot"
CHECKS = {
    "verify": "LIBRARY ERRORS 0",
    "controls": "FAILURES 0",
    "obstacles": "FAILURES 0",
    "flow_edges": "FAILURES 0",
    "terrain": "FAILURES 0",
    "air_links": "FAILURES 0",
    "outer_edges": "FAILURES 0",
    "jump_flip": "FAILURES 0",
    "jump_skin": "FAILURES 0",
    "grades": "FAILURES 0",
    "cartwheel": "FAILURES 0",
    "sneak_roll": "FAILURES 0",
    "wall_limits": "FAILURES 0",
    "clearance": "FAILURES 0",
    "clearance_skin": "FAILURES 0",
    "back_skin": "FAILURES 0",
    "sneak_skin": "FAILURES 0",
    "playtest": "TEST END []",
    "acceptance": "FAILURES 0",
    "handoff": "HANDOFF FAIL 0",
    "runthrough": "FAILURES 0",
    "handoff_heights": "FAILURES 0",
}


def default_godot():
    override = os.getenv("GODOT_BIN")
    if override:
        return Path(shutil.which(override) or override).expanduser()
    local = Path("D:/Apps/Godot/Godot_v4.8-stable_win64_console.exe")
    if local.is_file():
        return local
    for name in ("godot48", "godot4", "godot"):
        found = shutil.which(name)
        if found:
            return Path(found)
    return local


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", type=Path, default=default_godot())
    parser.add_argument("--full", action="store_true", help="Run all sizes, transitions and speeds")
    parser.add_argument("--only", nargs="+", choices=tuple(CHECKS))
    args = parser.parse_args()
    if not args.godot.is_file():
        parser.error("Set GODOT_BIN or --godot to your Godot 4.8 executable")
    output = Path(mkdtemp(prefix="ref02-checks-"))
    print("Logs", output, flush=True)
    checks = args.only or [k for k in CHECKS if k != "handoff_heights" or args.full]
    errors = []
    for test in checks:
        log = output / (test + ".log")
        cmd = [str(args.godot.resolve()), "--headless", "--path", ".", "--fixed-fps", "60",
               "--quit-after", "70000", "--log-file", str(log),
               "--script", "res://library/tools/" + test + ".gd", "--", "--test"]
        if not args.full and test in ["handoff", "acceptance", "runthrough", "clearance", "clearance_skin", "terrain", "wall_limits", "air_links", "outer_edges", "jump_flip", "jump_skin", "grades", "cartwheel", "back_skin"]:
            cmd.append("--quick")
        run = subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        text = run.stdout.decode("utf-8", errors="replace")
        passed = run.returncode == 0 and CHECKS[test] in text and "ERROR:" not in text
        print("PASS" if passed else "FAIL", test, flush=True)
        if not passed:
            errors.append(test)
            print(text[-1200:], flush=True)
    if errors:
        raise SystemExit("Failed: " + ", ".join(errors))


if __name__ == "__main__":
    main()
