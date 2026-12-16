"""Check resources and privacy metadata in the iPhone build and TestFlight export."""
from pathlib import Path
import plistlib
import sys
from zipfile import BadZipFile, ZipFile

from configure_release_links import public_link


SOURCE = Path(__file__).resolve().parents[1] / "App"
RESOURCES = ("MovementLibrary.json", "MealCatalog.json", "MealPartners.json", "OpenMMLab-LICENSE.txt")


DIARY_PHOTOS = ("hero-life.webp", "note-gym.webp", "note-food.webp", "note-track.webp", "note-log.webp")


def bundled_sources():
    for name in RESOURCES:
        yield SOURCE / name
    for name in DIARY_PHOTOS:
        yield SOURCE.parent / "web" / "dist" / name


def check_resources(files, read):
    for source in bundled_sources():
        name = source.name
        if name not in files or read(name) != source.read_bytes():
            raise ValueError(f"Missing or changed bundled resource: {name}")
    # StationPoseModel looks up the compiled model at the bundle root.
    model = [name for name, size in files.items()
             if name.startswith("BenchLandmarks.mlmodelc/") and size > 0]
    if not any(name.endswith("/weight.bin") for name in model):
        raise ValueError("Compiled BenchLandmarks model weights missing or empty")
    if not any(name.endswith((".mil", ".espresso.net")) for name in model):
        raise ValueError("Compiled BenchLandmarks model program missing")
    test_media = {file.name for file in (SOURCE.parent / "Tests" / "Fixtures").iterdir()
                  if file.suffix.lower() in (".mov", ".mp4")}
    for name in files:
        if Path(name).name in test_media:
            raise ValueError(f"Test recording in app bundle: {name}")


def read_bundle(path):
    names = ("Info.plist", "PrivacyInfo.xcprivacy")
    if path.is_dir() and path.suffix == ".app":
        files = {f.relative_to(path).as_posix(): f.stat().st_size for f in path.rglob("*") if f.is_file()}
        check_resources(files, lambda name: (path / name).read_bytes())
        return [plistlib.loads((path / name).read_bytes()) for name in names]
    if path.suffix != ".ipa":
        raise ValueError("Pass a built iPhone .app or an exported .ipa")
    with ZipFile(path) as archive:
        roots = [name.removesuffix("Info.plist") for name in archive.namelist()
                 if name.startswith("Payload/") and name.count("/") == 2
                 and name.endswith(".app/Info.plist")]
        if len(roots) != 1:
            raise ValueError("Expected one main iPhone app in Payload")
        root = roots[0]
        files = {entry.filename[len(root):]: entry.file_size for entry in archive.infolist()
                 if entry.filename.startswith(root) and not entry.is_dir()}
        check_resources(files, lambda name: archive.read(root + name))
        return [plistlib.loads(archive.read(root + name)) for name in names]


def verify(path):
    info, manifest = read_bundle(path)
    source = SOURCE
    expected = plistlib.loads((source / "PrivacyInfo.xcprivacy").read_bytes())
    if manifest != expected:
        raise ValueError("Bundled PrivacyInfo.xcprivacy differs from the app source")
    if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
        raise ValueError("Expected an iPhoneOS device build")
    descriptions = plistlib.loads((source / "Info.plist").read_bytes())
    for key in ("NSCameraUsageDescription", "NSMotionUsageDescription", "NSLocalNetworkUsageDescription"):
        if not descriptions.get(key) or info.get(key) != descriptions[key]:
            raise ValueError(f"Missing or unexpected packaged permission description: {key}")
    if path.suffix == ".ipa":
        for key, variable in (("FitnessPrivacyPolicyURL", "FITNESS_PRIVACY_POLICY_URL"),
                              ("FitnessSupportURL", "FITNESS_SUPPORT_URL")):
            if info.get(key) != public_link(variable):
                raise ValueError(f"Exported app is missing the configured {key}")
    print(f"Verified {info['CFBundleIdentifier']} {info['CFBundleShortVersionString']} "
          f"({info['CFBundleVersion']}) for iPhoneOS")
    print("Checked compiled pose model, movement and meal catalogs, license and test recording exclusion")
    print(f"Packaged privacy manifest: {len(manifest['NSPrivacyCollectedDataTypes'])} collected data types")
    for entry in manifest["NSPrivacyAccessedAPITypes"]:
        print(entry["NSPrivacyAccessedAPIType"], ", ".join(entry["NSPrivacyAccessedAPITypeReasons"]))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Expected exactly one .app directory or exported .ipa")
    try:
        verify(Path(sys.argv[1]))
    except (ValueError, OSError, KeyError, BadZipFile, plistlib.InvalidFileException) as error:
        sys.exit(f"Release bundle verification failed: {error}")
