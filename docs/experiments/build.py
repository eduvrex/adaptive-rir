"""Build docs/experiments/lift-lab.html: the template with the rigged muscle model embedded as base64.

zanatomy-figure.glb is produced by tools/export_figure.py, export_glb.py and shrink_glb.py (see README.md). Run from this directory: python3 build.py
"""
import base64, pathlib
here = pathlib.Path(__file__).parent
template = (here / "lift-lab-template.html").read_text()
model = base64.b64encode((here / "zanatomy-figure.glb").read_bytes()).decode()
(here / "lift-lab.html").write_text(template.replace("__MODEL_B64__", model))
print("wrote lift-lab.html")
