"""Shrink the figure GLB: byte normals, byte skin weights, 16-bit region ids, for every mesh in the file. No Draco.

Usage: python -I shrink_glb.py in.glb out.glb
"""
import struct, json, sys
import numpy as np

src, dst = sys.argv[-2], sys.argv[-1]
b = open(src, 'rb').read()
assert b[:4] == b'glTF'
jl = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + jl])
bl = struct.unpack('<I', b[20 + jl:24 + jl])[0]; bin0 = b[28 + jl:28 + jl + bl]
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}
def read(ai):
    a = j['accessors'][ai]; bv = j['bufferViews'][a['bufferView']]
    n = NC[a['type']]; dt = CT[a['componentType']]
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride', n * np.dtype(dt).itemsize)
    raw = np.frombuffer(bin0, np.uint8)
    rows = np.lib.stride_tricks.as_strided(raw[start:], shape=(a['count'], n * np.dtype(dt).itemsize), strides=(stride, 1))
    return np.ascontiguousarray(rows).view(dt).reshape(a['count'], n)

chunks, views, accessors = [], [], []
def add(arr, target, ctype, atype, normalized=False, stride=None, minmax=False):
    raw = arr.tobytes()
    off = sum(len(c) for c in chunks); pad = (-len(raw)) % 4
    chunks.append(raw + b'\0' * pad)
    bv = {'buffer': 0, 'byteOffset': off, 'byteLength': len(raw)}
    if target: bv['target'] = target
    if stride: bv['byteStride'] = stride
    views.append(bv)
    acc = {'bufferView': len(views) - 1, 'componentType': ctype, 'count': len(arr), 'type': atype}
    if normalized: acc['normalized'] = True
    if minmax: acc['min'] = arr.min(0).tolist(); acc['max'] = arr.max(0).tolist()
    accessors.append(acc); return len(accessors) - 1

total_v = total_t = 0
for mesh in j['meshes']:
    for prim in mesh['primitives']:
        data = {k: read(v) for k, v in prim['attributes'].items()}
        idx = read(prim['indices']).reshape(-1)
        n = len(data['POSITION']); total_v += n; total_t += len(idx) // 3
        new_attrs = {}
        new_attrs['POSITION'] = add(data['POSITION'].astype(np.float32), 34962, 5126, 'VEC3', minmax=True)
        if 'NORMAL' in data:
            nrm = np.clip(np.round(data['NORMAL'] * 127), -127, 127).astype(np.int8)
            nrm4 = np.zeros((n, 4), np.int8); nrm4[:, :3] = nrm
            new_attrs['NORMAL'] = add(nrm4, 34962, 5120, 'VEC3', normalized=True, stride=4)
        if 'JOINTS_0' in data:
            new_attrs['JOINTS_0'] = add(data['JOINTS_0'].astype(np.uint8), 34962, 5121, 'VEC4')
            w = data['WEIGHTS_0'].astype(np.float64); w = w / np.maximum(w.sum(1, keepdims=True), 1e-9)
            wq = np.floor(w * 255).astype(np.int32); wq[np.arange(n), w.argmax(1)] += 255 - wq.sum(1)
            new_attrs['WEIGHTS_0'] = add(wq.astype(np.uint8), 34962, 5121, 'VEC4', normalized=True)
        if '_REGION' in data:
            new_attrs['_REGION'] = add(data['_REGION'].reshape(-1).astype(np.uint16), 34962, 5123, 'SCALAR')
        prim['attributes'] = new_attrs
        prim['indices'] = add(idx.astype(np.uint32), 34963, 5125, 'SCALAR')
for skin in j.get('skins', []):
    ibm = read(skin['inverseBindMatrices'])
    skin['inverseBindMatrices'] = add(ibm.astype(np.float32), None, 5126, 'MAT4')
j['bufferViews'] = views; j['accessors'] = accessors
j['extensionsRequired'] = sorted(set(j.get('extensionsRequired', [])) | {'KHR_mesh_quantization'})
j['extensionsUsed'] = sorted(set(j.get('extensionsUsed', [])) | {'KHR_mesh_quantization'})
body = b''.join(chunks)
j['buffers'] = [{'byteLength': len(body)}]
js = json.dumps(j, separators=(',', ':')).encode(); js += b' ' * ((-len(js)) % 4)
out = b'glTF' + struct.pack('<II', 2, 12 + 8 + len(js) + 8 + len(body)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(body), 0x004E4942) + body
open(dst, 'wb').write(out)
print('vertices', total_v, 'tris', total_t, 'meshes', len(j['meshes']))
print('wrote', dst, len(out) // 1024, 'KB (was', len(b) // 1024, 'KB)')
