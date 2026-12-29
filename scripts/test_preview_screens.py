"""Check offline preview privacy and completeness with tiny synthetic result bundles."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory
import unittest
import zlib
from zipfile import ZipFile

from preview_screens import PAGES, PNG, build, screenshots


def picture(width=320, height=480):
    def chunk(kind, payload):
        return (struct.pack(">I", len(payload)) + kind + payload +
                struct.pack(">I", zlib.crc32(kind + payload)))
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return PNG + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes((1 + width) * height))) + chunk(b"IEND", b"")


def attachment(label, key, lifetime="keepAlways"):
    return (f"{lifetime}]K4:name[S6:StringK2:_vV{len(label.encode())}:{label}]K10:payloadRef["
            f"T[K2:_nV9:Reference]K2:id[S6:StringK2:_vV{len(key)}:{key}]").encode()


class PreviewTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.source = Path(folder.name) / "Fitness-xcresult.zip"
        self.dest = self.source.with_suffix(".html")

    def write(self, metadata, **attachments):
        with ZipFile(self.source, "w") as archive:
            prefix = "iPhone.xcresult/Data/data."
            archive.writestr(prefix + "testlog", metadata)
            for key, data in attachments.items():
                archive.writestr(prefix + key, data)

    def test_uses_explicit_label_and_reference_only(self):
        title, other = PAGES[0][1], PAGES[1][1]
        self.write(attachment(title, "screenshot") +
                   attachment("私人照片", "unrelated") +
                   attachment(other, "transient", "deleteOnSuccess"),
                   unrelated=picture(420), screenshot=picture(), transient=picture(360))
        self.assertEqual(screenshots(self.source), {title: picture()})
        with redirect_stdout(io.StringIO()):
            build(self.source, self.dest)
        html = self.dest.read_text(encoding="utf8")
        self.assertEqual(html.count('src="data:image/png;base64,'), 1)
        self.assertNotIn("私人照片", html)
        self.assertNotIn("<!--SCREENS-->", html)

    def test_only_successful_attempt_contributes_a_preview(self):
        title, failed_only = PAGES[0][1], PAGES[1][1]
        prefix = b"[T[K2:_nV17:ActionTestSummaryK2:"
        with ZipFile(self.source, "w") as archive:
            base = "iPhone.xcresult/Data/data."
            archive.writestr(base + "retry", prefix + attachment(title, "passed01") +
                             b"K10:testStatus[S6:StringK2:_vV7:Success]]")
            archive.writestr(base + "first", prefix + attachment(title, "failed01") +
                             attachment(failed_only, "failed02") + b"K10:testStatus[S6:StringK2:_vV7:Failure]]")
            archive.writestr(base + "passed01", picture(404))
            archive.writestr(base + "failed01", picture(333))
            archive.writestr(base + "failed02", picture(345))
        self.assertEqual(screenshots(self.source), {title: picture(404)})

    def test_direct_and_picker_setup_can_share_labels(self):
        label = "确认训练照"
        direct = (b"[T[K2:_nV17:ActionTestSummaryK10:identifier[S6:StringK2:_vV83:TrainingFlowTests/"
                  b"testFinishAndAnalyzeStartsEachLockedPhoneSetWithoutPickingAgain()]" +
                  attachment(label, "directSetup") + attachment("停止即分析第1组", "analysis1") +
                  b"K10:testStatus[S6:StringK2:_vV7:Success]]")
        picker = attachment(label, "pickerSetup")
        self.write(direct, directSetup=picture(), analysis1=picture(346))
        self.assertEqual(screenshots(self.source)[label], picture())
        for entries in ({"second": picker, "first": direct}, {"first": direct, "second": picker}):
            self.write(b"", **entries, directSetup=picture(), pickerSetup=picture(394), analysis1=picture(346))
            self.assertEqual(screenshots(self.source), {label: picture(394), "停止即分析第1组": picture(346)})

    def test_rejects_two_different_screens_for_the_same_name(self):
        title = PAGES[0][1]
        self.write(attachment(title, "capture1") + attachment(title, "capture2"),
                   capture1=picture(), capture2=picture(342))
        with self.assertRaisesRegex(ValueError, "存在多个"):
            build(self.source, self.dest)
        self.assertFalse(self.dest.exists())

    def test_incomplete_run_does_not_overwrite_previous_preview(self):
        self.write(attachment(PAGES[0][1], "screenshot"), screenshot=picture())
        self.dest.write_text("earlier", encoding="utf8")
        with self.assertRaisesRegex(ValueError, "缺少截图"):
            build(self.source, self.dest, require_all=True)
        self.assertEqual(self.dest.read_text(encoding="utf8"), "earlier")

    def test_unknown_missing_invalid_and_landscape_are_skipped(self):
        self.write(attachment("其他附件", "unrelated") + attachment(PAGES[0][1], "notInZip") +
                   attachment(PAGES[1][1], "landscape") + attachment(PAGES[2][1], "notAPhoto"),
                   unrelated=picture(), landscape=picture(720, 480), notAPhoto=b"diagnostic text")
        with self.assertRaisesRegex(ValueError, "未识别"):
            build(self.source, self.dest)
        self.assertFalse(self.dest.exists())

    def test_coverage_matches_the_ui_suite(self):
        root = Path(__file__).resolve().parents[1]
        src = (root / "UITests/TrainingFlowTests.swift").read_text(encoding="utf8")
        # Expand the two labels formed in the Swift repeat-set loop. A bare
        # prefix never appears in Xcode and would silently drop both images.
        for lo, hi, label, suffix in re.findall(
            r'for round in (\d+)\.\.\.(\d+) \{[^{}]*?attachPreview\("([^"]+)" \+ String\(round\) \+ "([^"]+)"',
            src,
        ):
            call = f'attachPreview("{label}" + String(round) + "{suffix}"'
            src = src.replace(call, "\n".join(
                f'attachPreview("{label}{n}{suffix}"' for n in range(int(lo), int(hi) + 1)
            ))
        names = re.findall(r'(?:attachPreview\(|\.name = )"([^"]+)"', src)
        self.assertCountEqual([page[1] for page in PAGES], names)


if __name__ == "__main__":
    unittest.main()
