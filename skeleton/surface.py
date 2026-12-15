"""CPU skinning of the exported four-weight glTF for clearance checks, in metres."""
import numpy as np


def channel(doc,data,index):
    acc=doc['accessors'][index]
    view=doc['bufferViews'][acc['bufferView']]
    width={'SCALAR':1,'VEC3':3,'VEC4':4}[acc['type']]
    dtype={5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}[acc['componentType']]
    assert 'byteStride' not in view and not acc.get('normalized')
    offset=acc.get('byteOffset',0)+view.get('byteOffset',0)
    return np.frombuffer(data,dtype=dtype,offset=offset,count=width*acc['count']).reshape(-1,width).copy()


class Surface:
    def __init__(self,r,doc,data):
        self.r=r
        nodes=doc['nodes']
        self.names=[nodes[j]['name'] for j in doc['skins'][0]['joints']]
        self.bind=np.asarray([r.p[k] for k in self.names],dtype='f')
        self.ids={k:i for i,k in enumerate(self.names)}
        self.parent=np.array([self.ids.get(r.parent[k],-1) for k in self.names])
        self.offset=np.array([r.offset.get(k,(0.,0.,0.)) for k in self.names],dtype='f')
        self.order=[self.ids[k] for k in r.parent]
        self.root=self.ids['pelvis']
        vs,js,ws,parts=[],[],[],[]
        for mesh in doc['meshes']:
            for prim in mesh['primitives']:
                a=prim['attributes']
                v,j,w=[channel(doc,data,a[key]) for key in ('POSITION','JOINTS_0','WEIGHTS_0')]
                vs.append(v)
                js.append(j)
                ws.append(w)
                parts.extend([mesh['name']]*len(v))
        self.v=np.concatenate(vs)
        self.j=np.concatenate(js)
        self.w=np.concatenate(ws)
        assert np.max(abs(self.w.sum(1)-1.))<1e-4
        self.part=np.asarray(parts)
        self.main=self.j[np.arange(len(self.j)),self.w.argmax(1)]
        self.joint=np.array(self.names)[self.main]
        self.arms=np.isin(np.array([k.split('_')[0] for k in self.names]),
                          ['hand','upperarm','lowerarm','thumb','index','middle','pinky','ring'])[self.main]
        self.legs=np.isin(np.array([k.split('_')[0] for k in self.names]),
                          ['thigh','calf','foot','ball'])[self.main]
        self.tail=self.part=='Tail'
        # Contact samples must include fingers after skinning. A wrist joint
        # can sit several centimetres above the lowest part of a flat palm.
        fingers=np.isin(np.array([k.split('_')[0] for k in self.names]),
                        ['hand','thumb','index','middle','pinky','ring'])[self.main]
        self.hands={side:np.flatnonzero(fingers & np.char.endswith(self.joint,'_'+side)) for side in 'lr'}
        # Chunk by bind influence. Sparse weights are kept separate, so even
        # small hand/torso and wing/shoulder boundary weights are evaluated.
        self.groups=[]
        for i in range(len(self.names)):
            rows,cols=np.nonzero((self.j==i)&(self.w>0.))
            if not len(rows):
                continue
            w=self.w[rows,cols,None]
            self.groups.append((i,rows,(self.v[rows]-self.bind[i])*w,w))

    def extend_reach(self,limits,name,poses):
        """Measure body space ahead of the capsule from the actual bind.

        Do not measure an upright runner with a crawling arm or the entire
        length of a trailing tail. Only a *backward* crawl needs the latter.
        """
        from directional import CYCLES
        if name in CYCLES:
            axis=np.asarray(CYCLES[name].axis,dtype='f')
            furthest=max(float((self.skin(p) @ axis).max()) for p in poses[::2])
            limits[name]=round(furthest+.05,4)
            return
        if name in ('crawl','crawl_back','crawl_enter','crawl_exit','prone_to_crouch','crouch_to_prone'):
            zone='prone'
        elif name in ('walk','run','parkour_run','run_start','walk_start','run_stop','walk_stop',
                      'run_to_walk','walk_to_run','crouch_walk','crouch_enter','crouch_exit',
                      'walk_crouch','run_crouch','crouch_run_rise','crouch_walk_rise'):
            zone='ground'
        elif name.startswith('jump_'):
            zone='vertical'
        elif name.startswith(('walk_jump_','run_jump_')) and '_r_' not in name:
            zone='leap'
        else:
            return
        for i,pose in enumerate(poses):
            # 30 Hz plus the final frame. The extra margin also covers
            # interpolation and the shallow decorative panel above the box.
            if i%2 and i!=len(poses)-1:
                continue
            front=self.skin(pose)[:,2]
            limits[zone]=max(limits.get(zone,0.),round(float(front.max())+.05,4))
            if name=='crawl_back':
                limits['reverse']=max(limits.get('reverse',0.),round(float(-front.min())+.05,4))

    def clearance(self,poses):
        """Conservative swept bounds for voluntary tricks, relative to the start.

        The hit box is checked once on request. The body still moves through
        normal physics. Separate the long appendages to avoid obstructing the
        empty space between a tucked leg and a trailing tail.
        """
        samples=[]
        main=~self.tail
        groups=(main,self.tail) if self.tail.any() else (main,)
        prior=None
        for i,p in enumerate(poses):
            if i%3 and i!=len(poses)-1:
                continue
            xyz=self.skin(p)+np.array(p.travel,dtype='f')
            current=[]
            for j,mask in enumerate(groups):
                v=xyz[mask] if len(groups)>1 else xyz
                low=v.min(0)
                high=v.max(0)
                current.append((low,high))
                if prior is None:
                    continue
                lower=np.minimum(low,prior[j][0])-.020
                upper=np.maximum(high,prior[j][1])+.020
                lower[1]=max(.036,lower[1])
                if upper[1]>lower[1]:
                    samples.append([round(float(x),5) for x in (*lower,*upper)])
            prior=current
        return samples

    def contact_profile(self):
        """Select extreme vertices on each side of the ankle and toe flexion.

        Retain all four influences in bind space. On a game frame only the
        vertical component of these support points is evaluated after blending.
        """
        selected=set()
        angles=np.linspace(-np.pi,np.pi,48,endpoint=False)
        for side in ('l','r'):
            for joint in ('foot_','ball_'):
                ids=np.flatnonzero(self.joint==joint+side)
                assert ids.size>0
                for roll in (-.85,-.44,-.23,0.,.23,.44,.85):
                    directions=np.array([np.full_like(angles,roll),np.cos(angles),np.sin(angles)])
                    extreme=ids[(self.v[ids] @ directions).argmin(0)]
                    selected.update(map(int,extreme))
        # Additional sparse support points for pressure transfers on the
        # elbow, knee and hand. Only evaluated for low postures at runtime.
        feet=len(selected)
        extra=set()
        from itertools import product
        axes=np.array([v for v in product((-1.,0.,1.),repeat=3) if any(v)]).T
        for name in self.names:
            if name.startswith(('foot_','ball_','wing_','tail_','horn_')):
                continue
            ids=np.flatnonzero((self.joint==name)&(self.part=='Mannequin'))
            if ids.size:
                extra.update(map(int,ids[(self.v[ids]@axes).argmin(0)]))
            if ids.size and name.startswith(('thigh_','calf_')):
                # The contact patch migrates around a bent knee. Vertices
                # inside the straight leg's hull can support the whole body
                # once flexed, so sample transverse rings near the joint.
                knee=self.bind[self.ids['calf_'+name[-1]]]
                band=(self.v[ids,1]-knee[1])/.022
                radial=np.array([np.sin(angles[::4]),np.cos(angles[::4])])
                for i in range(-4,7):
                    ring=ids[(band>=i)&(band<i+1)]
                    if ring.size:
                        extreme=ring[(self.v[ring][:,(0,2)]@radial).argmin(0)]
                        extra.update(map(int,extreme))
            if ids.size and name.startswith(('upperarm_','lowerarm_')):
                # In a reverse crawl, weight crosses the inside of the elbow.
                # A straight-arm hull misses the crease after flexion. Slice
                # perpendicular to the actual A-rest arm, on both sides.
                side=name[-1]
                joint=self.bind[self.ids['lowerarm_'+side]]
                axis=self.r.d[name].normalized()
                x=axis.orthogonal().normalized()
                basis=np.array([x,axis.cross(x)],dtype='f')
                rays=np.array([np.sin(angles[::3]),np.cos(angles[::3])])
                radial=basis.T @ rays
                band=(self.v[ids]-joint) @ np.array(axis,dtype='f')/.014
                for i in range(-8,15):
                    ring=ids[(band>=i)&(band<i+1)]
                    if ring.size:
                        extra.update(map(int,ring[(self.v[ring] @ radial).argmin(0)]))
        def sample(i):
            influences=[[self.names[j],round(float(w),8)] for j,w in zip(self.j[i],self.w[i]) if w>0.]
            return [*[round(float(x),7) for x in self.v[i]],influences]
        # Spread membrane tips form the wing's collision envelope. Their
        # actual position depends on all contributing finger bones.
        wings=[]
        for side in ('l','r'):
            ids=np.flatnonzero((self.part=='Wings')&np.char.endswith(self.joint,'_'+side))
            if not ids.size:
                continue
            tips=set(ids[(self.v[ids]@axes).argmax(0)])
            for name in self.names:
                if name.startswith('wing_finger') and name.endswith('_'+side):
                    region=ids[self.joint[ids]==name]
                    if region.size:
                        scores=np.linalg.norm(self.v[region]-self.bind[self.ids[name]],axis=1)
                        tips.add(region[scores.argmax()])
            wings.append({'root':'wing_arm_'+side,'samples':[sample(i) for i in sorted(tips)]})
        samples=[sample(i) for i in sorted(selected)+sorted(extra)]
        return {'foot_count':feet,'points':samples,'tail':self.tail_profile(),'wings':wings}

    def tail_profile(self):
        """Joint lengths and collision radii from the actual scaled dragon.

        The stock tail is straightened in bind space. Measure all plates
        and the dorsal ridge, including those spanning a joint boundary.
        Characters without this extension carry no runtime cost.
        """
        if not self.tail.any():
            return []
        xyz=self.v[self.tail]
        chain=[k for k in self.r.parent if k.startswith('tail_')]
        result=[]
        for i,k in enumerate(chain):
            if i:
                assert self.r.parent[k]==chain[i-1]
            bone=np.asarray(self.r.d[k])
            segment=np.linalg.norm(bone)
            unit=bone/segment
            offset=xyz-self.bind[self.ids[k]]
            along=offset@unit
            section=(along>=-.012)&(along<=segment+.012)
            radii=np.linalg.norm(offset[section]-along[section,None]*unit,axis=1)
            result.append({'name':k,'vector':list(map(float,bone)),
                           'radius':round(float(radii.max())+.014,5)})
        return result

    def skin(self,pose):
        q=np.array([pose.delta(k).to_matrix() for k in self.names],dtype='f')
        pos=np.zeros_like(self.bind)
        for i in self.order:
            par=self.parent[i]
            if i==self.root:
                pos[i]=pose.hip
            elif par>=0:
                pos[i]=pos[par]+q[par] @ self.offset[i]
        result=np.zeros_like(self.v)
        for i,ids,local,weights in self.groups:
            result[ids]+=local @ q[i].T+pos[i]*weights
        return result


def penetration(xyz,height,width):
    """Signed depth in the wall slab. +Z points away from the player."""
    return np.minimum(np.minimum(xyz[:,2],width-xyz[:,2]),height-xyz[:,1])
