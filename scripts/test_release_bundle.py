"""Exercise the directory and IPA checks without signing or publishing."""
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from verify_release_bundle import bundled_sources, read_bundle


class ResourceTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name) / "Fitness.app"
        self.app.mkdir()
        for source in bundled_sources():
            (self.app / source.name).write_bytes(source.read_bytes())
        for name in ("Info.plist", "PrivacyInfo.xcprivacy"):
            (self.app / name).write_bytes(plistlib.dumps({}))
        self.model = self.app / "BenchLandmarks.mlmodelc"
        (self.model / "weights").mkdir(parents=True)
        (self.model / "model.mil").write_bytes(b"program")
        (self.model / "weights/weight.bin").write_bytes(b"weights")

    def check_both(self, error=None):
        ipa = self.app.with_suffix(".ipa")
        with ZipFile(ipa, "w") as archive:
            for file in self.app.rglob("*"):
                if file.is_file():
                    archive.write(file, "Payload/Fitness.app/" + file.relative_to(self.app).as_posix())
        for path in (self.app, ipa):
            with self.subTest(path=path.suffix, error=error):
                if error:
                    with self.assertRaisesRegex(ValueError, error):
                        read_bundle(path)
                else:
                    self.assertEqual(read_bundle(path), [{}, {}])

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
