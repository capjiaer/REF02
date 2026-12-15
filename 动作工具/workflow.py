"""Rebuild the REF02 source motion bank and rank transitions in an isolated folder.
Standard Python 3.10+ for this driver. Blender provides bpy, numpy and mathutils.
"""
import argparse
import hashlib
from io import BytesIO
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import mkdtemp
from urllib.request import urlopen
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
UAL = "https://raw.githubusercontent.com/tilakpatell/tilakverse-assets/85064399bbdacc0e8cc50807179490314bc4ff1c/quaternius/"
CMU = "https://raw.githubusercontent.com/Shriinivas/cmubvh/3bc9c75c481ac6e622f3c378369b293d8de9be45/"
SOURCES = {
    "UAL1.glb": (UAL+"universal-animation-library/Unreal-Godot/UAL1.glb", "d1cb4537efa4c06a953ca951e5935062f88c2580ac68e45045592d587bddb43d"),
    "UAL2.glb": (UAL+"universal-animation-library-2/Unreal-Godot/UAL2.glb", "ad3ae049c7d3d4846133b59dba6218fdabebe05d3aec646caef6665f6c540684"),
    "09_01.bvh": (CMU+"Sequence-001-009/09/Data/09_01.zip", "90641ccca814b9d8d59f63576a548bb5612477364462d142a9f741268fbe3b78"),
    "90_02.bvh": (CMU+"Sequence-086-094/90/Data/90_02.zip", "075f20e080f4ca6b197a0142bc39c772e6051345cab89169e3ce9b19b270f0bd"),
    "90_08.bvh": (CMU+"Sequence-086-094/90/Data/90_08.zip", "70f23145641083906f4a7f3d228ee19eb336a7152259718e5f6b7c47e2070b95"),
    "85_06.bvh": (CMU+"Sequence-081-085/85/Data/85_06.zip", "cb47c3f4dd2877d579b5e6d9a615ee7995de24dbfdb272027da8343759f7bd3a"),
}


def get_input(name, url, digest, local_dir):
    if local_dir:
        data = (local_dir / name).read_bytes()
    else:
        with urlopen(url, timeout=90) as response:
            data = response.read(26_000_000)
        if url.endswith(".zip"):
            with ZipFile(BytesIO(data)) as bundle:
                member, = [m for m in bundle.infolist()
                           if Path(m.filename).name.lower() == name and m.file_size < 4_000_000]
                data = bundle.read(member)
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Source SHA-256 mismatch: " + name)
    return data


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--blender", type=Path, default=Path("D:/Apps/Blender/blender.exe"))
    p.add_argument("--out", type=Path, help="Create this new empty directory for the run")
    group = p.add_mutually_exclusive_group()
    group.add_argument("--inputs", type=Path, help="Rebuild from six verified local source assets")
    group.add_argument("--download", action="store_true", help="Fetch the pinned inputs and rebuild")
    args = p.parse_args()
    if not args.blender.is_file():
        p.error("Set --blender to blender.exe")
    if args.out:
        output = args.out.resolve()
        output.mkdir(parents=True, exist_ok=False)
    else:
        output = Path(mkdtemp(prefix="ref02-build-"))
    print("Work directory", output, flush=True)
    target = output / "retarget"
    target.mkdir()

    def blender(tool):
        shutil.copyfile(HERE / tool, output / tool)
        cmd = [str(args.blender.resolve()), "-b", "--factory-startup", "--disable-autoexec",
               "-t", "3", "--python-exit-code", "2", "--python", str(output / tool)]
        subprocess.run(cmd, cwd=output, check=True)

    if args.inputs or args.download:
        shutil.copyfile(PROJECT.parent / "REF00-基础体" / "REF00.blend", output / "REF00.blend")
        for name, (url, digest) in SOURCES.items():
            (output / name).write_bytes(get_input(name, url, digest, args.inputs))
        for script in ("direct1.py", "direct2.py", "retarget.py"):
            blender(script)
    else:
        shutil.copyfile(PROJECT / "REF02.blend", target / "REF02.blend")
    blender("measure.py")
    shutil.copyfile(HERE / "analyze.py", output / "analyze.py")
    subprocess.run([sys.executable, str(output / "analyze.py")], cwd=output, check=True)
    print("Result", target, flush=True)


if __name__ == "__main__":
    main()
