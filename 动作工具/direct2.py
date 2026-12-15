import bpy,math,json
from pathlib import Path
from mathutils import Vector
base=Path(__file__).parent
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.render.fps=30
bpy.ops.import_scene.gltf(filepath=str(base/'UAL2.glb'))
s=next(o for o in sc.objects if o.type=='ARMATURE')
print('scale',s.scale)
def compact(v):return [round(x,8) for x in v]
data={'rest':{b.name:[compact(b.head_local),compact(b.matrix_local.to_quaternion()),b.parent.name if b.parent else None] for b in s.data.bones},'acts':{}}
for act in ["ClimbUp_1m","ClimbUp_2m","DoubleJump","GetOffWall_2m","JogToFlip","NinjaJump_Double","NinjaJump_Idle_Loop","NinjaJump_Land","NinjaJump_Start","SafetyVault","Slide_Exit","Slide_Loop","Slide_Start","StepUp","Turn180_L","Turn180_R","Walk_Bwd_L_Loop","Walk_Bwd_Loop","Walk_Bwd_R_Loop","Walk_Fwd_L_Loop","Walk_Fwd_Loop","Walk_Fwd_R_Loop","Walk_L_Loop","Walk_R_Loop","WallRun_Jump_L","WallRun_Jump_R","WallRun_L_Loop","WallRun_R_Loop"]:
    a=bpy.data.actions[act]
    lo,hi=map(round,a.frame_range)
    s.animation_data.action=a
    s.animation_data.action_slot=a.slots[0]
    seq=[]
    print(act,lo,hi)
    for i in range(lo,hi+1):
        sc.frame_set(i)
        pose={b.name:[compact(b.head),compact(b.matrix.to_quaternion())] for b in s.pose.bones}
        seq.append(pose)
    data['acts'][act]=seq
(base/'park2.json').write_text(json.dumps(data,ensure_ascii=True))
print('file', (base/'park2.json').stat().st_size)
