"""Headless Blender: Z-Anatomy muscular + skeletal FBX -> one rigged, decimated GLB.

Usage: python -I export_figure.py <muscles.fbx> <skeleton.fbx> <skin.fbx> <out.blend> <muscle_tris> <bone_tris> <skin_tris>
Then: python -I export_glb.py <out.blend> <out.glb> 0
"""
import bpy, sys, re, json
import numpy as np
from mathutils import Vector

src_m, src_s, src_k, dst = sys.argv[-7], sys.argv[-6], sys.argv[-5], sys.argv[-4]
TARGET_M, TARGET_B, TARGET_K = int(sys.argv[-3]), int(sys.argv[-2]), int(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)

# ---- import both systems, remembering which objects belong to which -------------------------
bpy.ops.import_scene.fbx(filepath=src_m)
muscle_objs = {o.name for o in bpy.data.objects if o.type == 'MESH'}
bpy.ops.import_scene.fbx(filepath=src_s)
bone_objs = {o.name for o in bpy.data.objects if o.type == 'MESH'} - muscle_objs
bpy.ops.import_scene.fbx(filepath=src_k)
skin_objs = {o.name for o in bpy.data.objects if o.type == 'MESH'} - muscle_objs - bone_objs
# The body-surface file: regions of skin (.l/.r and midline), plus hairs and landmark patches we leave out.
DROP_K = re.compile(r'\.j$|\.\d+$|cross section|hair|eyelash|urogenital|anal region', re.I)
DROP_M = re.compile(r'bursa|fascia|sheath|septum|cross section|retinacul|membrane|ligament|trochlea|subcutaneous|aponeurosis|galea|iliotibial tract|iliopectineal arch|anal|coccygeus|pubo-|levator ani|perine|bulbospong|ischiocavern|cremaster|dartos|sphincter|urethr', re.I)
# The skeleton file carries landmark patches (.i/.j) and muscle attachment areas (.ol/.er …); keep only real bones.
DROP_B = re.compile(r'\.(i|j|ol|or|el|er|e\d+l|e\d+r|o\d+l|o\d+r|\d+)$|cross section|take a picture|incus|malleus|stapes|cells of ethmoid|sinus', re.I)
meshes = []
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    if o.name in muscle_objs and not DROP_M.search(o.name): meshes.append((o, 'muscle'))
    elif o.name in bone_objs and not DROP_B.search(o.name): meshes.append((o, 'bone'))
    elif o.name in skin_objs and not DROP_K.search(o.name): meshes.append((o, 'skin'))
print('kept', sum(1 for _, k in meshes if k == 'muscle'), 'muscles,', sum(1 for _, k in meshes if k == 'bone'), 'bones,', sum(1 for _, k in meshes if k == 'skin'), 'skin regions')

# ---- bake every object to world space (before touching the hierarchy), decimated ------------
tri = lambda o: sum(len(p.vertices) - 2 for p in o.data.polygons)
tot = {k: sum(tri(o) for o, kk in meshes if kk == k) for k in ('muscle', 'bone', 'skin')}
ratio = {'muscle': TARGET_M / tot['muscle'], 'bone': TARGET_B / tot['bone'], 'skin': TARGET_K / max(tot['skin'], 1)}
print('source tris', tot, 'ratios', {k: round(v, 4) for k, v in ratio.items()})
dg = bpy.context.evaluated_depsgraph_get()
verts, faces, region, names, kinds = [], [], [], [], []
kverts, kfaces, kregion, knames = [], [], [], []
base = 0; kbase = 0
for (o, kind) in meshes:
    n = tri(o)
    r = 1.0 if kind == 'skin' else max(ratio[kind], min(1.0, 80 / max(n, 1)))   # the skin is decimated after welding
    mod = o.modifiers.new('dec', 'DECIMATE'); mod.ratio = r; mod.use_collapse_triangulate = True
    dg.update()
    ev = o.evaluated_get(dg); m = ev.to_mesh()
    mw = np.array(o.matrix_world)
    co = np.empty(len(m.vertices) * 3); m.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
    co = co @ mw[:3, :3].T + mw[:3, 3]
    mirrored = np.linalg.det(mw[:3, :3]) < 0   # negative scale flips the winding
    if kind == 'skin':
        kverts.append(co); i = len(knames)
        for p in m.polygons:
            vs = [kbase + v for v in p.vertices]
            if mirrored: vs.reverse()
            for k in range(1, len(vs) - 1): kfaces.append((vs[0], vs[k], vs[k + 1]))
        kregion.append(np.full(len(co), i, np.int32)); knames.append(o.name); kbase += len(co)
    else:
        verts.append(co); i = len(names)
        for p in m.polygons:
            vs = [base + v for v in p.vertices]
            if mirrored: vs.reverse()
            for k in range(1, len(vs) - 1): faces.append((vs[0], vs[k], vs[k + 1]))
        region.append(np.full(len(co), i, np.int32)); names.append(o.name); kinds.append(kind); base += len(co)
    ev.to_mesh_clear()
