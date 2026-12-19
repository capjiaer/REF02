extends RefCounted
## Shared identity of the X family. Pairs use camera left, then right.
## The baked catalogue remains authoritative for frames and provenance.
const INTENT:="sideflip"
const FAMILY:=&"Aerial"
const KEY:=KEY_X
const COMPANY:=[&"ref_058",&"ref_059"]
const STAND:=[&"sideflip_left",&"sideflip"]
const RUN:=[&"run_sideflip_left",&"run_sideflip"]
const LOCAL:=STAND+RUN
const TAKES:=COMPANY+LOCAL
const MENU:=["side","侧空翻","X · A/D 选边",
    ["auto","随朝向","默认跑酷，L 保持朝向且未冲刺时用公司版。"],
    ["local","跑酷","跑酷 144 · 左右和助跑分别选片，横向受阻可原地翻。"],
    ["company","公司腾空","R058 / R059 · CMU 90_08，松键记住左右。快速响应缩短起跳，腾空对齐后翻，窄处可短翻或原地翻。"]]
const COMMANDS:={
    "left":["左侧翻",KEY,-1,"turn","A X"],
    "right":["右侧翻",KEY,1,"turn","D X"],
    "sprint_xl":["冲刺左侧翻",KEY,-1,"run","跑 → A X"],
    "sprint_x":["冲刺右侧翻",KEY,1,"run","跑 → D X"]
}
const INPUTS:=["left","right","sprint_x","sprint_xl"]
# The first four modes keep their existing indices, including free facing.
const PREVIEWS:=["向右","向左","助跑向右","保持朝向","助跑向左"]
const EXAMPLES:=["right","left","sprint_x","right","sprint_xl"]
const KEEP_FACING:=3

static func index(side:int) -> int:
    return 0 if side<0 else 1

static func direction(clip:StringName) -> int:
    var slot:=TAKES.find(clip)
    if slot<0:return 0
    return -1 if slot%2==0 else 1

static func plant_foot(clip:StringName) -> int:
    # Only company takes use the shortened transition with a locked foot.
    return COMPANY.find(clip)
