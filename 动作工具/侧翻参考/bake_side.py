"""Standalone reference render for the 144 side flip, not a gameplay asset.
Run with Blender on an isolated copy of the REF00 bind file. The source is a
120 Hz optical capture, resampled at 60 Hz for the side-by-side comparison.
"""
from pathlib import Path
import bpy, sys, math
from mathutils import Vector, Quaternion, Matrix
folder=Path(__file__).resolve().parent
sys.path.insert(0,str(folder))
from read_motion import motion
import numpy as np
ARG = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
bind=Path(ARG[0]) if ARG else folder.parents[2]/"REF00-基础体"/"REF00.blend"
source=Path(ARG[1]) if len(ARG)>1 else folder/"side144.pkl"
clip=Path(ARG[2]) if len(ARG)>2 else folder/"Side144.glb"
p,r,j,unused=motion(source)
bpy.ops.wm.open_mainfile(filepath=str(bind),load_ui=False,use_scripts=False)
rig=bpy.data.objects['REF00_Rig']
body=bpy.data.objects['Body']
scene=bpy.context.scene
scene.render.fps=60
scene.render.fps_base=1
B=rig.data.bones
P=rig.pose.bones
parents={b.name:(b.parent.name if b.parent else None) for b in B}
T={b.name:b.matrix_local.to_quaternion() for b in B}
H={b.name:b.head_local.copy() for b in B}
R={n:T[par].inverted()@T[n] if par else T[n] for n,par in parents.items()}
O={n:T[par].inverted()@(H[n]-H[par]) if par else H[n] for n,par in parents.items()}
bone_names=[b.name for b in B]
for pb in P:pb.rotation_mode='QUATERNION'
def fk(q,hip):
    h={'root':H['root'],'pelvis':hip}
    for n in bone_names[2:]:
        par=parents[n]
        h[n]=h[par]+q[par]@O[n]
    return h
def basis(q):
    return {n: (R[n].inverted() @ (q[par].inverted()@q[n] if par else q[n])).normalized() for n,par in parents.items()}
def apply(q,hip):
    for n,rot in q.items():P[n].rotation_quaternion=rot
    P['pelvis'].location=T['pelvis'].inverted()@(hip-H['pelvis'])
    bpy.context.view_layer.update()
def coords():
    dep=bpy.context.evaluated_depsgraph_get()
    ev=body.evaluated_get(dep)
    z=np.empty(len(ev.data.vertices)*3,dtype=np.float32)
    ev.data.vertices.foreach_get('co',z)
    return z.reshape(-1,3)

X,Y,Z=[Vector(a) for a in ((1,0,0),(0,1,0),(0,0,1))]
yaw90=Quaternion(Z,math.pi/2)
def Q(q):
    return Quaternion((q[3],q[0],q[1],q[2])).normalized()

# PARC MS bodies in depth-first order. Map rotations into the bind frame,
# sharing torso rotation across three spine bones and the head over the neck.
ancestor=[-1,0,1,1,3,4,1,6,7,0,9,10,0,12,13]
def frame(i):
    g=[Q(r[i])]
    for n in range(1,15):g.append(g[ancestor[n]]@Q(j[i,n-1]))
    q={'root':T['root']}
    for n,base in [('pelvis',g[0]),('spine_01',g[0].slerp(g[1],.32)),('spine_02',g[0].slerp(g[1],.65)),('spine_03',g[1]),('neck_01',g[1].slerp(g[2],.46)),('Head',g[2])]:
        q[n]=base@yaw90@T[n]
    for side,num,arm,leg in [('r',-1,3,9),('l',1,6,12)]:
        q['clavicle_'+side]=g[1]@yaw90@T['clavicle_'+side]
        for k,part,next_name in [(0,'upperarm_','lowerarm_'),(1,'lowerarm_','hand_'),(2,'hand_','middle_01_')]:
            n=part+side
            actual=(T[n]@O[next_name+side]).normalized()
            align=actual.rotation_difference(Vector((num,0,0)))
            q[n]=g[arm+k]@yaw90@align@T[n]
        for k,part in [(0,'thigh_'),(1,'calf_'),(2,'foot_'),(2,'ball_')]:
            n=part+side
            q[n]=g[leg+k]@T[n]
    for n in bone_names[1:]:
        if n in q:continue
        local=R[n]
        if any(n.startswith(key) for key in ('index','middle','ring','pinky','thumb')):
            local=local@Quaternion(X,math.radians(-9.))
        q[n]=q[parents[n]]@local
    height=Vector(p[i])
    height.x-=float(p[begin,0])
    height.y-=float(p[begin,1])
    apply(basis(q),height)
    bottom=float(coords()[:,2].min())
    return basis(q),height,bottom

begin,end=448,736
indices=list(range(begin,end+1,2))
frames=[frame(i) for i in indices]
d0=frames[indices.index(582)][2]
d1=frames[indices.index(658)][2]
poses=[]
prev=None
for idx,(b,h,low) in zip(indices,frames):
    if idx<=582 or idx>=658:h.z-=low
    else:
        blend=(idx-582)/76.
        h.z-=min(low,d0*(1.-blend)+d1*blend)
    if prev:
        for n in b:b[n].make_compatible(prev[n])
    poses.append((b,h))
    prev=b
    if idx%20==0:
        apply(b,h)
        pts=coords()
        print('POSE',idx, [round(float(x),3) for x in [h.x,h.y,h.z,pts[:,2].min(),pts[:,2].max()]])

ad=rig.animation_data_create()
name='Side144'
a=bpy.data.actions.new(name)
a.use_fake_user=True
a['source']='YaojieShen / hhtools_parkour_mocap, 144 side flip • Apache-2.0 • adapted for REF02'
slot=a.slots.new('OBJECT',rig.name)
cb=a.layers.new('Motion').strips.new(type='KEYFRAME').channelbags.new(slot)
def keys(joint,prop,vals):
    path=P[joint].path_from_id(prop)
    for axis,col in enumerate(zip(*vals)):
        fc=cb.fcurves.new(path,index=axis,group_name=joint)
        fc.keyframe_points.add(len(col))
        fc.keyframe_points.foreach_set('co',[v for pair in enumerate(col) for v in pair])
        for key in fc.keyframe_points:key.interpolation='LINEAR'
        fc.update()
keys('pelvis','location',[T['pelvis'].inverted()@(h-H['pelvis']) for b,h in poses])
for n in bone_names:keys(n,'rotation_quaternion',[b[n] for b,h in poses])
scene.frame_start=0
scene.frame_end=len(poses)-1
ad.action=a
ad.action_slot=slot
scene.frame_set(0)
rig['motion_source']=a['source']
scene.unit_settings.system='METRIC'
bpy.ops.export_scene.gltf(filepath=str(clip),export_format='GLB',export_animations=True,export_animation_mode='ACTIONS',export_force_sampling=True,export_frame_range=False,export_skins=True,export_rest_position_armature=True,export_yup=True,export_optimize_animation_size=True)
print('REFERENCE',name,len(poses),clip.stat().st_size,flush=True)
