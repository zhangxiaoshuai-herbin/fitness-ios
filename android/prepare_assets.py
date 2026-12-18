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


# Keep platform-specific instructions out of the browser release.
APP_TEXT = {
    '正在准备本机识别，首次需下载约 16 MB…': '正在本机加载动作分析模型…',
    '正在打开本机识别，首次需下载约 16 MB。': '正在本机加载拍照识别模型。',
    '请检查网络或录像格式，也可以直接手动记次数。': '请检查录像格式，也可以直接手动记次数。',
    '请检查网络或换用较新的浏览器。': '请检查 Android 系统 WebView 是否需要更新。',
    '此浏览器可校准取景，录像需要支持 MediaRecorder 的浏览器。': '当前设备可校准取景，暂时无法录像。可以从相册导入。',
    '无法使用摄像头，请通过支持摄像头的浏览器打开 HTTPS 网页。': '暂时无法使用摄像头，请检查相机权限和系统 WebView。',
    '请确认本机空间和浏览器存储权限': '请检查手机剩余空间',
    '浏览器无法长期保存这次进度，请保留当前标签页。': '这次进度未能写入手机，请暂时不要退出应用。',
    '当前进度仅保留在此标签页。': '进度暂未写入手机，退出应用可能丢失。',
    '当前浏览器': '本机',
    '这个浏览器': '本机',
    '此浏览器中的原片': '应用内的原片',
    '浏览器存储': '手机存储',
    '浏览器': '应用',
}


def bundle():
    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / 'pose').mkdir(parents=True)
    for path in DIST.iterdir():
        if path.is_file() and path.suffix in {'.js', '.css', '.html', '.webp', '.txt'}:
            if path.suffix == '.js':
                script = path.read_text(encoding='utf8')
                for before, after in APP_TEXT.items():
                    script = script.replace(before, after)
                (OUT / path.name).write_bytes(script.encode('utf8'))
            else:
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
