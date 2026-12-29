"""Exercise the directory and IPA checks without signing or publishing."""
from contextlib import redirect_stdout
from io import StringIO
import os
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from verify_release_bundle import SOURCE, bundled_sources, read_bundle, verify


class ResourceTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name) / "Fitness.app"
        self.app.mkdir()
        self.ipa = self.app.with_suffix(".ipa")
        self.variables = {
            "FITNESS_BUNDLE_ID": "cn.trainingdiary.fit",
            "FITNESS_BUILD_NUMBER": "42",
            "FITNESS_PRIVACY_POLICY_URL": "https://fitness.invalid/privacy",
            "FITNESS_SUPPORT_URL": "https://fitness.invalid/support",
        }
        env = patch.dict(os.environ, self.variables)
        env.start()
        self.addCleanup(env.stop)
        for source in bundled_sources():
            (self.app / source.name).write_bytes(source.read_bytes())
        self.info = plistlib.loads((SOURCE / "Info.plist").read_bytes())
        self.info.update(
            CFBundleIdentifier=self.variables["FITNESS_BUNDLE_ID"],
            CFBundleExecutable="Fitness", CFBundleName="Fitness",
            CFBundleVersion=self.variables["FITNESS_BUILD_NUMBER"],
            CFBundleShortVersionString="0.1.0", CFBundleSupportedPlatforms=["iPhoneOS"], UIDeviceFamily=[1],
            FitnessPrivacyPolicyURL=self.variables["FITNESS_PRIVACY_POLICY_URL"],
            FitnessSupportURL=self.variables["FITNESS_SUPPORT_URL"],
        )
        self.manifest = plistlib.loads((SOURCE / "PrivacyInfo.xcprivacy").read_bytes())
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.info))
        (self.app / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(self.manifest))
        (self.app / "Fitness").write_bytes(b"synthetic executable")
        self.model = self.app / "BenchLandmarks.mlmodelc"
        (self.model / "weights").mkdir(parents=True)
        (self.model / "model.mil").write_bytes(b"program")
        (self.model / "weights/weight.bin").write_bytes(b"weights")

    def export(self, *, seal=plistlib.dumps({"files2": {"MovementLibrary.json": {"hash2": b"fixture"}}})):
        with ZipFile(self.ipa, "w") as archive:
            for file in self.app.rglob("*"):
                if file.is_file():
                    archive.write(file, "Payload/Fitness.app/" + file.relative_to(self.app).as_posix())
            if seal is not None:
                archive.writestr("Payload/Fitness.app/_CodeSignature/CodeResources", seal)

    def check_both(self, error=None):
        self.export()
        for path in (self.app, self.ipa):
            with self.subTest(path=path.suffix, error=error):
                if error:
                    with self.assertRaisesRegex(ValueError, error):
                        read_bundle(path)
                else:
                    self.assertEqual(read_bundle(path), [self.info, self.manifest])

    def test_simulator_vision_observations_are_excluded(self):
        (self.app / "squat-vision.json").write_bytes(b"{}")
        self.check_both("Simulator pose observations")

    def test_app_and_ipa_require_iphone_portrait_target(self):
        for key, wrong, reason in (
            ("UIDeviceFamily", [1, 2], "iPhone device family"),
            ("UIDeviceFamily", [2], "iPhone device family"),
            ("UIDeviceFamily", [], "iPhone device family"),
            ("UISupportedInterfaceOrientations",
             ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft"], "portrait orientation"),
        ):
            changed = {**self.info, key: wrong}
            (self.app / "Info.plist").write_bytes(plistlib.dumps(changed))
            self.export()
            for path in (self.app, self.ipa):
                with self.subTest(path=path.suffix, key=key, value=wrong):
                    with self.assertRaisesRegex(ValueError, reason):
                        verify(path)

    def test_signed_export_metadata_and_links(self):
        self.export()
        with redirect_stdout(StringIO()):
            verify(self.ipa)
        for key, message in (
            ("FITNESS_BUNDLE_ID", "FITNESS_BUNDLE_ID"),
            ("FITNESS_BUILD_NUMBER", "FITNESS_BUILD_NUMBER"),
            ("FITNESS_PRIVACY_POLICY_URL", "FitnessPrivacyPolicyURL"),
            ("FITNESS_SUPPORT_URL", "FitnessSupportURL"),
        ):
            with self.subTest(key=key), patch.dict(os.environ, {key: self.variables[key] + "9"}):
                with self.assertRaisesRegex(ValueError, message):
                    verify(self.ipa)

    def test_unsigned_device_archive_can_use_the_prototype_identifier(self):
        self.info.update(CFBundleIdentifier="com.fitnessprototype.trainingcalendar", CFBundleVersion="1")
        del self.info["FitnessPrivacyPolicyURL"], self.info["FitnessSupportURL"]
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.info))
        with redirect_stdout(StringIO()):
            verify(self.app)
        self.export()
        with self.assertRaisesRegex(ValueError, "Prototype"):
            verify(self.ipa)

    def test_export_without_expected_values_still_rejects_test_or_incomplete_metadata(self):
        del os.environ["FITNESS_BUNDLE_ID"], os.environ["FITNESS_BUILD_NUMBER"]
        self.export()
        with redirect_stdout(StringIO()):
            verify(self.ipa)
        for field, bad in (
            ("CFBundleIdentifier", "com.example.your-fitness-app"),
            ("CFBundleIdentifier", "cn.trainingdiary.fit.uitests"),
            ("CFBundleIdentifier", "$(PRODUCT_BUNDLE_IDENTIFIER)"),
            ("CFBundleVersion", "$(CURRENT_PROJECT_VERSION)"),
            ("CFBundleVersion", ""),
            ("CFBundlePackageType", "BNDL"),
            ("CFBundleExecutable", "NotPresent"),
        ):
            with self.subTest(field=field, bad=bad):
                (self.app / "Info.plist").write_bytes(plistlib.dumps({**self.info, field: bad}))
                self.export()
                with self.assertRaises(ValueError):
                    verify(self.ipa)

    def test_export_requires_its_own_main_app_resource_seal(self):
        for seal in (None, b"", b"not a seal", plistlib.dumps({}), plistlib.dumps({"files2": {}})):
            with self.subTest(seal=seal):
                self.export(seal=seal)
                with ZipFile(self.ipa, "a") as archive:
                    archive.writestr("Payload/Fitness.app/Frameworks/Other.framework/_CodeSignature/CodeResources",
                                     plistlib.dumps({"files": {"unrelated": b"fixture"}}))
                with self.assertRaisesRegex(ValueError, "CodeResources"):
                    verify(self.ipa)

    def test_export_rejects_ambiguous_payloads(self):
        self.export()
        with ZipFile(self.ipa, "a") as archive:
            archive.writestr("Payload/Other.app/Info.plist", plistlib.dumps(self.info))
        with self.assertRaisesRegex(ValueError, "one main iPhone app"):
            verify(self.ipa)
        self.export()
        with ZipFile(self.ipa, "a") as archive, self.assertWarnsRegex(UserWarning, "Duplicate"):
            archive.writestr("Payload/Fitness.app/Fitness", b"other executable")
        with self.assertRaisesRegex(ValueError, "Duplicate file"):
            verify(self.ipa)

    def test_export_rejects_test_targets_and_injected_frameworks(self):
        for extra in ("PlugIns/FitnessTests.xctest/Info.plist", "Frameworks/XCTest.framework/XCTest",
                      "Frameworks/libXCTestBundleInject.dylib"):
            with self.subTest(extra=extra):
                self.export()
                with ZipFile(self.ipa, "a") as archive:
                    archive.writestr("Payload/Fitness.app/" + extra, b"test-only")
                with self.assertRaisesRegex(ValueError, "Test component"):
                    verify(self.ipa)

    def test_resources_present(self):
        self.check_both()

    def test_bundled_diary_photos_must_match_the_credited_sources(self):
        (self.app / "hero-life.webp").write_bytes(b"corrupt")
        self.check_both("hero-life.webp")

    def test_empty_weights(self):
        (self.model / "weights/weight.bin").write_bytes(b"")
        self.check_both("weights")

    def test_missing_program(self):
        (self.model / "model.mil").unlink()
        self.check_both("program")

    def test_stale_catalog(self):
        (self.app / "MovementLibrary.json").write_bytes(b"[]")
        self.check_both("MovementLibrary")

    def test_included_fixture(self):
        (self.app / "Fixtures").mkdir()
        (self.app / "Fixtures/squat-two-lanes.mp4").write_bytes(b"fixture")
        self.check_both("Test recording")


if __name__ == "__main__":
    unittest.main()