V = np.vstack(verts); R = np.concatenate(region)
VK = np.vstack(kverts); RK = np.concatenate(kregion); kkinds = ['skin'] * len(knames)
# The skin comes as separate region patches that share their boundary vertices: weld them into one surface so the
# skin stretches across joints instead of tearing open at the seams.
_, first, inv = np.unique(np.round(VK, 5), axis=0, return_index=True, return_inverse=True)
inv = inv.reshape(-1); VK = VK[first]; RK = RK[first]
kfaces = [tuple(inv[v] for v in f) for f in kfaces]
kfaces = [f for f in kfaces if len(set(f)) == 3]
print('skin welded to', len(VK), 'verts,', len(kfaces), 'tris')
# Decimate the welded surface as one mesh, then give each new vertex the region of the nearest original one.
from mathutils import kdtree
_tmp = bpy.data.meshes.new('SkinTmp'); _tmp.from_pydata([tuple(v) for v in VK], [], kfaces); _tmp.validate()
_tob = bpy.data.objects.new('SkinTmp', _tmp); bpy.context.scene.collection.objects.link(_tob)
_mod = _tob.modifiers.new('dec', 'DECIMATE'); _mod.ratio = TARGET_K / max(len(kfaces), 1); _mod.use_collapse_triangulate = True
dg.update(); _ev = _tob.evaluated_get(dg).to_mesh()
_co = np.empty(len(_ev.vertices) * 3); _ev.vertices.foreach_get('co', _co); VK2 = _co.reshape(-1, 3)
kfaces = []
for pl in _ev.polygons:
    vs = list(pl.vertices)
    for k in range(1, len(vs) - 1): kfaces.append((vs[0], vs[k], vs[k + 1]))
_kd = kdtree.KDTree(len(VK)); [_kd.insert(Vector(v), i) for i, v in enumerate(VK)]; _kd.balance()
RK = np.array([RK[_kd.find(Vector(v))[1]] for v in VK2], np.int32); VK = VK2
bpy.data.objects.remove(_tob, do_unlink=True)
print('skin decimated to', len(VK), 'verts,', len(kfaces), 'tris')
B = {n: (V[R == i].min(0), V[R == i].max(0)) for i, n in enumerate(names)}
def find(pat):
    rx = re.compile(pat, re.I)
    hits = [n for n in B if rx.search(n)]
    if not hits: raise SystemExit('landmark not found: ' + pat)
    return hits[0]
