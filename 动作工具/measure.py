"""Evaluate contacts on the actual deformed Blender mesh. Do not measure
distances on the original CMU performer, whose limbs and rest axes differ."""
from pathlib import Path
import bpy,json
import numpy as np
folder=Path(__file__).resolve().parent
out=folder/'retarget'
bpy.ops.wm.open_mainfile(filepath=str(out/'REF02.blend'),load_ui=False,use_scripts=False)
rig=bpy.data.objects['REF00_Rig']
body=bpy.data.objects['Body']
scene=bpy.context.scene
bones=rig.pose.bones
pts=np.array([tuple(v.co) for v in body.data.vertices])
feet=[np.where((pts[:,0]*a>0)&(pts[:,2]<.125))[0] for a in (1,-1)]
arms=[]
for side in ('l','r'):
    n='hand_'+side
    groups={body.vertex_groups[obj.name].index for obj in [bones[n]]+list(bones[n].children_recursive) if obj.name in body.vertex_groups}
    arms.append([v.index for v in body.data.vertices if sum(w.weight for w in v.groups if w.group in groups)>.6])
names=['pelvis','spine_03','Head','thigh_l','calf_l','foot_l','ball_l','thigh_r','calf_r','foot_r','ball_r','upperarm_l','lowerarm_l','hand_l','upperarm_r','lowerarm_r','hand_r']
track={}
dg=bpy.context.evaluated_depsgraph_get()
for action in bpy.data.actions:
    a=rig.animation_data
    a.action=action
    a.action_slot=action.slots[0]
    frames=[]
    for i in range(int(action.frame_range[1])+1):
        scene.frame_set(i)
        bpy.context.view_layer.update()
        ev=body.evaluated_get(dg)
        x=np.empty(len(ev.data.vertices)*3,dtype=np.float32)
        ev.data.vertices.foreach_get('co',x)
        x=x.reshape(-1,3)
        d={n:[round(y,6) for y in bones[n].head] for n in names}
        d['joint_q']={n:[round(y,7) for y in bones[n].rotation_quaternion] for n in names}
        d['sole']=[float(x[g,2].min()) for g in feet]
        d['palm']=[float(x[g,2].min()) for g in arms]
        d['mesh']=[float(x[:,2].min()),float(x[:,2].max())]
        frames.append(d)
    key=action.name.removesuffix('_Loop')
    track[key]=frames
(out/'tracks.json').write_text(json.dumps(track))
print('clips:',len(track))
print('stride feet:',[[round(t*1000) for t in f['sole']] for f in track['Sprint']])
print('takeoff feet:',[[round(t*1000) for t in f['sole']] for f in track['JogToFlip'][:8]])
