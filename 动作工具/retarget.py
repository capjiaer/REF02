from pathlib import Path
import bpy,math,sys,json
from mathutils import Vector,Quaternion,Matrix
folder=Path(__file__).resolve().parent
out=folder/'retarget'
out.mkdir(exist_ok=True)
cos=math.cos
sin=math.sin
pi=math.pi
def begin(filename):
    bpy.ops.wm.open_mainfile(filepath=str(filename),load_ui=False,use_scripts=False)
    global rig,scene,body
    scene=bpy.context.scene
    rig=bpy.data.objects['REF00_Rig']
    body=bpy.data.objects['Body']
    scene.render.fps=30
    scene.render.fps_base=1
    bpy.context.view_layer.update()
begin(folder/'REF00.blend')
import numpy as np
D=json.loads((folder/'park1.json').read_text())
S=D['rest']
B=rig.data.bones
P=rig.pose.bones
parents={b.name:(b.parent.name if b.parent else None) for b in B}
assert set(S)==set(B.keys())
assert all(S[n][2]==parents[n] for n in S)
T={b.name:b.matrix_local.to_quaternion() for b in B}
H={b.name:b.head_local.copy() for b in B}
T0={n:q.copy() for n,q in T.items()}
for lr,sgn in [('l',1),('r',-1)]:
    rot=Quaternion((0,1,0),math.radians(sgn*58)) @ Quaternion((1,0,0), math.radians(24))
    for b in [B['upperarm_'+lr]]+list(B['upperarm_'+lr].children_recursive):
        T0[b.name]=rot.inverted()@T[b.name]
# Rest-space transforms allow in-place motion with the target's bone lengths and A-pose.
srcQ={n:Quaternion(r[1]).normalized() for n,r in S.items()}
srcH={n:Vector(r[0]) for n,r in S.items()}
offset={n:srcQ[n].inverted()@T0[n] for n in S}
R={n:T[par].inverted()@T[n] if par else T[n] for n,par in parents.items()}
O={n:T[par].inverted()@(H[n]-H[par]) if par else H[n] for n,par in parents.items()}
sides=[('l',1),('r',-1)]
bone_names=[b.name for b in B]
for p in P:p.rotation_mode='QUATERNION'
def rotate(seq,frm):
    f=seq[frm]
    q={n:Quaternion(v[1]).normalized()@offset[n] for n,v in f.items()}
    q['root']=T['root']
    return q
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
restpts=coords()
sole={s:np.where((restpts[:,0]*sgn>0)&(restpts[:,2]<.125))[0] for s,sgn in sides}
def getfloor():
    xyz=coords()
    return {s:float(np.min(xyz[ix,2])) for s,ix in sole.items()}
def smoothstep(v):
    v=max(0,min(1,v))
    return v*v*(3-2*v)
def initial(clip,frame,seq):
    f=seq[frame]
    q=rotate(seq,frame)
    hip=H['pelvis']+(Vector(f['pelvis'][0])-srcH['pelvis'])*.956
    # close the end of source loops smoothly
    endcoef=smoothstep((frame/(len(seq)-1)-.74)/.26)
    if endcoef>0:
        start=rotate(seq,0)
        end=rotate(seq,-1)
        hip+=(Vector(seq[0]['pelvis'][0])-Vector(seq[-1]['pelvis'][0]))*(.956*endcoef)
        for n in q:
            delta=start[n]@end[n].inverted()
            q[n]=Quaternion().slerp(delta,endcoef)@q[n]
    return q,hip
D['acts'].update(json.loads((folder/'park2.json').read_text())['acts'])
library=D['acts']
def solve_leg(q,joints,side,want):
    t='thigh_'+side
    c='calf_'+side
    a='foot_'+side
    start=joints[t]
    end=joints[a]
    u=O[c].length
    v=O[a].length
    direction=(want-start).normalized()
    length=min((want-start).length,u+v-.00015)
    # Rotate the old knee plane with the hip-to-ankle ray to keep its twist.
    old=(end-start).normalized()
    pole=(joints[c]-start)
    pole=(old.rotation_difference(direction)@(pole-old*pole.dot(old))).normalized()
    axial=(length*length+u*u-v*v)/(2*length)
    knee=start+direction*axial+pole*math.sqrt(max(0,u*u-axial*axial))
    ankle=start+direction*length
    q[t]=(joints[c]-start).rotation_difference(knee-start)@q[t]
    q[c]=(end-joints[c]).rotation_difference(ankle-knee)@q[c]
    return (ankle-want).length