lo = np.min([b[0] for b in B.values()], 0); hi = np.max([b[1] for b in B.values()], 0)
print('bounds', lo.round(3), hi.round(3))
ra = B[find(r'^Rectus abdominis.*\.l$')]; lt = B[find(r'^Longissimus thoracis.*\.l$')]
front_is_negY = (ra[0][1] + ra[1][1]) < (lt[0][1] + lt[1][1])
left_is_posX = (ra[0][0] + ra[1][0]) > 0
print('front -Y:', front_is_negY, ' left +X:', left_is_posX)
flip = not front_is_negY
if flip != (not left_is_posX): raise SystemExit('model is mirrored; unexpected')
sx = 1 if left_is_posX else -1
fy = -1 if front_is_negY else 1

def centre(n): return (B[n][0] + B[n][1]) / 2
def L(pat): return find(pat + r'.*\.l$')
def P(x, y, z): return np.array([x, y, z], float)
# Joints from bone landmarks (left side), which are far more exact than muscle bounding boxes.
hum = L(r'^Humerus'); rad = L(r'^Radius'); uln = L(r'^Ulna'); fem = L(r'^Femur'); tib = L(r'^Tibia'); tal = L(r'^Talus')
cap = L(r'^Capitate bone'); mc3 = L(r'^Third metacarpal'); pp = [L(rf'^Proximal phalanx of {w} finger of hand') for w in ('second', 'third', 'fourth', 'fifth')]
dp = [L(rf'^Distal phalanx of {w} finger of hand') for w in ('second', 'third', 'fourth', 'fifth')]
mc1 = L(r'^First metacarpal'); dp1 = L(r'^Distal phalanx of first finger of hand'); mt = L(r'^Second metatarsal'); dpf = L(r'^Distal phalanx of second finger of foot')
def top(n): return B[n][1][2]
def bot(n): return B[n][0][2]
shoulder = P(centre(hum)[0], centre(hum)[1], top(hum) - 0.025)                  # humeral head centre
elbow = P((centre(rad)[0] + centre(uln)[0]) / 2, (centre(rad)[1] + centre(uln)[1]) / 2, bot(hum) + 0.012)
wrist = P(centre(cap)[0], centre(cap)[1], top(cap) + 0.005)
knuckle = P(np.mean([centre(n)[0] for n in pp]), np.mean([centre(n)[1] for n in pp]), np.mean([top(n) for n in pp]))
pip = P(np.mean([centre(n)[0] for n in pp]), np.mean([centre(n)[1] for n in pp]), np.mean([bot(n) for n in pp]))   # middle joints
fingertip = P(np.mean([centre(n)[0] for n in dp]), np.mean([centre(n)[1] for n in dp]), np.mean([bot(n) for n in dp]))
thumb_base = P(centre(mc1)[0], centre(mc1)[1], top(mc1))
thumb_tip = P(centre(dp1)[0], centre(dp1)[1], bot(dp1))
hip = P(centre(fem)[0] - sx * 0.0, centre(fem)[1], top(fem) - 0.025)             # femoral head centre is near the top of the femur
hip = P(B[fem][1][0] - sx * 0.055 if sx > 0 else B[fem][0][0] + 0.055, centre(fem)[1], top(fem) - 0.025)
knee = P(centre(fem)[0], centre(fem)[1], bot(fem) + 0.02)
ankle = P(centre(tal)[0], centre(tal)[1], centre(tal)[2] + 0.01)
toe = P(centre(dpf)[0], centre(dpf)[1], centre(dpf)[2])
rab = L(r'^Rectus abdominis'); erc = L(r'^Longissimus thoracis')
midY = (centre(rab)[1] + centre(erc)[1]) / 2
shZ = shoulder[2]
spine = {
    'Hips': P(0, midY, hip[2] + 0.06), 'Spine': P(0, midY, hip[2] + 0.14), 'Spine1': P(0, midY, hip[2] + 0.24),
    'Spine2': P(0, midY, hip[2] + 0.33), 'Neck': P(0, midY, shZ + 0.03), 'Head': P(0, midY + fy * 0.01, shZ + 0.11),
    'HeadTop': P(0, midY + fy * 0.01, hi[2]),
}
print('joints: shoulder', shoulder.round(3), 'elbow', elbow.round(3), 'wrist', wrist.round(3), 'knuckle', knuckle.round(3), 'tip', fingertip.round(3))
print('        hip', hip.round(3), 'knee', knee.round(3), 'ankle', ankle.round(3), 'toe', toe.round(3))

