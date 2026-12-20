extends RefCounted
## Each playable input gets the same terrain matrix. The controller's
## ACTION_KEYS are checked by mountain.gd so a new trigger can't be missed.
## [display name, first key, horizontal direction, input pattern, shortcut]
const SideFlip=preload("res://library/side_flip.gd")
const COMMANDS:={
    "idle":["站立",0,0,"still","松键"],
    "walk":["步行",0,0,"walk","W"],
    "jog":["慢跑",0,0,"jog","Alt W"],
    "backstep":["倒走",0,0,"reverse","S"],
    "strafe_l":["向左横移",0,-1,"strafe","A"],
    "strafe_r":["向右横移",0,1,"strafe","D"],
    "diagonal_l":["左前斜行",0,-1,"walk","W A"],
    "diagonal_r":["右前斜行",0,1,"walk","W D"],
    "brake":["冲刺急停",0,0,"brake","冲刺松键"],
    "reverse":["冲刺反向",0,0,"turn_back","冲刺反按 S"],
    "run":["冲刺",0,0,"sprint","Shift W"],
    "duck":["半蹲前行",KEY_C,0,"walk","C W"],
    "crawl":["匍匐",KEY_Z,0,"walk","Z W"],
    "duck_l":["蹲姿左移",KEY_C,-1,"strafe","C A"],
    "duck_r":["蹲姿右移",KEY_C,1,"strafe","C D"],
    "crawl_back":["后退匍匐",KEY_Z,0,"reverse","Z S"],
    "crawl_l":["向左匍匐",KEY_Z,-1,"strafe","Z A"],
    "crawl_r":["向右匍匐",KEY_Z,1,"strafe","Z D"],
    "rise_duck":["半蹲起身",KEY_C,0,"low","C → C"],
    "rise_crawl":["趴下起身",KEY_Z,0,"prone","Z → Z"],
    "jump":["原地跳",KEY_SPACE,0,"jump","空格"],
    "leap":["跑跳",KEY_SPACE,0,"run","跑 → 空格"],
    "front":["前翻",KEY_Q,0,"turn","Q"],
    "back":["后翻",KEY_E,0,"turn","E"],
    "left":SideFlip.COMMANDS["left"],
    "right":SideFlip.COMMANDS["right"],
    "sprint_q":["冲刺前翻",KEY_Q,0,"run","跑 → Q"],
    "sprint_e":["冲刺后翻",KEY_E,0,"run","跑 → E"],
    "sprint_xl":SideFlip.COMMANDS["sprint_xl"],
    "sprint_x":SideFlip.COMMANDS["sprint_x"],
    "air_q":["跳接前翻",KEY_SPACE,0,"link","空格 → Q"],
    "air_e":["跳接后翻",KEY_SPACE,0,"link","空格 → E"],
    "leap_q":["跑跳接前翻",KEY_SPACE,0,"run_link","跑跳 → Q"],
    "leap_e":["跑跳接后翻",KEY_SPACE,0,"run_link","跑跳 → E"],
    "front_roll":["前翻接滚翻",KEY_Q,0,"roll_link","Q → V"],
    "sprint_v":["冲刺翻滚",KEY_V,0,"run","跑 → V"],
    "roll":["翻滚",KEY_V,0,"turn","V"],
    "low_roll":["潜行翻滚",KEY_V,0,"low","C → V"],
    "slide":["滑铲",KEY_N,0,"ground","N"],
    "step_l":["左闪步",KEY_J,-1,"ground","A J"],
    "step_r":["右闪步",KEY_J,1,"ground","D J"],
    "cart_l":["左侧手翻",KEY_Y,-1,"turn","A Y"],
    "cart_r":["右侧手翻",KEY_Y,1,"turn","D Y"],
    "series":["连翻",KEY_U,0,"turn","U"],
    "twist":["踢月转体",KEY_I,0,"turn","I"],
    "reach":["抓取",KEY_F,0,"grab","F"],
    "jump_f":["跳接抓取",KEY_SPACE,0,"grab_jump","空格 → F"],
    "wave":["挥手",KEY_G,0,"ground","G"],
    "dance":["节拍舞步",KEY_G,0,"shift","Shift G"],
}
# Both source floors, both travel directions, compound terrain, walls,
# and the corresponding control cases without a secondary obstruction.
const OPEN:=[10,8,13,1,2,3,4,5]
const CONFINED:=[11,12,9,6,7,14]
const LEDGES:=[16,17]
# First try opposing walls, a diagonal L and an oblique outer edge.
# Full angle coverage follows the map's Shift + key presets automatically.
const DIAGONALS:=[19,21,23,24,27,28]
const CORE:=[10,8,1,2,3,4,5,6,7,9,11,12]+DIAGONALS
const RESULT_NAMES:={
    "done":"完成","stationary":"原地翻","short":"短翻","braked":"落地收步","stopped":"停步",
    "blocked":"受阻","no_target":"无目标","unreachable":"够不到","seek":"转为试抓",
    "grip":"挂稳","mount":"登顶","fall":"接下落","impact":"碰撞收势","link_missed":"未接入"
}
# From a lip use the same keyboard commands as on the height field.
# Forward, inward and outward walks differ only in starting camera yaw.
# Bit 0 selects the other takeoff, bit 1 the turn/flight, bit 2 the landing.
# Always send the ordinary registered inputs, including both follow-up cases.
const COMPOSITIONS:={
    "front":["frontflip","scissor",[1,2,3,4,5,6,7]],
    "jump":["jump","local",[1,2,3,4,5,6,7]],
    "front_roll":["frontflip","scissor",[2]],
    "air_q":["jump","local",[4]]
}
# Additional vertex checks. Include floor, support changes, both corners
# and both follow-ups. Each tuple uses the same mask as COMPOSITIONS.
const PART_CAPTURES:=[
    [10,"front",2],[10,"jump",5],[10,"front_roll",2],[10,"air_q",4],
    [1,"front",6],[2,"front",4],[3,"front",2],[4,"front",3],[5,"front",5],
    [1,"jump",3],[2,"jump",2],[3,"jump",4],[4,"jump",1],[5,"jump",6],
    [8,"front",1],[13,"front",2],[8,"jump",5],[13,"jump",7],
    [6,"front",2],[7,"front",2],[9,"jump",2],[12,"front",3],
    [14,"jump",4],[20,"front",1],[21,"front",2],[23,"jump",3],
    [25,"front",4],[27,"jump",1],[28,"front",2],[31,"front",5]
]
const LEDGE_KEYS:=["walk","jump","duck","front","back","right"]
const FEET:=["idle","walk","run","duck","crawl","jog","backstep","strafe_l","strafe_r",
    "diagonal_l","diagonal_r","brake","reverse","duck_l","duck_r","crawl_back","crawl_l","crawl_r"]
