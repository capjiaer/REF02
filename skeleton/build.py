"""Build with Blender in background mode. All paths resolve from this file."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy
from body import Body, PROFILES
from rig import reset, make_rig, save_bones

args = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
keys = [k for k in args if not k.startswith('-')] or list(PROFILES)
for key in keys:
    reset()
    body = Body(key)
    rig = make_rig(body)
    if '--motions-only' not in args:
        save_bones(body, rig)
    if '--bones-only' not in args:
        from body import LIBRARY
        from bake import bake
        path = LIBRARY/'creatures'/'humanoid'/(body.key+'.glb')
        if '--motions-only' not in args:
            from export import build_model
            path = build_model(body, rig)
        bake(body,path,verify='--verify' in args)

if '--bones-only' not in args:
    from catalogue import write_registry
    write_registry()
