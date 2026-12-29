"""Check resources and privacy metadata in the iPhone build and TestFlight export."""
import os
from pathlib import Path
import plistlib
import re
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
        if Path(name).name == "squat-vision.json":
            raise ValueError("Simulator pose observations in app bundle")
        if Path(name).name in test_media:
            raise ValueError(f"Test recording in app bundle: {name}")


def check_export(info, files, read):
    """Check the exported app only. CI also validates an intentionally unsigned .app."""
    if not isinstance(info, dict) or info.get("CFBundlePackageType") != "APPL":
        raise ValueError("Expected an APPL application in the exported IPA")
    identifier = info.get("CFBundleIdentifier")
    if not isinstance(identifier, str) or not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*", identifier):
        raise ValueError("Missing or unresolved CFBundleIdentifier in exported IPA")
    lowered = identifier.lower()
    if (lowered.startswith(("com.fitnessprototype.", "com.example.", "org.example."))
            or lowered.endswith((".tests", ".uitests", ".xctrunner", ".debug"))):
        raise ValueError("Prototype, sample or test bundle identifier in exported IPA")
    build = info.get("CFBundleVersion")
    if not isinstance(build, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build):
        raise ValueError("Missing or unresolved CFBundleVersion in exported IPA")
    for variable, actual in (("FITNESS_BUNDLE_ID", identifier), ("FITNESS_BUILD_NUMBER", build)):
        expected = os.environ.get(variable)
        if expected is not None and expected.strip() != actual:
            raise ValueError(f"Exported IPA does not match {variable}")
    executable = info.get("CFBundleExecutable")
    if (not isinstance(executable, str) or "/" in executable or "\\" in executable
            or not files.get(executable)):
        raise ValueError("Main application executable missing or empty in exported IPA")
    for name in files:
        if any(part.endswith(".xctest") or part in ("xctest.framework", "libxctestbundleinject.dylib")
               for part in name.lower().split("/")):
            raise ValueError(f"Test component in exported IPA: {name}")
    # A resource seal is a packaging check, not cryptographic verification of
    # the signer or the provisioning profile. Do not read signing credentials.
    seal = "_CodeSignature/CodeResources"
    if not files.get(seal):
        raise ValueError(f"Missing or empty {seal} in exported IPA")
    try:
        resources = plistlib.loads(read(seal))
    except plistlib.InvalidFileException as error:
        raise ValueError(f"Invalid {seal} in exported IPA") from error
    if not isinstance(resources, dict) or not any(
        isinstance(resources.get(key), dict) and resources[key] for key in ("files", "files2")
    ):
        raise ValueError(f"No sealed resources in {seal}")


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
        files = {}
        for entry in archive.infolist():
            if entry.is_dir() or not entry.filename.startswith(root):
                continue
            name = entry.filename[len(root):]
            if name in files:
                raise ValueError(f"Duplicate file in exported app: {name}")
            files[name] = entry.file_size

        def read(name):
            return archive.read(root + name)

        check_resources(files, read)
        info, manifest = (plistlib.loads(read(name)) for name in names)
        check_export(info, files, read)
        return [info, manifest]


def verify(path):
    info, manifest = read_bundle(path)
    source = SOURCE
    expected = plistlib.loads((source / "PrivacyInfo.xcprivacy").read_bytes())
    if manifest != expected:
        raise ValueError("Bundled PrivacyInfo.xcprivacy differs from the app source")
    if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
        raise ValueError("Expected an iPhoneOS device build")
    if info.get("UIDeviceFamily") != [1]:
        raise ValueError("Expected only the iPhone device family in the built app")
    if info.get("UISupportedInterfaceOrientations") != ["UIInterfaceOrientationPortrait"]:
        raise ValueError("The tripod guides require portrait orientation on iPhone")
    print("Checked iPhone-only device family and portrait camera layout")
    descriptions = plistlib.loads((source / "Info.plist").read_bytes())
    for key in ("NSCameraUsageDescription", "NSMotionUsageDescription", "NSLocalNetworkUsageDescription"):
        if not descriptions.get(key) or info.get(key) != descriptions[key]:
            raise ValueError(f"Missing or unexpected packaged permission description: {key}")
    if path.suffix == ".ipa":
        for key, variable in (("FitnessPrivacyPolicyURL", "FITNESS_PRIVACY_POLICY_URL"),
                              ("FitnessSupportURL", "FITNESS_SUPPORT_URL")):
            if info.get(key) != public_link(variable):
                raise ValueError(f"Exported app is missing the configured {key}")
        print("Checked IPA identity, build number, executable and code-signing resource seal")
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