def mirror(p): return P(-p[0], p[1], p[2])
bones = {
    'Hips': (spine['Hips'], spine['Spine'], None), 'Spine': (spine['Spine'], spine['Spine1'], 'Hips'),
    'Spine1': (spine['Spine1'], spine['Spine2'], 'Spine'), 'Spine2': (spine['Spine2'], spine['Neck'], 'Spine1'),
    'Neck': (spine['Neck'], spine['Head'], 'Spine2'), 'Head': (spine['Head'], spine['HeadTop'], 'Neck'),
    'HeadTop_End': (spine['HeadTop'], spine['HeadTop'] + P(0, 0, .05), 'Head'),
}
for side in ('Left', 'Right'):
    m = (lambda p: p) if (side == 'Left') == (sx > 0) else mirror
    sh, el, wr, kn_, pj, ft, tb, tt, hp, kn, an, to = map(m, (shoulder, elbow, wrist, knuckle, pip, fingertip, thumb_base, thumb_tip, hip, knee, ankle, toe))
    bones[side + 'Shoulder'] = (spine['Neck'], sh, 'Spine2')
    bones[side + 'Arm'] = (sh, el, side + 'Shoulder'); bones[side + 'ForeArm'] = (el, wr, side + 'Arm')
    bones[side + 'Hand'] = (wr, kn_, side + 'ForeArm')
    bones[side + 'Fingers'] = (kn_, pj, side + 'Hand'); bones[side + 'Fingers2'] = (pj, ft, side + 'Fingers')
    bones[side + 'FingersEnd'] = (ft, ft + (ft - pj) * .3, side + 'Fingers2')
    bones[side + 'Thumb'] = (tb, tt, side + 'Hand'); bones[side + 'ThumbEnd'] = (tt, tt + (tt - tb) * .3, side + 'Thumb')
    bones[side + 'UpLeg'] = (hp, kn, 'Hips'); bones[side + 'Leg'] = (kn, an, side + 'UpLeg')
    bones[side + 'Foot'] = (an, to, side + 'Leg'); bones[side + 'FootEnd'] = (to, to + (to - an) * .2, side + 'Foot')

if flip: V[:, 0] *= -1; V[:, 1] *= -1; VK[:, 0] *= -1; VK[:, 1] *= -1
V[:, 2] -= lo[2]; VK[:, 2] -= lo[2]
for b in bones.values():
    if flip: b[0][0] *= -1; b[0][1] *= -1; b[1][0] *= -1; b[1][1] *= -1
    b[0][2] -= lo[2]; b[1][2] -= lo[2]
print('merged verts', len(V), 'tris', len(faces), '| skin verts', len(VK), 'tris', len(kfaces))

