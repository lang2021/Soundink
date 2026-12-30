"""Prepare independent trial copies. Never write to input notes."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import re
import shutil
import uuid

MARKER = "soundink-scratch-preview-v1"
MATRIX = """# Preview acceptance

![Preview image](pixel.png)

Body with **bold**, *italic*, `inline code` and [a link](https://example.org).

Linked [`inline code`](https://example.org/code "Code title").

- First
  - Second
    - Third

8. Eight
9. Nine

- [ ] Task

> Quote

| A | B |
| --- | --- |
| North | South |
| East | West |

```swift
let star = 1
```

$$
x^2
$$

```mermaid
flowchart TD
A[Start] --> B[Finish]
```
"""


def prepare(root, sources):
    root = root.resolve()
    marker = root / ".scratch-preview-root"
    if root.exists() and any(root.iterdir()) and not marker.exists():
        raise ValueError("Refusing to use a non-trial directory")
    root.mkdir(parents=True, exist_ok=True)
    marker.write_text(MARKER)
    manifest_file = root / "manifest.json"
    manifest = json.loads(manifest_file.read_text()) if manifest_file.exists() else []
    evidence_file = root / "originals.json"
    evidence = json.loads(evidence_file.read_text()) if evidence_file.exists() else []
    if not manifest:
        pixels = root / 'notes/pixel.png'
        pixels.parent.mkdir(parents=True, exist_ok=True)
        pixels.write_bytes(base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jOZkAAAAASUVORK5CYII='))
        for name, text in [("01-排版与编辑验收.md", MATRIX), ("02-切换与重开.md", "# Second copy\n\nSwitching keeps saved content.\n")]:
            target = root / "notes" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text)
            manifest.append({"path": str(target), "title": target.stem})
    for source in sources:
        source = Path(source).expanduser().resolve(strict=True)
        data = source.read_bytes()
        evidence.append({"path": str(source), "sha256": hashlib.sha256(data).hexdigest()})
        # Per-note namespace prevents unrelated relative assets colliding.
        space = root / "notes" / uuid.uuid4().hex
        dest = space / "document" / source.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        text = data.decode("utf-8-sig")
        transformations = []
        for match in list(re.finditer(r'!?\[[^\]\n]*\]\(([^)\n]+)\)', text)):
            raw = match.group(1).strip().strip('<>')
            if re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', raw) or '#' in raw:
                continue
            raw_path = raw.split(' "')[0]
            asset = (source.parent / raw_path).resolve()
            if asset.suffix.lower() not in {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.wav', '.mp3', '.m4a'} or not asset.is_file():
                continue
            candidate = (dest.parent / raw_path).resolve()
            if not candidate.is_relative_to(space):
                relative = 'attachments/' + asset.name
                candidate = dest.parent / relative
                transformations.append({"from": raw_path, "to": relative})
                text = text.replace('](' + raw_path + ')', '](' + relative + ')')
            candidate.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(asset, candidate)
        dest.write_text(text)
        evidence[-1]["copy"] = str(dest)
        evidence[-1]["attachment_reference_changes"] = transformations
        manifest.append({"path": str(dest), "title": dest.stem})
    manifest_file.write_text(json.dumps(manifest, ensure_ascii=False, indent=2))
    evidence_file.write_text(json.dumps(evidence, ensure_ascii=False, indent=2))
    return manifest


def verify(root):
    for item in json.loads((root / 'originals.json').read_text()):
        if hashlib.sha256(Path(item['path']).read_bytes()).hexdigest() != item['sha256']:
            raise ValueError('Original note changed during trial: ' + item['path'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--note', action='append', default=[])
    parser.add_argument('--verify', action='store_true')
    args = parser.parse_args()
    if args.verify:
        verify(args.root)
        print('Original note hashes unchanged')
    else:
        print('Trial copies:', len(prepare(args.root, args.note)))