def finger_relax(q,c):
    # Blend the source fist back toward the reference's resting finger curl.
    fac={'Idle_Loop':.36,'Walk_Loop':.41,'Jog_Fwd_Loop':.76}.get(c,.80)
    prev=q.copy()
    for n in bone_names:
        if any(n.startswith(s) for s in ['index','thumb','middle','ring','pinky']):
            p=parents[n]
            local=prev[p].inverted()@prev[n]
            q[n]=q[p]@R[n].slerp(local,fac if 'thumb' not in n else fac*.75)
X,Y,Z=[Vector(a) for a in ((1,0,0),(0,1,0),(0,0,1))]
def rx(deg):return Quaternion(X,math.radians(deg))
def ry(deg):return Quaternion(Y,math.radians(deg))
def rz(deg):return Quaternion(Z,math.radians(deg))
def norm(v):return Vector(v).normalized()
def align(a,b,c,d):
    a=norm(a)
    c=norm(c)
    b=norm(Vector(b)-a.dot(Vector(b))*a)
    d=norm(Vector(d)-c.dot(Vector(d))*c)
    src=Matrix([a,b,a.cross(b)])
    dst=Matrix([c,d,c.cross(d)])
    return (dst.transposed()@src).to_quaternion().normalized()
def place_arm(q,h,side,elbow_axis,wrist_axis,palm_direction=None,palm_normal=Z):
    s=1 if side=='l' else -1
    ua,fa,hand=['%s_%s'%(part,side) for part in ('upperarm','lowerarm','hand')]
    d1=norm(elbow_axis)
    d2=norm(wrist_axis)
    hinge=d1.cross(d2)
    if hinge.length<.04:hinge=d1.cross(-Y)
    # The local forearm and upper arm axes share the elbow plane.
    roll1=align(T0[ua]@O[fa],-Z*s,d1,hinge)
    roll2=align(T0[fa]@O[hand],-Z*s,d2,hinge)
    q[ua],q[fa]=roll1@T0[ua],roll2@T0[fa]
    palm=align(X*s,Z,d2 if palm_direction is None else palm_direction,palm_normal)
    for bone in [B[hand]]+list(B[hand].children_recursive):q[bone.name]=palm@(rx(-38) if bone.name.startswith('thumb_') else Quaternion())@T0[bone.name]
def two_bone(a,b,start,end,pole):
    v=Vector(end)-start
    length=max(abs(b-a)+.001,min(a+b-.001,v.length))
    d=v.normalized()
    pole=norm(Vector(pole)-d*Vector(pole).dot(d))
    along=(a*a-b*b+length*length)/(2*length)
    first=d*along+pole*math.sqrt(max(.000001,a*a-along*along))
    return first,d*length-first
def arm_goal(q,h,side,goal,pole,palm=None,palm_z=Z):
    start=fk(q,h)['upperarm_'+side]
    d1,d2=two_bone(O['lowerarm_'+side].length,O['hand_'+side].length,start,Vector(goal),pole)
    place_arm(q,h,side,d1,d2,palm,palm_z)
def place_leg(q,side,d1,d2,knee_look):
    th,ca,fo=['%s_%s'%(part,side) for part in ('thigh','calf','foot')]
    q[th]=align(T[th]@O[ca],-Y,d1,knee_look)@T[th]
    q[ca]=align(T[ca]@O[fo],-Y,d2,knee_look)@T[ca]
def leg_goal(q,h,side,ankle,pole):
    start=fk(q,h)['thigh_'+side]
    d1,d2=two_bone(O['calf_'+side].length,O['foot_'+side].length,start,Vector(ankle),pole)
    bend=norm(d1).cross(norm(d2))
    th,ca,fo=['%s_%s'%(part,side) for part in ('thigh','calf','foot')]
    q[th]=align(T[th]@O[ca],X,d1,bend)@T[th]
    q[ca]=align(T[ca]@O[fo],X,d2,bend)@T[ca]
def rotate_parts(q,nodes,rot):
    for n in nodes:q[n]=rot@q[n]
def subtree(n):return [n]+[b.name for b in B[n].children_recursive]
def shift_floor(q,h,ground=0.):
    apply(basis(q),h)
    h.z+=ground-float(coords()[:,2].min())
    return q,h
def mix(a,b,f):
    w=max(0,min(1,f))
    return ({n:v.slerp(b[0][n],w) for n,v in a[0].items()},a[1].lerp(b[1],w))
def cycle_pose(c,i):
    seq=library[c]
    q,h=initial(c,i,seq)
    finger_relax(q,'Idle_Loop')
    return q,h
def one_pose(c,i):
    seq=library[c]
    f=seq[i]
    q=rotate(seq,i)
    h=H['pelvis']+(Vector(f['pelvis'][0])-srcH['pelvis'])*.958
    finger_relax(q,'Walk_Loop')
    return q,h
