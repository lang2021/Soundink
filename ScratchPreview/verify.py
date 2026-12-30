"""Gate: original manuscript sources must remain byte-identical to the pinned import."""
import hashlib
import json
from pathlib import Path
root = Path(__file__).resolve().parent
manifest = json.loads((root / 'upstream-manifest.json').read_text())
for name, expected in manifest['files'].items():
    path = root / 'upstream' / name
    actual = hashlib.sha256(path.read_bytes()).hexdigest()
    if actual != expected:
        raise SystemExit('Pinned Scratch source changed: ' + name)
print('Pinned Scratch source verified:', len(manifest['files']), 'files')