# ---- skin weights ---------------------------------------------------------------------------
LIMB = ('UpLeg', 'Leg', 'Foot', 'Arm', 'ForeArm', 'Hand', 'Fingers', 'Fingers2', 'Thumb')
PRIMARY_M = [
    (r'of hand|pollicis|opponens|digiti minimi of hand|lumbrical|interosse|palmaris brevis', 'Hand'),
    (r'of foot|hallucis|digiti minimi of foot|plantae|extensor digitorum brevis|flexor digitorum brevis', 'Foot'),
    (r'gluteus|iliacus|psoas', 'Hips'),
    (r'tensor fasciae|piriformis|obturator|gemellus|quadratus femoris|pectineus|vastus|rectus femoris|sartorius|adductor|gracilis|biceps femoris|semitendinosus|semimembranosus', 'UpLeg'),
    (r'calcaneal tendon|gastrocnemius|soleus|plantaris|tibialis|fibularis|peroneus|extensor digitorum longus|flexor digitorum longus|extensor hallucis longus|flexor hallucis longus|popliteus', 'Leg'),
    (r'of foot|hallucis brevis|digiti minimi of foot|plantae|lumbrical.*foot|interosse.*foot|extensor digitorum brevis|extensor hallucis brevis|flexor digitorum brevis|abductor hallucis|adductor hallucis', 'Foot'),
    (r'deltoid|biceps brachii|brachialis|coracobrachialis|triceps|anconeus', 'Arm'),
    (r'brachioradialis|carpi|pronator|supinator|palmaris|flexor digitorum|extensor digitorum|pollicis longus|extensor indicis|extensor digiti minimi|pollicis brevis$|abductor pollicis longus', 'ForeArm'),
    (r'of hand|pollicis brevis|opponens|digiti minimi of hand|lumbrical|interosse|adductor pollicis|palmaris brevis', 'Hand'),
    (r'trapezius|levator scapulae|rhomboid|supraspinatus|infraspinatus|teres|subscapularis|serratus anterior|pectoralis|subclavius|latissimus', 'Spine2'),
    (r'abdominis|oblique|quadratus lumborum|cremaster|pyramidalis|linea alba', 'Spine'),
    (r'iliocostalis|longissimus|spinalis|multifidus|rotatores|intertransvers|interspinal|semispinalis|splenius|erector', 'Spine1'),
    (r'capitis|sternocleidomastoid|scalen|hyoid|longus colli|longus capitis|platysma|digastric|stylo|genio|rectus capitis|obliquus capitis|arytenoid|cricoid|thyroid|constrictor|geniohyoid|mylohyoid', 'Neck'),
    (r'bucinator|tarsus|nasolabialis|temporoparietalis|tendinous ring|masseter|temporal|pterygoid|zygomatic|orbicularis|levator labii|depressor|mentalis|buccinator|nasalis|procerus|frontalis|occipit|auricular|risorius|corrugator|levator anguli|levator palpebrae|rectus|oblique|tongue|glossus|palat|uvula|stapedius|tensor tympani|veli|tensor', 'Head'),
    (r'costarum|intercostal|diaphragm|transversus thoracis|subcostal|levatores costarum|serratus posterior', 'Spine1'),
    (r'pubo-|pelvic|levator ani|coccygeus|sphincter|bulbospongiosus|ischiocavernosus|perine|transverse perineal', 'Hips'),
]
PRIMARY_B = [
    (r'first finger of hand|first metacarpal', 'Thumb'),
    (r'proximal phalanx .* of hand', 'Fingers'), (r'phalanx .* of hand', 'Fingers2'),
    (r'metacarpal|scaphoid|lunate|triquetrum|pisiform|trapezium|trapezoid|capitate|hamate', 'Hand'),
    (r'^radius|^ulna', 'ForeArm'), (r'^humerus', 'Arm'),
    (r'phalanx .* of foot|metatarsal|cuneiform|cuboid|navicular|talus|calcaneus|sesamoid', 'Foot'),
    (r'^tibia|^fibula|patella', 'Leg'), (r'^femur', 'UpLeg'),
    (r'hip bone|sacrum|coccyx|vertebra l[345]', 'Hips'),
    (r'vertebra l|vertebra t1[012]', 'Spine'),
    (r'vertebra t[5-9]|(fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth) rib|costal cartilage of (fifth|sixth|seventh|eighth|ninth|tenth)', 'Spine1'),
    (r'vertebra t|rib|sternum|costal|clavicle|scapula', 'Spine2'),
    (r'vertebra c|atlas|axis|hyoid|cartilage', 'Neck'),
    (r'.', 'Head'),
]
PRIMARY_K = [
    (r'digits of hand|nail plate\.|perionyx\.|lunula\.', 'Fingers'),
    (r'thenar|hypothenar|palm|dorsum of hand|metacarpal|carpal|wrist', 'Hand'),
    (r'forearm|antebrachial|cubital|elbow|olecranon', 'ForeArm'),
    (r'deltoid|brachial|axilla|of arm', 'Arm'),
    (r'digits of foot|nail plate \(foot\)|perionyx \(foot\)|lunula \(foot\)|hallucial|toe', 'Foot'),
    (r'foot|heel|plantar|sole|calcaneal|ankle|malleol|tarsal|metatarsal', 'Foot'),
    (r'of leg|crural|sural|calf|popliteal|knee|patellar|genual', 'Leg'),
    (r'thigh|femoral|gluteal fold', 'UpLeg'),
    (r'gluteal|hip region|inguinal|pubic|urogenital|anal|perine|sacral|coccygeal', 'Hips'),
    (r'abdom|epigastric|hypochondriac|umbilical|hypogastric|lumbar|flank', 'Spine'),
    (r'thora|pectoral|mammary|sternal|clavicular|scapular|deltopectoral|axillary|back', 'Spine2'),
    (r'neck|cervical|hyoid|carotid|sternocleidomastoid|submandibular|submental|nuchal', 'Neck'),
    (r'.', 'Head'),
]
def primary_bone(name, kind):
    low = name.lower(); side = 'Left' if name.endswith('.l') else 'Right' if name.endswith('.r') else None
    for pat, bone in (PRIMARY_M if kind == 'muscle' else PRIMARY_B if kind == 'bone' else PRIMARY_K):
        if re.search(pat, low):
            if bone in LIMB: return (side or 'Left') + bone
            return bone
    return None