def sprint(i):
    q,h=initial('Sprint_Loop',i,library['Sprint_Loop'])
    h.x*=.62
    h.y=.027
    h.z=.757+(h.z-.746)*.67
    # The stock Sprint is a deeply pitched max-speed dash. Lift the chest
    # without altering the leg swing, retain the source spine rotation.
    rotate_parts(q,subtree('spine_01'),rx(-15))
    rotate_parts(q,subtree('Head'),rx(6))
    joints=fk(q,h)
    for s,sign in sides:
        p=(i+(10 if s=='r' else 0))%20
        # Align the two footfalls. Reuse the left contact roll ten frames
        # later on the right, keeping the authored recovery.
        source=rotate(library['Sprint_Loop'],p)
        for prefix in ('foot_', 'ball_', 'ball_leaf_'):
            bone=prefix+s
            if bone not in q:continue
            delta=source[prefix+'l']@T[prefix+'l'].inverted()
            if s=='r':
                delta=Quaternion((delta.w,delta.x,-delta.y,-delta.z))
            q[bone]=delta@T[bone]
        f='foot_'+s
        b='ball_'+s
        if p<=4:
            delta=rx([1,-10,-15,-10,-5][p])
            rotate_parts(q,subtree(f),delta)
        # Elbow swing follows sprint cadence. Keep the forearm under the
        # shoulder and the wrist in line with it, not splayed outwards.
        u='upperarm_'+s
        l='lowerarm_'+s
        w='hand_'+s
        swing=-cos(2*pi*(p+1.15)/20)
        src=(joints[l]-joints[u]).normalized()
        ang=math.radians(43*swing-16)
        a=norm((sign*(.32-.095*swing),-sin(ang),-cos(ang)))
        a=a.lerp(src,.105).normalized()
        ang2=math.radians(84+49*swing)
        c=norm((-sign*(.133+.173*swing),-sin(ang2),-cos(ang2)))
        for k,child,tar in ((u,l,a),(l,w,c)):
            old=(joints[child]-joints[k]).normalized()
            q[k]=old.rotation_difference(tar)@q[k]
        axis=(joints[w]-joints[l]).normalized()
        rotate_parts(q,subtree(w),axis.rotation_difference(c))
    finger_relax(q,'Jog_Fwd_Loop')
    apply(basis(q),h)
    floor=getfloor()
    fks=fk(q,h)
    aims={}
    for s,sign in sides:
        p=(i+(10 if s=='r' else 0))%20
        f='foot_'+s
        ball='ball_'+s
        ankle=fks[f].copy()
        # 3.6 m/cycle. The ball of the planted foot must travel exactly
        # opposite the gameplay motion during stance, 18 cm each frame.
        if p<=4:
            ankle.y+=(-.383+p*.18)-fks[ball].y
        else:
            ankle.y=[.535,.621,.646,.62,.565,.477,.355,.199,.03,-.132,-.255,-.34,-.393,-.409,-.361][p-5]
        toe_z=[0,0,0,0,0,.057,.167,.256,.308,.348,.361,.337,.300,.243,.181,.151,.137,.126,.091,.045][p]
        ankle.x=sign*(.072+.026*sin(pi*p/20)**2)
        ankle.z+=toe_z-floor[s]
        aims[s]=ankle
        solve_leg(q,fks,s,ankle)
    apply(basis(q),h)
    f2=getfloor()
    for s,sign in sides:
        p=(i+(10 if s=='r' else 0))%20
        if p<=4 and abs(f2[s])>.00001:
            z=fk(q,h)
            solve_leg(q,z,s,z['foot_'+s]-Z*f2[s])
    return q,h
def read_cmu_study(name):
    # CMU -> BVH conversion by Bruce Hahne. Fixed Z Y X order; the first
    # frame in this release contains reference joint orientations.
    import re
    from mathutils import Euler
    text=(folder/(name+'.bvh')).read_text()
    header,motion=text.split('MOTION')
    start=motion.strip().splitlines()
    table=np.loadtxt(start[2:])
    assert int(start[0].split()[-1])==len(table)
    assert abs(float(start[1].split()[-1])-1/120)<1e-6
    bones={}
    stack=[]
    for line in header.splitlines():
        f=line.strip().split()
        if not f:continue
        if f[0] in ('ROOT','JOINT','End'):
            pending=f[1] if f[0]!='End' else stack[-1]+'_tip'
        elif f[0]=='{':stack.append(pending)
        elif f[0]=='}':stack.pop()
        elif f[0]=='OFFSET':
            bones[stack[-1]]=(Vector(map(float,f[1:])),stack[-2] if len(stack)>1 else None)
        elif f[0]=='CHANNELS':assert f[-3:]==['Zrotation','Yrotation','Xrotation']
    ret=[]
    conv=rx(90)
    for row in table:
        j=3
        p={}
        q={}
        for n,(origin,parent) in bones.items():
            if parent is None:
                p[n]=conv@Vector(row[:3])
                rot=conv
            else:
                p[n]=p[parent]+q[parent]@origin
                rot=q[parent]
            if not n.endswith('_tip'):
                q[n]=rot@Euler(tuple(math.radians(a) for a in reversed(row[j:j+3])),'XYZ').to_quaternion()
                j+=3
            else:q[n]=rot
        assert j==len(row)
        ret.append((q,p))
    return ret
