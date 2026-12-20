extends RefCounted
## Join authoring reports are comparable to the terrain suite only with the
## same controller, motion data and physics backend. Fingerprint the
## additional proof scripts separately so ordinary sweeps stay independent.
const Terrain=preload("terrain_version.gd")
const PROBES:=["cell_stamp.gd","cell_atlas.gd","cell_playback.gd","cell_mesh.py"]

static func describe(actor) -> Dictionary:
    var version:=Terrain.describe(actor)
    var parts:=PackedStringArray([version.id])
    for name in PROBES:
        var digest:=FileAccess.get_sha256("res://../tests/"+name)
        assert(not digest.is_empty())
        parts.append(digest)
    return {"suite":version.id,"measure":"|".join(parts).sha256_text()}
