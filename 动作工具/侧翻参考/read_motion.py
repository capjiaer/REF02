"""Read only flat, numeric PARC tracks from a pinned optical capture."""
from pathlib import Path
import hashlib
import pickletools
import numpy as np

def motion(path):
    b = Path(path).read_bytes()
    if hashlib.sha256(b).hexdigest() != 'f1d70e0df34b7cf9527fad86e0c962159606bd6cb73d1158d4b789a71f3fcbad':
        raise ValueError('Unexpected side flip capture')
    # The arrays are LE float32. Decode only their raw buffers, never
    # instantiate objects or execute instructions from a serialized file.
    payload=next(v for op,v,_ in pickletools.genops(b) if op.name=='BINBYTES')
    blocks=[v for op,v,_ in pickletools.genops(payload) if op.name=='BINBYTES']
    return [np.frombuffer(v, dtype="<f4").reshape(1074,*s) for v,s in zip(blocks,[(3,),(4,),(14,4),(15,)],strict=True)]

if __name__=='__main__':
    p,r,j,c=motion("side144.pkl")
    print(p.shape, r.shape, j.shape, p.min(axis=0),p.max(axis=0))
    print('contacts', c.sum(0), "joint:",j[0].round(2))
    for i in range(0,len(p),60):print(i,p[i].round(2),r[i].round(2),np.where(c[i]>.5)[0])
