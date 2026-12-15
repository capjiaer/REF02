"""Data-only glTF inputs. No importer plugins, scripts, materials or external URIs.

Used for the 15-marker PARC captures, the 66-joint UAL clips and a skinned
creature part. Samples are returned in character space, +Y up, +Z forward.
"""
from functools import lru_cache
import json
import struct
from pathlib import Path

from mathutils import Vector as V, Quaternion as Q
import numpy as np

from body import ROOT


def quaternion(xyzw):
    return Q((xyzw[3],*xyzw[:3])).normalized()


class Source:
    def __init__(self,path):
        raw=Path(path).read_bytes()
        magic,version,total,size,chunk=struct.unpack_from('<4sIII4s',raw)
        assert magic==b'glTF' and version==2 and total==len(raw) and chunk==b'JSON',path
        self.doc=doc=json.loads(raw[20:20+size])
        assert not doc.get('extensionsRequired') and len(doc['buffers'])==1
        assert 'uri' not in doc['buffers'][0]
        self.data=memoryview(raw)[28+size:]
        self.nodes=doc['nodes']
        self.names=[n['name'].lower() for n in self.nodes]
        assert len(set(self.names))==len(self.names),path
        self.order=[]
        def walk(i,parent):
            node=self.nodes[i]
            assert 'matrix' not in node
            assert np.allclose(node.get('scale',[1.]*3),1.,atol=1.e-5)
            self.order.append((i,parent))
            for j in node.get('children',[]):
                walk(j,i)
        for i in doc['scenes'][doc.get('scene',0)]['nodes']:
            walk(i,None)
        self.bind,self.rest=self.world({})

    def array(self,index):
        a=self.doc['accessors'][index]
        v=self.doc['bufferViews'][a['bufferView']]
        assert 'sparse' not in a
        dim={'VEC2':2,'VEC3':3,'VEC4':4,'SCALAR':1,'MAT4':16}[a['type']]
        elem={5126:'<f4',5121:'u1',5123:'<u2',5125:'<u4'}[a['componentType']]
        size=np.dtype(elem).itemsize
        offset=a.get('byteOffset',0)+v.get('byteOffset',0)
        values=np.ndarray((a['count'],dim),dtype=elem,buffer=self.data,offset=offset,
                          strides=(v.get('byteStride',dim*size),size))

        if a.get('normalized'):
            assert a['componentType'] in (5121,5123)
            return values.astype(np.float32)/np.iinfo(elem).max
        return values

    def world(self,track):
        ps,qs={},{}
        for i,parent in self.order:
            node=self.nodes[i]
            name=self.names[i]
            p=V(track.get((i,'translation'),node.get('translation',(0.,0.,0.))))
            q=quaternion(track.get((i,'rotation'),node.get('rotation',(0.,0.,0.,1.))))
            if parent is not None:
                par=self.names[parent]
                p=ps[par]+qs[par] @ p
                q=qs[par] @ q
            ps[name],qs[name]=p,q
        return ps,qs

    def take(self,hz):
        """Decode the source's constant-rate channels, with no implicit resampling."""
        a,=self.doc['animations']
        curves={}
        length=None
        for channel in a['channels']:
            s=a['samplers'][channel['sampler']]
            k=channel['target']['path']
            v=self.array(s['output'])
            if k=='scale':
                assert np.allclose(v,1.,atol=.0001)
                continue
            assert s.get('interpolation','LINEAR')=='LINEAR'
            times=self.array(s['input'])[:,0]
            if length is None:
                length=len(times)
            assert len(v)==length and np.allclose(times,np.arange(length)/hz,atol=1.e-5)
            curves[channel['target']['node'],k]=v
        frames=[self.world({k:v[i] for k,v in curves.items()}) for i in range(length)]
        return ({k:[f[0][k] for f in frames] for k in self.bind},
                {k:[f[1][k] for f in frames] for k in self.rest})


@lru_cache(maxsize=12)
def standard(name):
    source=Source(ROOT/'assets/quaternius'/(name+'.glb'))
    assert 'meshes' not in source.doc and len(source.names)==67
    points,rotations=source.take(30)
    return source,points,rotations


def universal(r,name,f):
    """Quaternius T rest -> shared A rest. Keep root travel for contact fitting."""
    from pose import Pose
    src,points,rotations=standard(name)
    a=max(0.,min(float(len(points['pelvis'])-1),f))
    j=min(int(a),len(points['pelvis'])-2)
    w=a-j
    p=Pose(r)
    origin=points['pelvis'][j].lerp(points['pelvis'][j+1],w)
    p.hip=origin*(r.hip_height/src.bind['pelvis'].y)
    for k in src.rest:
        if k not in r.parent or k=='root':
            continue
        world=rotations[k][j].slerp(rotations[k][j+1],w)
        p.q[k]=world @ src.rest[k].inverted() @ r.tpose[k]
    return p
