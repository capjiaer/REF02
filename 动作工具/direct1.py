import bpy,math,json
from pathlib import Path
from mathutils import Vector
base=Path(__file__).parent
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.render.fps=30
bpy.ops.import_scene.gltf(filepath=str(base/'UAL1.glb'))
s=next(o for o in sc.objects if o.type=='ARMATURE')
print('scale',s.scale)
def compact(v):return [round(x,8) for x in v]
data={'rest':{b.name:[compact(b.head_local),compact(b.matrix_local.to_quaternion()),b.parent.name if b.parent else None] for b in s.data.bones},'acts':{}}
for act in ["Idle_Loop","Idle_LookAround_Loop","BackFlip","Climb_Down_Loop","Climb_Enter","Climb_Exit","Climb_Idle_Loop","Climb_Left_Loop","Climb_Right_Loop","Climb_Up_Loop","ClimbLedge","Crawl_Bwd_Loop","Crawl_Enter","Crawl_Exit","Crawl_Fwd_Loop","Crawl_Idle_Loop","Crawl_Left_Loop","Crawl_Right_Loop","Crouch_Bwd_Loop","Crouch_Enter","Crouch_Exit","Crouch_Fwd_Loop","Crouch_Idle_Loop","Crouch_Left_Loop","Crouch_Right_Loop","Dodge_Left","Dodge_Right","Sprint_Enter","Sprint_Exit","Sprint_Loop","Roll","Turn90_L","Turn90_R","Jump_Start","Jump_Land","Jump_Loop","Jog_Fwd_Loop","Jog_Fwd_LeanL_Loop","Jog_Fwd_LeanR_Loop","Dance_Loop"]:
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
(base/'park1.json').write_text(json.dumps(data,ensure_ascii=True))
print('file', (base/'park1.json').stat().st_size)