cmu_mapping={'pelvis':'Hips','spine_01':'LowerBack','spine_02':'Spine','spine_03':'Spine1','neck_01':'Neck1','Head':'Head'}
for s,a in sides:
    for n,k in [('clavicle','Shoulder'),('upperarm','Arm'),('lowerarm','ForeArm'),('hand','Hand'),('thigh','UpLeg'),('calf','Leg'),('foot','Foot'),('ball','ToeBase'),('ball_leaf','ToeBase')]:
        cmu_mapping[n+'_'+s]=('Left' if s=='l' else 'Right')+k

def cmu_pose(seq,i,direction=0):
    first=seq[0][0]
    current,p=seq[i]
    orientation=rz(direction)
    q={'root':T['root']}
    for n in bone_names[1:]:
        if n in cmu_mapping:
            a=cmu_mapping[n]
            q[n]=orientation@current[a]@first[a].inverted()@T0[n]
        else:
            q[n]=q[parents[n]]@R[n]
    return q,orientation@p['Hips']*.05
def mirror_pose(q,h):
    outq={}
    for n in bone_names:
        left=n.endswith('_l')
        other=n[:-1]+('r' if left else 'l') if left or n.endswith('_r') else n
        delta=q[other]@T[other].inverted()
        outq[n]=Quaternion((delta.w,delta.x,-delta.y,-delta.z))@T[n]
    return outq,Vector((-h.x,h.y,h.z))

def contact_palm(q,side,weight):
    if weight<=0:return
    sign=1 if side=='l' else -1
    hand='hand_'+side
    across=Vector((-.35*sign,1,-.015))
    palm=align(T0[hand]@O['middle_01_'+side],Z,across,Z)
    for n in subtree(hand):q[n]=q[n].slerp(palm@T0[n],weight)

def wrist_ik(q,h,s,goal):
    j=fk(q,h)
    u='upperarm_'+s
    f='lowerarm_'+s
    w='hand_'+s
    p=j[u]
    axis=j[w]-p
    pole=j[f]-p-axis.normalized()*(j[f]-p).dot(axis.normalized())
    d1,d2=two_bone(O[f].length,O[w].length,p,goal,pole)
    q[u]=(j[f]-j[u]).rotation_difference(d1)@q[u]
    q[f]=(j[w]-j[f]).rotation_difference(d2)@q[f]

def acrobatics(cart=True):
    n='90_02' if cart else '90_08'
    seq=read_cmu_study(n)
    a,b=(320,544) if cart else (166,270)
    count=48 if cart else 36
    v=seq[b][1]['Hips']-seq[a][1]['Hips']
    yaw=math.degrees(math.atan2(-v.y,v.x))
    start=cmu_pose(seq,a,yaw)[1]
    end=cmu_pose(seq,b,yaw)[1]
    length=end.x-start.x
    print(n,'yaw',yaw,'length',length)
    travel=[]
    left=[]
    right=[]
    ties={}
    if cart:
        for s,index in [('l',423),('r',449)]:
            q,h=cmu_pose(seq,index,yaw)
            w=fk(q,h)['hand_'+s]
            ties[s]=Vector((w.x-start.x,w.y-start.y,.030))
        print('hand targets',ties)
    for frame in range(count+1):
        t=frame/count
        f=a+t*(b-a)
        i=int(f)
        q,h=mix(cmu_pose(seq,i,yaw),cmu_pose(seq,i+1,yaw),f-i)
        h.x-=start.x
        h.y-=start.y
        rootx=h.x
        travel.append(round(rootx,5))
        if cart:
            for s,lo,hold,leave,hi in [('l',385,409,433,450),('r',410,432,456,478)]:
                w=smoothstep((f-lo)/(hold-lo))*smoothstep((hi-f)/(hi-leave))
                if w>0:
                    contact_palm(q,s,w)
                    keys=fk(q,h)
                    reach=O['lowerarm_'+s].length+O['hand_'+s].length-.003
                    shoulder=keys['upperarm_'+s]
                    delta=shoulder-ties[s]
                    desired=ties[s].z+math.sqrt(max(.0625,reach**2-delta.x**2-delta.y**2))
                    h.z+=min(0,desired-shoulder.z)*w
                    wrist_ik(q,h,s,keys['hand_'+s].lerp(ties[s],w))
            if t<.10 or t>.90:q,h=mix((q,h),cycle_pose('Idle_Loop',0),1-smoothstep(min(t,1-t)/.1))
        else:
            if t<.11 or t>.87:q,h=mix((q,h),cycle_pose('Idle_Loop',0),1-smoothstep(min(t,1-t)/.11))
        # In-place export. Gameplay advances by the measured root curve.
        h.x=0.
        if cart:
            shift_floor(q,h)
        else:
            flight=loc(t*count,13,24)
            if flight<=0 or flight>=1:shift_floor(q,h)
            else:
                apply(basis(q),h)
                h.z+=max(.0,-float(coords()[:,2].min()))
                h.z-=.36*lift(flight)
        left.append((q,h))
        q2,h2=mirror_pose(q,h)
        if cart or flight<=0 or flight>=1:shift_floor(q2,h2)
        right.append((q2,h2))
    key='Cartwheel' if cart else 'Aerial'
    (out/(key+'.json')).write_text(json.dumps({'travel':travel,'ties':{s:list(v) for s,v in ties.items()}}))
    return {key+'Left':left,key+'Right':right}
