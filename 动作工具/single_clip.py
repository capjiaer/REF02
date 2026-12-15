"""Extract one CC0 reference clip with its mannequin, without resampling."""
from pathlib import Path
import sys, struct, json

def take(data):
    tag, version, size = struct.unpack_from('<4sII', data)
    assert tag == b'glTF' and version == 2 and size == len(data)
    length, chunk = struct.unpack_from('<I4s', data, 12)
    assert chunk == b'JSON'
    g = json.loads(data[20:20+length])
    body = memoryview(data)[28+length:]
    assert not g.get('images') and len(g['buffers']) == 1
    g['animations'] = [a for a in g['animations'] if a['name'] == 'JogToFlip']
    assert len(g['animations']) == 1
    pointers = []
    for mesh in g['meshes']:
        for p in mesh['primitives']:
            pointers += [(p['attributes'], k) for k in p['attributes']]
            pointers.append((p, 'indices'))
    for skin in g['skins']:
        pointers.append((skin, 'inverseBindMatrices'))
    for sm in g['animations'][0]['samplers']:
        pointers.extend([(sm,'input'), (sm,'output')])
    used = sorted({node[k] for node,k in pointers})
    accessors = [g['accessors'][i] for i in used]
    indexes = {old:new for new,old in enumerate(used)}
    for node,k in pointers:
        node[k] = indexes[node[k]]
    views = []
    out = bytearray()
    table = {}
    for item in accessors:
        old = item['bufferView']
        if old not in table:
            v = dict(g['bufferViews'][old])
            at = v.get('byteOffset', 0)
            v['byteOffset'] = len(out)
            out += body[at:at+v['byteLength']]
            out += bytes(-len(out)%4)
            table[old] = len(views)
            views.append(v)
        item['bufferView'] = table[old]
    g['accessors'] = accessors
    g['bufferViews'] = views
    g['buffers'] = [{'byteLength':len(out)}]
    g['asset']['copyright'] = 'Quaternius | Universal Animation Library 2 | CC0 1.0'
    head = json.dumps(g, separators=(',',':')).encode()
    head += b' '*(-len(head)%4)
    return struct.pack('<4sIII4s', tag, 2, 28+len(head)+len(out), len(head), b'JSON') + head + struct.pack('<I4s',len(out),b'BIN\0') + out

if __name__ == '__main__':
    Path(sys.argv[2]).write_bytes(take(Path(sys.argv[1]).read_bytes()))