const STEPS:=["walk","backstep","strafe_l","strafe_r","diagonal_l","diagonal_r","duck","duck_l","duck_r"]
# Only the ground phases of a single turn. Multi-stage vaults have
# more than one flight. A running entry can arrive between strides.
const PLANTED:=["front","back","left","right","front_roll","sprint_q","sprint_e","sprint_xl","sprint_x"]
const CROUCH:=["duck","duck_l","duck_r"]
const PRONE:=["crawl","crawl_back","crawl_l","crawl_r"]
const SMOKE:=["idle","walk","duck","crawl","run"]+["jump","front","back","left","right","roll","slide","cart_l","step_r","series"]
const CAPTURES:={
    1:["idle","strafe_l","diagonal_r","sprint_x","sprint_e","duck_l","duck_r","jog","rise_duck"],
    2:["walk","duck","back","run","left","sprint_xl"],
    3:["idle","walk","duck","crawl","run","roll","cart_l","leap","front_roll","leap_q","twist","series","sprint_e","backstep","diagonal_l"],
    4:["walk","duck","left","crawl_l","crawl_r","right","strafe_r","cart_r"],
    5:["idle","walk","duck","run","brake","reverse","wave","dance"],
    6:["right","sprint_xl","duck","duck_l","duck_r","slide","front","air_e","step_l","left","sprint_e"],
    7:["idle","rise_crawl","right","left","front","back","cart_l","crawl","step_l","air_q","air_e","leap_q","leap_e","sprint_e","sprint_xl","duck_l","duck_r"],
    8:["idle","back","series","roll","slide"],
    9:["air_e","right","step_l","sprint_xl"],
    10:["twist","series"],
    11:["step_l","sprint_e"],
    12:["jump","air_q","air_e"],
    13:["idle"],
    14:["twist","sprint_x","leap_q","leap_e"],
    16:["reach","jump_f"],
    17:["reach","jump_f"],
    18:["sprint_xl","step_r","air_e"],
    19:["sprint_xl","step_r","air_e","right"],
    20:["left","right"],
    21:["air_q","air_e","sprint_x","sprint_xl","left","right","crawl_l","crawl_r"],
    22:["twist"],
    23:["air_q","air_e","crawl_l","crawl_r"],
    24:["sprint_q","sprint_e","leap_q","leap_e"],
    25:["right","left","air_e","leap_e","back","sprint_e","sprint_xl","sprint_v","roll","slide","step_l"],
    26:["air_q","air_e","leap_q","leap_e","back","sprint_e","left","sprint_xl","step_l","cart_l"],
    27:["right","left","leap_q","leap_e","back","sprint_e","crawl_l","crawl_r"],
    28:["air_q","air_e","left","right","crawl","crawl_back","crawl_l","crawl_r","rise_crawl","duck_l","duck_r","roll","slide"],
    29:["sprint_x","sprint_xl","leap_e","air_e","back","sprint_e","duck","duck_l","duck_r","low_roll","right","step_r"],
    30:["air_q","duck_l","duck_r","crawl_r","crawl_l","crawl_back","rise_crawl","left","right","roll","low_roll","slide","step_l","cart_l"],
    31:["left","right","sprint_xl"]
}
# Seed, station, inputs. Include grazing the end of a wall, turning
# diagonally into a corner and jumping with one's back to both walls.
const AIR_INPUTS:=["air_q","air_e","leap_q","leap_e"]
const SIDE_INPUTS:=SideFlip.INPUTS
const AIR_AND_SIDE:=AIR_INPUTS+SIDE_INPUTS
# A small reproducible cross-section. Kept separate from the published grid.
const PILOT:={
    10:SIDE_INPUTS,21:["front","left","right"],23:["back"],
    25:["left","right"],27:["left","right","slide"],28:["left","right","slide"],
    31:["sprint_x"],32:["idle","jog","backstep","crawl_back","crawl_r","right","sprint_x","front_roll","air_q"]
}
const NEARBY_CAPTURES:=[
    [42013,6,AIR_AND_SIDE],[42013,18,AIR_INPUTS],[42013,21,AIR_INPUTS],
    [42013,26,AIR_INPUTS],[42013,27,AIR_INPUTS],[42013,28,AIR_INPUTS],
    [42013,29,AIR_AND_SIDE],[42013,30,AIR_INPUTS],[87231,28,AIR_INPUTS]
]

