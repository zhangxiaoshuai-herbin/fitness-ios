"""Build an offline UI and reuse the same immutable pose manifest as the web worker."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import urllib.request

ROOT = Path(__file__).resolve().parent
WEB = ROOT.parent / 'web'
DIST = WEB / 'dist'
OUT = ROOT / 'app/build/generated/fitness'
CACHE = Path(os.environ.get('FITNESS_POSE_DIR', ROOT / 'build/pose'))
MANIFEST = (WEB / 'worker/pose-assets.mjs').read_text(encoding='utf8')
PACKAGE = re.search(r"const posePackage = '([^']+)';", MANIFEST)[1]


def bundle():
    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / 'pose').mkdir(parents=True)
    for path in DIST.iterdir():
        if path.is_file() and path.suffix in {'.js', '.css', '.html', '.webp', '.txt'}:
            shutil.copyfile(path, OUT / path.name)
    index = (OUT / 'index.html').read_text(encoding='utf8')
    assert index.count('</head>') == 1
    (OUT / 'index.html').write_text(index.replace('</head>', '<script src="android.js" defer></script>\n</head>'), encoding='utf8')
    shutil.copyfile(ROOT / 'android.js', OUT / 'android.js')
    entries = re.findall(r"\['/pose/([\w.]+)', \{\s*url: (posePackage\+)?'([^']+)',\s*type: '[^']+',\s*size: (\d+),\s*sha: '([0-9a-f]{64})'", MANIFEST)
    if len(entries) != 4:
        raise ValueError('Unexpected pose manifest')
    CACHE.mkdir(parents=True, exist_ok=True)
    for name, prefix, url, size, sha in entries:
        cached = CACHE / name
        if cached.exists():
            data = cached.read_bytes()
        else:
            with urllib.request.urlopen((PACKAGE if prefix else '') + url, timeout=90) as response:
                data = response.read(int(size) + 1)
        if len(data) != int(size) or hashlib.sha256(data).hexdigest() != sha:
            raise ValueError('Invalid pose file: ' + name)
        if not cached.exists():
            cached.write_bytes(data)
        (OUT / 'pose' / name).write_bytes(data)


if __name__ == '__main__':
    bundle()
