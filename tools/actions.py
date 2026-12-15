"""Reattach baked glTF actions to copies of the editable Blender bodies.

Asset inputs and the Godot project are read-only here. The armature object's
motion is a preview of the inspector path, separate from the bone curves.
"""
from pathlib import Path
from hashlib import sha256
import json
import math
import tempfile
from datetime import datetime

import bpy
import numpy as np
from mathutils import Quaternion

ROOT=Path(__file__).resolve().parents[1]
LIB=ROOT/'godot'/'library'
MOTIONS=LIB/'motions'
OUT=ROOT/'build'/'actions'
FPS=60
ROOT_GROUP='检视位移'
REC=json.loads((MOTIONS/'humanoid.json').read_bytes())


def armature():
    rigs=[o for o in bpy.context.scene.objects if o.type=='ARMATURE']
    assert len(rigs)==1, 'Expected one armature'
    return rigs[0]


def bind(rig):
    return {b.name:np.asarray(b.matrix_local).copy() for b in rig.data.bones}


def select(rig,action):
    ad=rig.animation_data_create()
    ad.use_nla=False
    ad.action=action
    assert len(action.slots)==1
    ad.action_slot=action.slots[0]


def poses(rig,key,order):
    info=REC[key]
    last=info['frames']-1
    select(rig,bpy.data.actions[key])
    checks=sorted({0,last//2,last,*[f for label,f in info['markers']]})
    result={}
    for frame in checks:
        assert 0<=frame<=last,(key,frame,last)
        bpy.context.scene.frame_set(frame)
        result[frame]=np.array([rig.pose.bones[n].matrix for n in order],dtype=np.float32)
    return result


def import_actions(bound,bundle):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps=FPS
    status=bpy.ops.import_scene.gltf(filepath=str(bound),bone_heuristic='BLENDER')
    assert 'FINISHED' in status
    rig=armature()
    rest=bind(rig)
    assert set(bpy.data.actions.keys())==set(REC)
    samples={}
    for key,info in REC.items():
        a=bpy.data.actions[key]
        assert np.allclose(a.frame_range,(0,info['frames']-1),atol=.0001),key
        samples[key]=poses(rig,key,rest)
    bpy.data.libraries.write(str(bundle),set(bpy.data.actions),fake_user=True,compress=True)
    return rest,samples


def path_for(key,info,paths):
    # Match the Godot inspector before floor contact and model offsets.
    n=info['frames']
    assert n==round(FPS*info['seconds'])+1
    assert (key in paths)==info['requires_path']
    t=np.arange(n,dtype=float)/FPS
    xyz=np.asarray(paths.get(key,np.zeros((n,3))),float)
    assert xyz.shape==(n,3) and np.isfinite(xyz).all()
    if key.endswith('_air') and 'jump' in key:
        xyz[:,1]+=4.905*t*(info['seconds']-t)
    if info['speed']:
        axis=info.get('travel_axis',info.get('preview_axis',[0.,0.,-1. if key=='crawl_back' else 1.]))
        xyz+=np.asarray(axis)*t[:,None]*info['speed']
    # The glTF convention Y up, +Z forward becomes Z up, -Y forward.
    loc=xyz[:,[0,2,1]]*np.array([1.,-1.,1.])
    u=t/info['seconds']
    yaw=math.radians(info.get('yaw_degrees',0.))*u*u*(3.-2.*u)
    quat=np.zeros((n,4))
    quat[:,0],quat[:,3]=np.cos(yaw*.5),np.sin(yaw*.5)
    return loc,quat


def add_curves(rig,a,prop,array):
    n=len(array)
    for index,column in enumerate(array.T):
        fc=a.fcurve_ensure_for_datablock(rig,prop,index=index,group_name=ROOT_GROUP)
        assert not len(fc.keyframe_points)
        fc.keyframe_points.add(n)
        values=np.column_stack((np.arange(n),column)).astype(np.float32).ravel()
        fc.keyframe_points.foreach_set('co',values)
        for pt in fc.keyframe_points:
            pt.interpolation='LINEAR'
        fc.update()


def annotate(rig,profile,paths):
    for key,info in REC.items():
        a=bpy.data.actions[key]
        select(rig,a)
        a.use_fake_user=True
        a.use_frame_range=True
        a.frame_range=(0,info['frames']-1)
        a.use_cyclic=info['loop']
        a['motion_id']=key
        a['profile']=profile
        a['take']=info['source']
        a['title']=info['title']
        a['code']=info['code']
        a['command']=info['command']
        a['preferred']=info['preferred']
        if info.get('compare'):
            a['compare']=REC[info['compare']]['code']
        if info.get('ref_take'):
            a['ref_take']=info['ref_take']
        for label,frame in info['markers']:
            a.pose_markers.new(label).frame=frame
        loc,quat=path_for(key,info,paths)
        add_curves(rig,a,'location',loc)
        add_curves(rig,a,'rotation_quaternion',quat)
        a.asset_mark()
        a.asset_data.description=' · '.join([info['code'],info['title'],info['command'],info['source']])
        for tag in (profile,info['code'],info['group'],info['title']):
            a.asset_data.tags.new(tag)


def layout(rig):
    scene=bpy.context.scene
    scene.frame_start=0
    scene.frame_end=REC['idle']['frames']-1
    select(rig,bpy.data.actions['idle'])
    bpy.context.view_layer.objects.active=rig
    rig.select_set(True)
    scene.frame_set(0)
    for area in bpy.context.screen.areas:
        if area.type=='DOPESHEET_EDITOR':
            area.ui_type='DOPESHEET'
            area.spaces.active.mode='ACTION'
            area.spaces.active.show_pose_markers=True
        elif area.type=='VIEW_3D':
            view=area.spaces.active
            view.overlay.show_bones=False
            view.overlay.show_cursor=False
            view.overlay.show_outline_selected=False
            v=view.region_3d
            v.view_rotation=Quaternion((0.,0.,1.),-.44)@Quaternion((1.,0.,0.),math.pi*.475)
            v.view_location=(0.,0.,.955)
            v.view_perspective='ORTHO'
            v.view_distance=3.25
    text=bpy.data.texts.new('动作库 · 使用说明')
    text.write('本文件是可编辑的工作副本。改动前请另存为新工程。\\n'
               '在底部动作编辑器选择英文动作名，按空格播放。对照同目录的动作索引。\\n'
               '时间轴为每秒 60 帧，从第 0 帧开始。切动作后按索引修改播放结束帧。\\n'
               '骨骼曲线保存人体及附加骨姿势。物体曲线组「检视位移」保存单段预览轨迹。\\n'
               '在游戏中位移由控制器执行。请勿把物体曲线重复烘焙到骨盆。\\n'
               '动作来源、署名与许可见原项目 godot/素材鸣谢.md。\\n')


def make(profile,tmp):
    model=ROOT/'skeleton'/'blend'/'models'/(profile+'.blend')
    bound=ROOT/'build'/'bound'/(profile+'.glb')
    paths=json.loads((MOTIONS/(profile+'.paths.json')).read_bytes())
    bundle=tmp/(profile+'-curves.blend')
    rest,expected=import_actions(bound,bundle)
    bpy.ops.wm.open_mainfile(filepath=str(model),load_ui=True)
    rig=armature()
    assert rig['profile']==profile and not bpy.data.actions.keys(), 'Expected a clean native rig'
    original=bind(rig)
    assert set(original)==set(rest)
    gap=max(float(np.max(np.abs(rest[n]-original[n]))) for n in rest)
    assert gap<.00002,(profile,'rest mismatch',gap)
    with bpy.data.libraries.load(str(bundle),link=False) as (src,dst):
        dst.actions=list(src.actions)
    assert set(bpy.data.actions.keys())==set(REC)
    bpy.context.scene.render.fps=FPS
    rig.rotation_mode='QUATERNION'
    rig['motion_sha256']=sha256(bound.read_bytes()).hexdigest()
    annotate(rig,profile,paths)
    layout(rig)
    path=tmp/(profile+'.blend')
    bpy.ops.wm.save_as_mainfile(filepath=str(path),compress=True)
    # Check slot assignment, curve evaluation and asset persistence after reopening.
    bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=True)
    rig=armature()
    assert bpy.context.scene.render.fps==FPS and rig.animation_data.action.name=='idle'
    assert set(bpy.data.actions.keys())==set(REC)
    assert not bpy.data.libraries
    for image in bpy.data.images:
        if image.type=='IMAGE' and image.source=='FILE':
            assert image.packed_file,(profile,'unpacked texture',image.name)
    assert any(area.type=='DOPESHEET_EDITOR' and area.spaces.active.mode=='ACTION'
               for area in bpy.context.screen.areas)
    delta=0.
    count=0
    for key,info in REC.items():
        action=bpy.data.actions[key]
        assert action.asset_data and action.use_fake_user and action['profile']==profile
        assert all(action[prop]==info[prop] for prop in ('code','command','title','preferred')),key
        assert [[mark.name,mark.frame] for mark in action.pose_markers]==info['markers'],key
        result=poses(rig,key,rest)
        loc,quat=path_for(key,info,paths)
        for frame,bones in result.items():
            delta=max(delta,float(np.max(np.abs(bones-expected[key][frame]))))
            count+=1
            bpy.context.scene.frame_set(frame)
            assert np.allclose(np.asarray(rig.location),loc[frame],atol=1.e-5),(key,frame)
            assert np.allclose(np.asarray(rig.rotation_quaternion),quat[frame],atol=1.e-5),(key,frame)
    assert delta<.0001,(profile,'retarget deviation',delta)
    result=dict(profile=profile,actions=len(REC),bones=len(rest),sampled_frames=count,
                maximum_pose_matrix_error=delta,maximum_rest_matrix_error=gap,
                motion_sha256=rig['motion_sha256'],model_sha256=sha256(model.read_bytes()).hexdigest(),
                path_sha256=sha256((MOTIONS/(profile+'.paths.json')).read_bytes()).hexdigest(),
                catalog_sha256=sha256((MOTIONS/'humanoid.json').read_bytes()).hexdigest(),
                file_sha256=sha256(path.read_bytes()).hexdigest())
    print('ACTIONS_OK',profile,len(REC),'actions,',count,'samples, error',round(delta,8),flush=True)
    return result


def write_index(tmp,registry):
    lines=['# Blender 动作索引','',
           '  ·  '.join(f"[{registry['profiles'][p]['name']}]({p}.blend)" for p in registry['order']),
           '',f'每个工作副本含 {len(REC)} 个动作，按每秒 {FPS} 帧制作。'
           '默认选中站立呼吸。先另存一份，再在底部动作编辑器搜索英文名，按空格播放。'
           '从第 0 帧开始，按表中末帧设置结束时间。表中标记也写入了动作本身。',
           '', '「检视位移」是骨架物体的预览曲线。它负责步态位移、空中高度、转身朝向和整段翻越路径。'
           '在游戏中由 Godot 控制器处理的输入、斜向运动、接触修正、表情和混合不会写入此副本。'
           '包含移动和转向的片段如需原地查看，可在曲线编辑器中停用该组，并将物体的位置和旋转清零。'
           '动画曲线以同一套静止骨骼为基准，跨体型使用前应重新适配。','',
           '[动作与验证](../../docs/动作与验证.md) · [来源与许可](../../godot/素材鸣谢.md) · [核验数据](validation.json)']
    for group in dict.fromkeys(info['group'] for info in REC.values()):
        lines+=['',f'## {group}','','| 编号 | 动作 | Action | 末帧 | 标记 | 触发方式 | 来源 |','| --- | --- | --- | ---: | --- | --- | --- |']
        for key,row in REC.items():
            if row['group']!=group:
                continue
            marks='、'.join(f'{title} {frame}' for title,frame in row['markers']) or '—'
            lines.append(f"| {row['code']} | {row['title']} | `{key}` | {row['frames']-1} | {marks} | {row['command']} | {row['source']} |")
    (tmp/'动作索引.md').write_text('\n'.join(lines)+'\n',encoding='utf8')


def main():
    registry=json.loads((LIB/'creatures/index.json').read_bytes())
    OUT.mkdir(parents=True,exist_ok=True)
    prior=OUT/'validation.json'
    previous=json.loads(prior.read_bytes()) if prior.exists() else []
    hashes={r['profile']:r['file_sha256'] for r in previous}
    with tempfile.TemporaryDirectory(prefix='bake-',dir=OUT) as folder:
        tmp=Path(folder)
        results=[make(key,tmp) for key in registry['order']]
        write_index(tmp,registry)
        (tmp/'validation.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf8')
        # Keep edits if a user chose to work directly in a generated copy.
        for key in registry['order']:
            dest=OUT/(key+'.blend')
            if dest.is_file() and sha256(dest.read_bytes()).hexdigest()!=hashes.get(key):
                saved=dest.with_name(key+datetime.now().strftime('-%Y%m%d-%H%M%S-%f')+'.blend')
                dest.rename(saved)
                print('PRESERVED',saved,flush=True)
            (tmp/dest.name).replace(dest)
        (tmp/'动作索引.md').replace(OUT/'动作索引.md')
        (tmp/'validation.json').replace(prior)
    print('BLENDER_LIBRARY_OK',len(results),'profiles',len(REC),'actions each',flush=True)


if __name__=='__main__':
    main()
