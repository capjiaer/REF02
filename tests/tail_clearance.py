"""Watch self-contact of the free part of a dragon tail in the game.

The steep dorsal ridges need the larger support volume used for scenery.
Here we test whether a body or wing vertex enters a swept inner core.
The root is a deliberate junction with the sacrum, so the sweep begins at
the first free joint. This does not certify contact with each scale or hair.
"""
import json

import numpy as np


class TailClearance:
    def __init__(self,rig,names,parts,points,joints):
        bones=json.loads(rig.read_bytes())['bones']
        chain=[k for k in bones if k['name'].startswith('tail_')]
        assert bool(chain)==bool((parts=='Tail').any())
        self.active=bool(chain)
        if not self.active:
            return
        self.names=[k['name'] for k in chain]
        self.ids=np.array([names.index(k) for k in self.names])
        self.rest=np.array([k['start'] for k in chain]+[chain[-1]['end']],np.float32)
        np.testing.assert_allclose([k['end'] for k in chain],self.rest[1:],atol=1.e-5)
        self.joints=joints
        self.body=np.isin(parts,['Mannequin','Wings'])
        assert self.body.any()
        tail=points[parts=='Tail']
        radii=[]
        for a,b in zip(self.rest[1:-1],self.rest[2:]):
            v=b-a
            assert v@v>1.e-8
            s=(tail-a)@v/(v@v)
            mask=(s>=0.)&(s<1.)
            assert mask.any(), 'Tail segment without geometry'
            offset=tail[mask]-a-s[mask,None]*v
            # Use the lower quartile so the dorsal spines do not determine
            # the volume of the core. Repeat for each exported actor.
            radii.append(np.quantile(np.linalg.norm(offset,axis=1),.25))
        self.radii=np.asarray(radii,dtype=np.float32)
        assert len(self.radii)>0 and np.all(self.radii>0.)

    def start(self):
        self.worst=None
        self.limit=.075

    def check(self,matrices,xyz,first):
        if not self.active:
            return
        basis=matrices[:,self.ids]
        base=(self.rest[None,:-1,None,:]@basis[:,:,:3])[:,:,0]+basis[:,:,3]
        tip=(self.rest[-1]@basis[:,-1,:3])+basis[:,-1,3]
        points=np.concatenate([base[:,1:],tip[:,None]],axis=1)
        # Broad phase on the entire skin. Distances outside this box
        # cannot improve the current minimum or fall inside a capsule.
        margin=self.radii.max()+self.limit
        low,high=points.min(1)-margin,points.max(1)+margin
        mask=(xyz[:,:,0]>=low[:,0,None]) & (xyz[:,:,0]<=high[:,0,None])
        mask &= self.body
        for axis in (1,2):
            mask &= (xyz[:,:,axis]>=low[:,axis,None]) & (xyz[:,:,axis]<=high[:,axis,None])
        for n,q in enumerate(points):
            rows=np.flatnonzero(mask[n])
            if not rows.size:
                continue
            v=np.diff(q,axis=0)
            offset=xyz[n,rows,None]-q[None,:-1]
            param=np.clip(np.einsum('nkd,kd->nk',offset,v)/(v*v).sum(-1),0.,1.)
            offset-=param[:,:,None]*v
            dist=np.einsum('nkd,nkd->nk',offset,offset)
            nearest=dist.argmin(0)
            gaps=np.sqrt(dist[nearest,np.arange(len(v))])-self.radii
            k=int(gaps.argmin())
            if gaps[k]<self.limit:
                self.limit=float(gaps[k])
                self.worst=dict(gap_mm=round(self.limit*1000,3),sample=first+n,
                                tail=self.names[k+1],joint=str(self.joints[rows[nearest[k]]]))