def natural_run():
    # CMU 09/01, stride centred on the two left foot contacts. Replace
    # the captured translation by 2.37 m of travel per cycle in the motor.
    seq=read_cmu_study('09_01')
    low,high=2,91
    frames=[]
    first=seq[low][1]['Hips']
    last=seq[high][1]['Hips']
    grasp=rotate(library['Sprint_Loop'],2)
    for i in range(25):
        t=i/24
        f=low+(high-low)*t
        a=int(f)
        q,h=mix(cmu_pose(seq,a),cmu_pose(seq,a+1),f-a)
        h-=first.lerp(last,t)*.050
        h.y+=.035
        h.z+=.794
        for s,sign in sides:
            for b in subtree('hand_'+s)[1:]:
                par=parents[b]
                delta=grasp[par].inverted()@grasp[b]
                q[b]=q[par]@R[b].slerp(delta,.71)
        frames.append((q,h))
    for i in range(25):
        q,h=frames[i]
        factor=smoothstep((i-17)/7)
        for n in q:
            correction=frames[0][0][n]@frames[-1][0][n].inverted()
            q[n]=Quaternion().slerp(correction,factor)@q[n]
        rotate_parts(q,subtree('spine_01'),rx(5.5))
        rotate_parts(q,subtree('Head'),rx(7))
        apply(basis(q),h)
        feet=getfloor()
        pts=fk(q,h)
        for s,sign in sides:
            p=(i+(1 if sign==1 else 13))%12
            is_active=(i+(1 if sign==1 else 13))%24<12
            if not is_active: continue
            if p>=8: continue
            # 8 of every 12 frames are stance. Carry the low flight
            # of the capture, with neither foot glued in mid-air.
            ground_z=[.0,.0,.0,.0,.0,.0,.0,.004,.023,.047,.051,.025][p]
            target=pts['foot_'+s].copy()
            if p<=7:
                aim=-.266+.09875*p
                target.y+=aim-pts['ball_'+s].y
            if p<=7: target.z+=ground_z-feet[s]
            solve_leg(q,pts,s,target)
        apply(basis(q),h)
        feet=getfloor()
        stage=(i+1)%12
        h.z+=[0,0,0,0,0,0,0,.003,.017,.038,.042,.019][stage]-min(feet.values())
        frames[i]=(q,h)
    frames[24]=frames[0]
    return frames
def scissor_flip():
    # Subject 85/06. Start after the approach; the airborne leg scissor,
    # inversion and compressed recovery are retained from this take.
    seq=read_cmu_study('85_06')
    frames=[]
    recovery=make_clip("JogToFlip")
    for i in range(37):
        f=float(np.interp(i,[0,3,5,7,12,16,21,26,28,31,34,36],[684,701,716,730,738,745,761,780,791,820,848,874]))
        a=int(f)
        q,h=mix(cmu_pose(seq,a,88),cmu_pose(seq,a+1,88),f-a)
        h.x=0.
        h.y=.025
        if i<4 or i>30:
            q,h=mix((q,h),cycle_pose('Idle_Loop',0),1-smoothstep(min(i/4,(36-i)/6)))
        if i>25:
            q,h=mix((q,h),recovery[i],.70*smoothstep((i-25)/4)*smoothstep((36-i)/4))
        air=loc(i,7,26)
        if 0<air<1:
            apply(basis(q),h)
            h.z+=max(0.,-float(coords()[:,2].min()))
            h.z-=.425*lift(air)
        else:
            shift_floor(q,h)
        frames.append((q,h))
    return frames
