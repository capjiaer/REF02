"""Motion measurements from ACCAD's Female1 A11 and A12. See assets/accad/来源.md.

No retargeted hand paths or rotations are hard-coded from screenshots. Use the
recording to recover timing and normalized reach. Solve support on each rig.
"""
from functools import lru_cache
import numpy as np
from body import ROOT

SOURCE=ROOT/'assets/accad/Female1_A11_CrawlForward.bvh'
SAMPLES=120
CYCLES=((145,231),(231,315),(315,406))
RETREAT=((196,275),(275,338),(338,400))


def rotation(letter,theta):
    i='XYZ'.index(letter)
    j,k=(i+1)%3,(i+2)%3
    mat=np.zeros((len(theta),3,3))
    mat[:,i,i]=1.
    mat[:,j,j]=mat[:,k,k]=np.cos(theta)
    mat[:,j,k]=-np.sin(theta)
    mat[:,k,j]=np.sin(theta)
    return mat


def capture(path,axes=False,orientations=None):
    """Read BVH with centimetre offsets and the stated per-joint Euler order."""
    header,clip=path.read_text(encoding='ascii').split('MOTION')
    parents,xyz,order,stack={},{},{},[]
    for line in header.splitlines():
        parts=line.split()
        if not parts:
            continue
        token=parts[0]
        if token in ('ROOT','JOINT','End'):
            name=parts[1] if token!='End' else 'end'+stack[-1]
            parents[name]=stack[-1] if stack else None
        elif token=='{':
            stack.append(name)
        elif token=='}':
            stack.pop()
        elif token=='OFFSET':
            xyz[stack[-1]]=np.array([float(x) for x in parts[1:]])*.01
        elif token=='CHANNELS':
            order[stack[-1]]=parts[2:]
    rows=np.loadtxt(clip.splitlines()[3:])
    world,points={},{}
    col=0
    for name,parent in parents.items():
        if parent:
            basis=world[parent]
            pos=points[parent]+basis @ xyz[name]
        else:
            basis=np.repeat(np.eye(3)[None],len(rows),0)
            pos=rows[:,:3]*.01
        for channel in order.get(name,[]):
            if channel.endswith('rotation'):
                basis=basis @ rotation(channel[0],np.deg2rad(rows[:,col]))
            col+=1
        world[name],points[name]=basis,pos
    assert col==rows.shape[1]
    if axes:
        # Reconstruct virtual orientation markers before changing axes. They
        # disambiguate a level pelvis from one pitched forward on the floor.
        if abs(xyz['endHead'][0])>abs(xyz['endHead'][1]):
            # Male2's MotionBuilder axes differ from Female1's. In particular
            # head +Y points sideways. Use the actual end site and spine chord.
            points['FaceUp']=points['endHead']
            points['HipUp']=points['Hips']+points['Spine1']-points.get('ToSpine',points['Hips'])
        else:
            points['HipUp']=points['Hips']+world['Hips'][:,:,1]
            points['FaceUp']=points['Head']+world['Head'][:,:,1]
    # Relative rotations preserve head yaw and subtle wrist motion when
    # the long axis of a measured bone barely changes direction.
    if orientations is not None:
        change=np.asarray([[0.,0.,1.],[0.,1.,0.],[-1.,0.,0.]])
        orientations.update({k:change @ v @ change.T for k,v in world.items()})
    # The recorded performer advanced along -X. Project into the game's +Z.
    return {k:np.stack((v[:,2],v[:,1],-v[:,0]),axis=-1) for k,v in points.items()}


@lru_cache(maxsize=2)
def signals(back=False):
    path=SOURCE.with_name('Female1_A12_CrawlBackwards.bvh') if back else SOURCE
    ps=capture(path)
    def span(a,b):
        return np.linalg.norm(ps[a]-ps[b],axis=1)
    leg=(span('LeftUpLeg','LeftLeg')+span('LeftLeg','LeftFoot')).mean()
    extension=span('LeftUpLeg','LeftFoot')/leg
    elbow=ps['LeftForeArm']-ps['Hips']
    reach=ps['LeftFoot']-ps['LeftUpLeg']
    chest=ps['LeftArm']-ps['RightArm']
    rays=np.column_stack((ps['Hips'],extension,reach[:,0],elbow[:,1],elbow[:,0],chest[:,2],chest[:,1]))
    takes=[]
    for a,b in (RETREAT if back else CYCLES):
        u=np.linspace(0.,1.,SAMPLES,endpoint=False)
        row=np.array([np.interp(a+u*(b-a),np.arange(len(curve)),curve) for curve in rays.T]).T
        row[:,:3]-=u[:,None]*(rays[b,:3]-rays[a,:3])
        row[:,:3]-=row[:,:3].mean(axis=0)
        takes.append(row)
    v=np.mean(takes,axis=0)
    # Suppress high frequency marker noise, including the cycle-boundary seam.
    coeff=np.fft.rfft(v,axis=0)
    coeff[8:]=0.
    coeff[5:8]*=np.array([.90,.65,.30])[:,None]
    return np.fft.irfft(coeff,axis=0,n=SAMPLES)


def stroke(t,back=False):
    curve=signals(back)
    u=t%1.*SAMPLES
    k=int(u)
    return curve[k]*(1.-(u-k))+curve[(k+1)%SAMPLES]*(u-k)
