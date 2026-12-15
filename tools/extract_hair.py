"""Extract the CC0 hair triangles from Mint's display model (offline, optional).

Run with Python, Pillow and NumPy. The default build reads just the extracted
triangles and never needs Pillow, the mannequin or a texture.
"""
from hashlib import sha256
from pathlib import Path
import struct,sys,io,json
from PIL import Image
import numpy as np
def select(file):
 raw=Path(file).read_bytes()
 assert sha256(raw).hexdigest()=='f0738248baf156c88b14f6ae8cd9fafdA51158e8889e6c15964c3c1133b2ff70'.lower()
 size=struct.unpack_from('<I',raw,12)[0]
 doc=json.loads(raw[20:20+size])
 data=memoryview(raw)[28+size:]
 def view(i):
  vw=doc['bufferViews'][i]
  off=vw.get('byteOffset',0)
  return data[off:off+vw['byteLength']]
 def rows(k,w):
  a=doc['accessors'][k]
  dtype={5126:'<f4',5123:'<u2',5125:'<u4'}[a['componentType']]
  return np.frombuffer(view(a['bufferView']),dtype=dtype,count=w*a['count'],offset=a.get('byteOffset',0)).reshape(-1,w)
 p=doc['meshes'][0]['primitives'][0]
 xyz=rows(p['attributes']['POSITION'],3)
 uv=rows(p['attributes']['TEXCOORD_0'],2)
 faces=rows(p['indices'],1).reshape(-1,3)
 image=np.array(Image.open(io.BytesIO(view(doc['images'][0]['bufferView']))))
 size=image.shape[:2]
 x,y=((uv[faces].mean(1)%1)*size[::-1]).astype(int).T
 rgb=image[y,x,:].astype(int)
 red,green,blue=rgb.T
 colored=(red-green>33)&(red-blue>5)
 return xyz,faces,colored


if __name__=='__main__':
 v,f,selected=select(sys.argv[1])
 # Welding the texture seams keeps the sculpt smooth across the discarded UV map.
 points,indices=np.unique(v[f[selected].reshape(-1)],axis=0,return_inverse=True)
 faces=indices.reshape(-1,3)
 assert len(faces)==17488
 path=Path(__file__).resolve().parents[1]/'assets/human/parts/hair/long.npz'
 path.parent.mkdir(parents=True,exist_ok=True)
 np.savez_compressed(path,v=points,faces=faces.astype(np.int32))
 print('Hair',len(points),len(faces))