# Names in this table are native UAL names. In-game intent mapping is kept in
# library/profiles/humanoid.tres. _Loop is a Godot import convention.
native=["Idle","Walk_Fwd","Walk_L","Walk_R","Walk_Bwd","Walk_Fwd_L","Walk_Fwd_R","Walk_Bwd_L","Walk_Bwd_R","Sprint","Sprint_Enter","Sprint_Exit","Turn180_L","Turn180_R","Turn90_L","Turn90_R","NinjaJump_Start","NinjaJump_Fall","NinjaJump_Land","Crouch_Idle","Crouch_Enter","Crouch_Exit","Crouch_Fwd","Crouch_Bwd","Crouch_Left","Crouch_Right","Crawl_Idle","Crawl_Fwd","Crawl_Bwd","Crawl_Left","Crawl_Right","Crawl_Enter","Crawl_Exit","SafetyVault","Climb_Idle","Climb_Enter","Climb_Exit","Climb_Up","Climb_Down","Climb_Left","Climb_Right","ClimbUp_2m","JogToFlip","BackFlip","Roll","Slide_Start","Slide","Slide_Exit","WallRun_L","WallRun_R","WallRun_Jump_L","WallRun_Jump_R","Dodge_Left","Dodge_Right","Dance","StepUp","ClimbUp_1m","ReachUp","SneakRoll"]
source={name:(name+'_Loop' if name+'_Loop' in library else name) for name in native}
source['NinjaJump_Fall']='NinjaJump_Land'
source['ReachUp']='ClimbUp_2m'
source['SneakRoll']='Roll'
def loc(t,a,b):
    return max(0,min(1,(t-a)/(b-a)))
def lift(t):
    return 4*t*(1-t)
def ground(q,h,k=1.0):
    apply(basis(q),h)
    h.z-=float(coords()[:,2].min())*k
    return q,h
def time_flip(name,frames):
    # Source lengths are 31/50 frames. Match the actual take-off, inverted
    # pose and foot strike, not the animation file's end time. Map 30 fps
    # keys to a 36-frame action with a 19-frame flight on both flips.
    new=[0, 5, 7, 11.6, 16.5, 21.4, 26, 29, 36]
    old=[0,3.8,5,9.5,14,17.6,23,27,31] if name=='JogToFlip' else [0,7.6,10,13,17.7,21.8,24,27.4,50]
    result=[]
    for i in range(37):
        f=float(np.interp(i,new,old))
        p=int(f)
        q,h=mix(frames[p],frames[min(p+1,len(frames)-1)],f-p)
        # Remove only one vertical displacement, identical to the physics arc.
        if i<=7 or i>=26:ground(q,h)
        h.z-=.9*lift(loc(i,7,26))
        result.append((q,h))
    return result
def compact_roll():
    # Trim the upright dive and stand-up. The shoulder contact is from
    # UAL 1 Roll. Blend into the character's actual crouch at both ends.
    crouch=make_clip('Crouch_Idle')[0]
    roll=make_clip('Roll')
    result=[]
    height=[]
    for i in range(31):
        t=smoothstep(i/7.)*smoothstep((30-i)/9.)
        q,h=mix(crouch,roll[min(26,max(8,i+2))],t)
        apply(basis(q),h)
        pts=coords()
        low=float(pts[:,2].min())
        high=float(pts[:,2].max())
        # Keep a short airborne section without stretching the neck.
        h.z+=min(.085,max(0.,low)*.38)-low
        height.append(high-low+min(.085,max(0.,low)*.38))
        result.append((q,h))
    print('SNEAK_ENVELOPE', [round(x,3) for x in height], flush=True)
    return result

