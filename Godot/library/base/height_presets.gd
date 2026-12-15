extends Resource
# Shared motion data, independent baselines. A 168 cm reference uses the
# closest calibration row, and can still have its own per-actor tuning.
@export var rows: Dictionary

func at_height(h: float) -> Dictionary:
    var cm:=120+15*clampi(roundi((h*100-120.0)/15),0,4)
    return rows[str(cm)]