bone_names = list(bones.keys())
def skin_weights(V, R, names, kinds):
    H = np.array([bones[b][0] for b in bone_names]); T = np.array([bones[b][1] for b in bone_names])
    def seg_dist(P_, h, t):
        d = t - h; l2 = (d * d).sum()
        u = ((P_ - h) @ d) / l2
        uc = np.clip(u, 0, 1)
        return np.linalg.norm(P_ - (h + uc[:, None] * d), axis=1), u
    D = np.empty((len(V), len(bone_names))); U = np.empty_like(D)
    for j, b in enumerate(bone_names): D[:, j], U[:, j] = seg_dist(V, H[j], T[j])
    SIG = 0.07
    W = np.exp(-(D / SIG) ** 2)
    # Leaf "End" bones never deform anything.
    for j, b in enumerate(bone_names):
        if b.endswith('End'): W[:, j] = 0
    # Each part is pulled toward its own bone with an additive bias. A muscle that crosses a joint keeps its origin on the
    # parent bone and lets its far end go with the child, blended over the first and last stretch of the bone.
    PARENT = {'UpLeg': 'Hips', 'Leg': 'UpLeg', 'Foot': 'Leg', 'Arm': 'Shoulder', 'ForeArm': 'Arm', 'Hand': 'ForeArm',
              'Fingers': 'Hand', 'Fingers2': 'Fingers', 'Thumb': 'Hand'}
    CHILD = {'UpLeg': 'Leg', 'Leg': 'Foot', 'Arm': 'ForeArm', 'ForeArm': 'Hand', 'Hand': 'Fingers', 'Fingers': 'Fingers2'}
    def related(pb, table):
        side = 'Left' if pb.startswith('Left') else 'Right' if pb.startswith('Right') else ''
        base = pb[len(side):]
        rel = table.get(base)
        if rel is None: return None
        name = (side + rel) if rel not in TRUNK_NAMES else rel
        return name if name in bone_names else None
    TRUNK_NAMES = ('Hips', 'Spine', 'Spine1', 'Spine2', 'Neck', 'Head')
    BIAS = 3.0
    counts, unassigned = {}, []
    for i, n in enumerate(names):
        pb = primary_bone(n, kinds[i])
        mask = R == i
        if not (pb and pb in bone_names):
            unassigned.append(n); continue
        j = bone_names.index(pb)
        low = n.lower()
        # The bias covers the bone's own span only (no end caps), so a tendon running past the knuckles follows the fingers.
        reach = 0.11 if any(pb.endswith(s) for s in ('ForeArm', 'Hand', 'Thumb', 'Fingers', 'Fingers2')) else 0.3
        near = mask & (D[:, j] < reach) & (U[:, j] > -0.15) & (U[:, j] < 1.15)
        u = U[near, j]
        share_parent = np.zeros(len(u)); share_child = np.zeros(len(u))
        if kinds[i] in ('muscle', 'skin') and any(pb.endswith(s) for s in LIMB):
            # Muscles that start on the pelvis (hamstrings, adductors) have their origin well below the hip joint.
            origin = 0.25 if re.search(r'biceps femoris|semitendinosus|semimembranosus|adductor|gracilis|pectineus', low) else 0.05 if 'deltoid' in low else 0.12
            pj = related(pb, PARENT); cj = related(pb, CHILD)
            if pj: share_parent = np.clip((origin - u) / origin, 0, 1)
            if cj: share_child = np.clip((u - 0.88) / 0.12, 0, 1)
            share_child = np.minimum(share_child, 1 - share_parent)
            # Beyond the origin zone the parent bone has no say, so a deltoid belly goes with the arm, not the clavicle.
            if pj: W[near, bone_names.index(pj)] = W[near, bone_names.index(pj)] * share_parent + BIAS * share_parent
            if cj: W[near, bone_names.index(cj)] += BIAS * share_child
        W[near, j] += BIAS * (1 - share_parent - share_child)
        counts[pb] = counts.get(pb, 0) + 1
    # A trunk muscle (lats, pecs, teres major, scapula…) may follow a limb bone only at its insertion, i.e. where the vertex
    # lies within a few centimetres of that bone; otherwise the limb hanging alongside would drag the whole sheet with it.
    limb_cols = [j for j, b in enumerate(bone_names) if any(b.endswith(s) for s in LIMB)]
    for i, n in enumerate(names):
        pb = primary_bone(n, kinds[i])
        if pb in TRUNK_NAMES:
            mask = R == i
            cut = 0.09 if kinds[i] == 'skin' else 0.04
        W[np.ix_(mask, limb_cols)] *= np.clip(1 - D[np.ix_(mask, limb_cols)] / cut, 0, 1) ** 2
    print('primary counts', counts); print('unassigned', unassigned[:30])
    order = np.argsort(-W, axis=1)[:, :4]
    top = np.take_along_axis(W, order, 1)
    top = top / np.maximum(top.sum(1, keepdims=True), 1e-9)
    top[top < 0.01] = 0; top = top / np.maximum(top.sum(1, keepdims=True), 1e-9)


    return order, top