def make_clip(name):
    if name=='SneakRoll':return compact_roll()
    src=source[name]
    loop=src.endswith('_Loop')
    end=len(library[src])-1
    start,end={
        'Sprint_Enter':(0,26),'Sprint_Exit':(0,41),'Turn90_L':(0,31),'Turn90_R':(0,31),
        'Crawl_Enter':(0,51),'Crawl_Exit':(5,49),
        'NinjaJump_Start':(1,21),'NinjaJump_Fall':(0,5),'NinjaJump_Land':(5,31),
        'ClimbUp_2m':(10,39),'BackFlip':(0,50),'JogToFlip':(0,31),
        'Roll':(0,38),'Dodge_Left':(0,36),'Dodge_Right':(0,36),
    }.get(name,(0,end))
    frames=[]
    for i in range(start,end+1):
        t=(i-start)/(end-start)
        q,h=cycle_pose(src,i) if loop else one_pose(src,i)
        if name=='Sprint':
            q,h=sprint(i)
        elif name in ('Sprint_Enter','Sprint_Exit'):
            f=i if name=='Sprint_Exit' else 26-i
            # Keep the drive/braking accents but shorten extreme anticipations.
            if name=='Sprint_Exit':
                q,h=mix((q,h),cycle_pose('Idle_Loop',0),.26*smoothstep(i/7)*smoothstep((41-i)/10))
            q,h=mix((q,h),sprint((i-26)%20 if name=='Sprint_Enter' else (i+10)%20),1-smoothstep(f/8))
            if f>0:ground(q,h)
        elif name=='SafetyVault':
            # Remove the vertical root arc once. The controller re-applies
            # it to the actual obstacle height, preserving the hand support.
            curve=[0,0,.02,.12,.26,.41,.58,.75,.91,1,1,1,1,1,.96,.86,.69,.49,.31,.16,.08,.03,0]
            h.z-=.030+curve[i]*1.025
            if i in (0,1,22):ground(q,h)
        elif name in ('StepUp','ClimbUp_1m','ReachUp'):
            # The game adds the climb from the measured top edge. Preserve
            # the original leg lift and compression between the contacts.
            span=5 if name=='ReachUp' else 3
            ground(q,h,1.-smoothstep(min(i,end-i)/span))
        elif name=='ClimbUp_2m':
            # Start where the climber is already holding a 1.55 m ledge.
            # The root follows a scaled version of the authored root motion.
            h.z-=.03*smoothstep((i-29)/10)
            if i==39:ground(q,h)
        elif name in ('JogToFlip','BackFlip'):
            a,b=(5,23) if name=='JogToFlip' else (10,24)
            flight=loc(i,a,b)
            if 0<flight<1:
                h.z-=.033
            else:ground(q,h)
        elif name.startswith('Climb'):
            if name=='Climb_Enter' and i<24:ground(q,h,smoothstep((24-i)/5))
            if name=='Climb_Exit' and i>18:ground(q,h,smoothstep((i-18)/6))
        elif name.startswith('WallRun'):
            # Preserve the authored lateral offset for the wall contact.
            if 'Jump' in name:h.z+=.11*smoothstep((i-15)/7)
        elif name.startswith('Crawl'):
            center=1.
            if name=='Crawl_Enter':center=smoothstep((i-10)/35)
            if name=='Crawl_Exit':center=smoothstep((37-i)/22)
            h.y-=.241*center
            ground(q,h)
        elif name.startswith('Crouch'):
            factor=smoothstep(i/25) if name=='Crouch_Enter' else smoothstep(1-i/25) if name=='Crouch_Exit' else 1
            h.y-=.082*factor
            ground(q,h)
        elif name=='Roll':
            # Reduce the dive height while preserving the roll. Keep
            # the spine clear of the floor during the shoulder contact.
            apply(basis(q),h)
            pts=coords()
            lowest=float(pts[:,2].min())
            highest=float(pts[:,2].max())
            gap=max(0,min(lowest*.46,1.119-(highest-lowest)))
            h.z+=gap-lowest
        elif name.startswith('Dodge'):
            ground(q,h,1-.9*smoothstep(i/4)*smoothstep((16-i)/4))
            apply(basis(q),h)
            h.z-=min(.0,float(coords()[:,2].min()))
        elif name.startswith('NinjaJump'):
            if name=='NinjaJump_Land' or (name=='NinjaJump_Start' and i<3):ground(q,h)
            if name=='NinjaJump_Fall':h.z-=.03*smoothstep(i/5)
        elif name.startswith('Slide'):
            ground(q,h)
        elif name=='Dance':
            apply(basis(q),h)
            h.z-=min(.012,float(coords()[:,2].min()))
        else:
            if name.startswith('Walk') or name=='Idle':
                for side,sgn in sides:
                    rotate_parts(q,subtree('upperarm_'+side),ry(-3.8*sgn))
            ground(q,h)
        frames.append((q,h))
    if name in ('JogToFlip','BackFlip'):frames=time_flip(name,frames)
    if loop:frames[-1]=frames[0]
    return frames
