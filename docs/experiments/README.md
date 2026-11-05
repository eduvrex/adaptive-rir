# Lift lab experiment

`lift-lab.html` is a single-file Three.js page that animates the four main lifts on an anatomical figure and tints each muscle as it works. It is published as a Claude artifact; the app itself does not ship it.

**Not included in this repository:** the built page (`lift-lab.html`, about 9 MB) and the model it embeds (`zanatomy-figure.glb`, about 6.8 MB). Only the page template and the build scripts are here; follow *Rebuilding the model* below to produce both files locally.

## Files

- `lift-lab-template.html` – the page source, with a `__MODEL_B64__` placeholder for the model.
- `zanatomy-figure.glb` (not committed; built by the steps below) – the figure: muscles and skeleton as one skinned mesh (about 230k triangles) plus a second skinned mesh, `Skin`, the welded body surface (about 48k triangles), both on a 30-bone armature. Each mesh carries a per-vertex `_REGION` attribute that indexes the names stored in its node's `regions` extra (bones are prefixed `Bone: `).
- `build.py` – embeds the model into the template and writes `lift-lab.html`.
- `tools/export_figure.py` – rebuilds the figure from the Z-Anatomy FBX files with Blender's Python module: keeps muscles, tendons, real bones and the skin regions (drops fasciae, bursae, sheaths, hairs and the landmark and attachment patches), decimates each object, bakes everything to metres on the floor, reads joint positions off the bones (humerus, radius, capitate, phalanges, femur, talus…), builds the armature, weights vertices by distance to bone segments with a bias toward each part's own bone (a muscle that crosses a joint keeps its origin on the parent bone), welds the skin patches into one surface, gives each skin vertex the skinning of the body beneath it and smooths the result, leaves out the genital regions, and saves a `.blend`.
- `tools/export_glb.py` – exports that `.blend` to GLB.
- `tools/shrink_glb.py` – quantises the GLB (byte normals and skin weights, 16-bit region ids) without Draco, which the page's loader does not have.

## Rebuilding the model

```bash
uv venv --python 3.13 .venv && uv pip install --python .venv/bin/python bpy==5.2.3 numpy
git clone --filter=blob:none --no-checkout --depth 1 -b PC-Version https://github.com/LluisV/Z-Anatomy zrepo
git -C zrepo checkout HEAD -- "Resources/Models/FBX/MuscularSystem100.fbx" "Resources/Models/FBX/SkeletalSystem100.fbx" "Resources/Models/FBX/Regions of human body100.fbx"
.venv/bin/python -I tools/export_figure.py zrepo/Resources/Models/FBX/MuscularSystem100.fbx zrepo/Resources/Models/FBX/SkeletalSystem100.fbx "zrepo/Resources/Models/FBX/Regions of human body100.fbx" out/figure.blend 150000 70000 45000
.venv/bin/python -I tools/export_glb.py out/figure.blend out/figure.glb 0
python3 -I tools/shrink_glb.py out/figure.glb zanatomy-figure.glb
python3 build.py
```

## Attribution

The figure is derived from the muscular system, skeletal system and body regions of [Z-Anatomy](https://www.z-anatomy.com) (models by the Z-Anatomy project, distributed in the Z-Anatomy PC application repository by Lluís Vinent Juanico), licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The simplified, rigged model in this folder is a derivative and carries the same licence. Anything that ships this model must keep this credit.