def smooth_weights(order, top, faces, n, rounds=4):
    # Laplacian smoothing of the dense weight rows over the mesh, so seams between regions blend instead of jumping.
    nb = len(bone_names)
    Wd = np.zeros((n, nb))
    np.add.at(Wd, (np.repeat(np.arange(n), 4), order.reshape(-1)), top.reshape(-1))
    f = np.array(faces); e = np.vstack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    a = np.concatenate([e[:, 0], e[:, 1]]); b = np.concatenate([e[:, 1], e[:, 0]])
    deg = np.bincount(a, minlength=n).astype(float)
    for _ in range(rounds):
        acc = np.zeros_like(Wd); np.add.at(acc, a, Wd[b])
        Wd = (Wd + acc) / (1 + deg)[:, None]
    o2 = np.argsort(-Wd, axis=1)[:, :4]; t2 = np.take_along_axis(Wd, o2, 1)
    t2 = t2 / np.maximum(t2.sum(1, keepdims=True), 1e-9)
    return o2, t2
order, top = skin_weights(V, R, names, kinds)
# The skin deforms like the body under it: each skin vertex takes the weights of the nearest figure vertices
# (muscle or bone), distance-weighted, then the result is smoothed over the surface.
def transfer_weights(order, top, Vsrc, Vdst, k=8):
    nb = len(bone_names); n = len(Vsrc)
    Wd = np.zeros((n, nb))
    np.add.at(Wd, (np.repeat(np.arange(n), 4), order.reshape(-1)), top.reshape(-1))
    from mathutils import kdtree
    kd = kdtree.KDTree(n)
    for i, v in enumerate(Vsrc): kd.insert(Vector(v), i)
    kd.balance()
    out = np.zeros((len(Vdst), nb))
    for i, v in enumerate(Vdst):
        hits = kd.find_n(Vector(v), k)
        wsum = 0.0
        for (_, idx, dist) in hits:
            w = 1.0 / (dist + 0.005); out[i] += w * Wd[idx]; wsum += w
        out[i] /= max(wsum, 1e-9)
    o2 = np.argsort(-out, axis=1)[:, :4]; t2 = np.take_along_axis(out, o2, 1)
    t2 = t2 / np.maximum(t2.sum(1, keepdims=True), 1e-9)
    return o2, t2