def motion_bank():
    data={}
    for name in native:
        key=name+('_Loop' if source[name].endswith('_Loop') else '')
        frames=make_clip(name)
        data[key]=[]
        prev=None
        for q,h in frames:
            b=basis(q)
            if prev:
                for n in b:b[n].make_compatible(prev[n])
            data[key].append((b,h))
            prev=b
        print('CLIP',key,len(frames),flush=True)
    extra=acrobatics()
    extra.update(acrobatics(False))
    extra['RunCMU_Loop']=natural_run()
    extra['ScissorFlip']=scissor_flip()
    for label,seq in [('JogToFlip_R',make_clip('JogToFlip')),('ScissorFlip_R',extra['ScissorFlip']),('BackFlip_R',make_clip('BackFlip'))]:
        reflected=[]
        for i,(q,h) in enumerate(seq):
            a,b=mirror_pose(q,h)
            if i<=7 or i>=26:shift_floor(a,b)
            reflected.append((a,b))
        extra[label]=reflected
    for name,frames in extra.items():
        source[name.removesuffix('_Loop')]='CMU '+('90_02' if name.startswith('Cartwheel') else '90_08' if name.startswith('Aerial') else '85_06' if name=='ScissorFlip' else '09_01')
        if name.endswith('_R'):source[name]=source[name[:-2]]+' (opposite support)'
        data[name]=[]
        prev=None
        for q,h in frames:
            b=basis(q)
            if prev:
                for n in b:b[n].make_compatible(prev[n])
            data[name].append((b,h))
            prev=b
    return data
def bake():
    data=motion_bank()
    ad=rig.animation_data_create()
    scene.frame_start=0
    for name,frames in data.items():
        a=bpy.data.actions.new(name)
        a.use_fake_user=True
        a['source']=source[name.removesuffix('_Loop')]
        slot=a.slots.new('OBJECT',rig.name)
        cb=a.layers.new('Motion').strips.new(type='KEYFRAME').channelbags.new(slot)
        def keys(joint,prop,vals):
            path=P[joint].path_from_id(prop)
            for axis,column in enumerate(zip(*vals)):
                fc=cb.fcurves.new(path,index=axis,group_name=joint)
                fc.keyframe_points.add(len(column))
                fc.keyframe_points.foreach_set('co',[z for x in enumerate(column) for z in x])
                for kp in fc.keyframe_points:kp.interpolation='LINEAR'
                fc.update()
        keys('pelvis','location',[T['pelvis'].inverted()@(h-H['pelvis']) for q,h in frames])
        for n in bone_names:
            keys(n,'rotation_quaternion',[q[n] for q,h in frames])
    ad.action=bpy.data.actions['Sprint_Loop']
    ad.action_slot=ad.action.slots[0]
    scene.frame_end=19
    scene.frame_set(0)
    rig['motion_source']='Quaternius | Universal Animation Library | CC0 1.0 | https://quaternius.com/packs/universalanimationlibrary.html'
    rig['motion_source_2']='Quaternius | Universal Animation Library 2 | CC0 1.0 | https://quaternius.com/packs/universalanimationlibrary2.html'
    rig['mocap_source']='CMU Graphics Lab, NSF EIA-0196217 | 90_02, 90_08, 09_01, 85_06 | https://mocap.cs.cmu.edu | adapted for this game'
    rig['motion_info']='REF02 | In place, 30 fps | Parkour lab'
    scene.unit_settings.system='METRIC'
    bpy.context.view_layer.objects.active=rig
    bpy.ops.object.select_all(action='DESELECT')
    rig.data.display_type='STICK'
    rig.show_in_front=True
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            sp=area.spaces.active
            sp.shading.type='SOLID'
            sp.shading.color_type='MATERIAL'
            sp.shading.studio_light='paint.sl'
            sp.overlay.show_bones=True
            sp.overlay.show_floor=False
            sp.overlay.show_axis_x=False
            sp.overlay.show_axis_y=False
            sp.overlay.show_cursor=False
            sp.region_3d.view_rotation=Vector((-.780,.626,-.07)).to_track_quat('-Z','Y')
            sp.region_3d.view_location=Vector((0,0,.81))
            sp.region_3d.view_perspective='ORTHO'
            sp.region_3d.view_distance=2.8
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(out/'REF02.blend'),compress=True)
    bpy.ops.export_scene.gltf(filepath=str(out/'REF02.glb'),export_format='GLB',export_animations=True,export_animation_mode='ACTIONS',export_force_sampling=True,export_frame_range=False,export_skins=True,export_rest_position_armature=True,export_yup=True,export_optimize_animation_size=True,export_nla_strips=True)
    blob=(out/'REF02.glb').read_bytes()
    glb=json.loads(blob[20:20+int.from_bytes(blob[12:16],'little')])
    print('ANIMS',[(a['name'],len(a['channels']),max(glb['accessors'][s['input']]['max'][0] for s in a['samplers'])) for a in glb.get('animations',[])])
    assert len(glb['animations'])==len(data)
bake()
