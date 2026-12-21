"""Check the APK / AAB against the verified preBuild output. No Android device needed."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile
import sys

ROOT = Path(__file__).resolve().parent / 'app/build/generated/fitness'


def verify(path):
    with ZipFile(path) as app:
        prefix = 'base/assets/' if path.suffix == '.aab' else 'assets/'
        if app.testzip() is not None:
            raise ValueError('Corrupt Android archive')
        expected = {f.relative_to(ROOT).as_posix() for f in ROOT.rglob('*') if f.is_file()}
        names = [s[len(prefix):] for s in app.namelist() if s.startswith(prefix) and not s.endswith('/')]
        if not expected or len(names) != len(expected) or set(names) != expected:
            raise ValueError('APK and generated assets differ')
        for name in names:
            if name.startswith(('.openai/', 'server/')) or name.lower().endswith(('.mov', '.mp4', '.webm', '.keystore', '.p8')):
                raise ValueError('Unexpected application asset ' + name)
            if app.read(prefix + name) != (ROOT / name).read_bytes():
                raise ValueError('Modified Android asset ' + name)
        if len([s for s in names if s.startswith('pose/')]) != 4:
            raise ValueError('Missing pose dependencies')
        print(path.name, len(names), 'assets verified', sha256(path.read_bytes()).hexdigest())


if __name__ == '__main__':
    for item in sys.argv[1:]:
        verify(Path(item))
    if not sys.argv[1:]:
        raise SystemExit('Pass a built APK or AAB')