korder, ktop = transfer_weights(order, top, V, VK)
korder, ktop = smooth_weights(korder, ktop, kfaces, len(VK), rounds=3)

# ---- build Blender mesh + armature ----------------------------------------------------------
me = bpy.data.meshes.new('Figure')
me.from_pydata([tuple(v) for v in V], [], faces)
me.validate(clean_customdata=False)
for p in me.polygons: p.use_smooth = True
attr = me.attributes.new('_REGION', 'INT', 'POINT'); attr.data.foreach_set('value', R.astype(np.int32))
ob = bpy.data.objects.new('Figure', me); bpy.context.scene.collection.objects.link(ob)
ob['regions'] = json.dumps([('Bone: ' + n) if k == 'bone' else n for n, k in zip(names, kinds)])
def assign_groups(ob, V, order, top):
    vgs = {b: ob.vertex_groups.new(name=b) for b in bone_names}
    for vi in range(len(V)):
        for k in range(4):
            w = float(top[vi, k])
            if w > 0: vgs[bone_names[order[vi, k]]].add([vi], w, 'REPLACE')
assign_groups(ob, V, order, top)
kme = bpy.data.meshes.new('Skin'); kme.from_pydata([tuple(v) for v in VK], [], kfaces); kme.validate(clean_customdata=False)
for p in kme.polygons: p.use_smooth = True
kattr = kme.attributes.new('_REGION', 'INT', 'POINT'); kattr.data.foreach_set('value', RK.astype(np.int32))
kob = bpy.data.objects.new('Skin', kme); bpy.context.scene.collection.objects.link(kob)
kob['regions'] = json.dumps(knames)
assign_groups(kob, VK, korder, ktop)
arm = bpy.data.armatures.new('Armature'); armob = bpy.data.objects.new('Armature', arm)
bpy.context.scene.collection.objects.link(armob)
bpy.context.view_layer.objects.active = armob; armob.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
ebs = {}
for b in bone_names:
    h, t, par = bones[b]
    eb = arm.edit_bones.new(b); eb.head = Vector(h); eb.tail = Vector(t); ebs[b] = eb
for b in bone_names:
    par = bones[b][2]
    if par: ebs[b].parent = ebs[par]
bpy.ops.object.mode_set(mode='OBJECT')
for mesh_ob in (ob, kob):
    mesh_ob.parent = armob
    mod = mesh_ob.modifiers.new('Armature', 'ARMATURE'); mod.object = armob
for o in list(bpy.data.objects):
    if o not in (ob, kob, armob): bpy.data.objects.remove(o, do_unlink=True)
bb = np.array([ob.matrix_world @ Vector(c) for c in ob.bound_box]); print('mesh bounds', bb.min(0).round(3), bb.max(0).round(3))
bpy.ops.wm.save_as_mainfile(filepath=dst)
print('saved', dst)
