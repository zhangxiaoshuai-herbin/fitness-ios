"""Verify packaged privacy information in the device build and TestFlight export."""
from pathlib import Path
import plistlib
import sys
from zipfile import BadZipFile, ZipFile

from configure_release_links import public_link


def read_bundle(path):
    names = ("Info.plist", "PrivacyInfo.xcprivacy")
    if path.is_dir() and path.suffix == ".app":
        return [plistlib.loads((path / name).read_bytes()) for name in names]
    if path.suffix != ".ipa":
        raise ValueError("Pass a built iPhone .app or an exported .ipa")
    with ZipFile(path) as archive:
        roots = [name.removesuffix("Info.plist") for name in archive.namelist()
                 if name.startswith("Payload/") and name.count("/") == 2
                 and name.endswith(".app/Info.plist")]
        if len(roots) != 1:
            raise ValueError("Expected one main iPhone app in Payload")
        return [plistlib.loads(archive.read(roots[0] + name)) for name in names]


def verify(path):
    info, manifest = read_bundle(path)
    source = Path(__file__).resolve().parents[1] / "App"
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
