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
        # Only the primary body contributes to locomotion clearance.
        # Accessory and appendage meshes may animate independently.
        self.body=self.part=='Mannequin'
        # Use dominant skin weights only for partitioning. Every sampled
        # vertex is still deformed by its original four influences.
        sides = [np.char.endswith(self.joint,'_'+s) for s in ('l','r')]
        limbs = [mask & side for mask in (self.arms, self.legs) for side in sides]
        core = ~np.logical_or.reduce(limbs)
        self.regions = [np.flatnonzero(self.body & mask) for mask in [core, *limbs]]
        assert all(map(len, self.regions)) and sum(map(len,self.regions)) == self.body.sum()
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

        Use the relevant stance and direction for each motion.
        """
        from directional import CYCLES
        if name in CYCLES:
            axis=np.asarray(CYCLES[name].axis,dtype='f')
            furthest=max(float((self.skin(p)[self.body] @ axis).max()) for p in poses[::2])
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
            front=self.skin(pose)[self.body,2]
            limits[zone]=max(limits.get(zone,0.),round(float(front.max())+.05,4))
            if name=='crawl_back':
                limits['reverse']=max(limits.get('reverse',0.),round(float(-front.min())+.05,4))

    def clearance(self, poses, *, per_frame=False):
        """Cover all primary vertices, then keep the five tighter bounds.
        Each interval includes its endpoints AND the intervening 60 Hz
        poses. Round millimetres outwards so quantisation never opens a gap.
        """
        ranges, detail, frames = [], [], []
        for index, pose in enumerate(poses):
            xyz = self.skin(pose)
            parts = [xyz[region] for region in self.regions]
            low = np.stack([p.min(0) for p in parts])
            high = np.stack([p.max(0) for p in parts])
            if per_frame:
                # Keep these in pose space. A retimed flight translates each
                # sample by its own root before taking the swept union.
                lo = np.floor(low*1000).astype(int) - 20
                hi = np.ceil(high*1000).astype(int) + 20
                frames.extend(np.concatenate([lo, hi], axis=1).tolist())
            travel = np.array(pose.travel, dtype='f')
            low += travel
            high += travel
            if index:
                lower = np.minimum(lower, low)
                upper = np.maximum(upper, high)
                if index % 3 and index != len(poses)-1:
                    continue
                lo = np.floor(lower*1000).astype(int) - 20
                hi = np.ceil(upper*1000).astype(int) + 20
                lo[:, 1] = np.maximum(36, lo[:, 1])
                hi[:, 1] = np.maximum(37, hi[:, 1])
                ranges.append((np.concatenate([lo.min(0), hi.max(0)]) / 1000.).tolist())
                detail.extend(np.concatenate([lo, hi], axis=1).tolist())
            lower, upper = low, high
        return ranges, detail, frames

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