# Also skin handoffs that change support or meet a wall on touchdown.
# [setting, choice, station, input, expected outcome, accepted takes]
# The running take used to pass its first pose and fail the swept pair
# at 165 and 180 cm. Keep it in both the per-height and mesh passes.
const DIAGONAL_ENTRY:=["side","local",31,"sprint_x","stationary",["run_sideflip"]]
const CHOICE_CAPTURES:=[
    ["front","scissor",6,"front","done",["ref_061","ref_061_r"]],
    ["front","scissor",8,"front","done",["ref_061","ref_061_r"]],
    ["back","local",23,"sprint_e","braked",["run_backflip"]],
    ["side","local",1,"sprint_xl","done",["run_sideflip_left"]],
    ["side","local",6,"right","stationary",["sideflip"]],
    ["side","local",23,"sprint_xl","stationary",["run_sideflip_left"]],
    ["side","local",25,"sprint_x","stationary",["run_sideflip"]],
    ["side","local",26,"left","done",["sideflip_left"]],
    ["side","local",27,"left","stationary",["sideflip_left"]],
    ["side","auto",6,"sprint_x","stationary",["run_sideflip"]],
    DIAGONAL_ENTRY
]
# Alternate takes are checked one preference at a time against the same
# lanes. A newly exposed choice needs an input which really exercises it.
const SETTINGS:={
    "response":["brake","reverse"], "direction":["strafe_l","backstep"],
    "run":["run","leap"], "starts":["run","brake"], "jog":["jog"],
    "walk":["walk"], "strafe":["strafe_l","strafe_r","backstep"], "idle":["idle"],
    "front":["front","sprint_q"], "back":["back","sprint_e"],
    "side":SIDE_INPUTS, "roll":["roll","sprint_v"],
    "dodge":["step_l","step_r"], "jump":["jump"], "air":["air_q","air_e"],
    "links":["sprint_q","sprint_x"], "duck":["rise_duck"], "sneak":["duck","duck_l"],
    "prone":["rise_crawl"], "crawl":["crawl","crawl_back"], "turn":["reverse"]
}

static func uses_hands(name:String) -> bool:
    return name in ["reach","jump_f"]
