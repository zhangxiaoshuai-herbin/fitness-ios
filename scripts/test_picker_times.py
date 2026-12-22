import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from picker_times import HEADER, STAGES, read_console, rows


def markers(values):
    return b"".join(b"FITNESS_PICKER " + stage + b" elapsed_ms=%d\n" % value
                    for stage, value in zip(STAGES, values))


class PickerTimesTests(unittest.TestCase):
    def test_does_not_join_partial_attempts_or_imports(self):
        short = [10, 50, 80, 85, 92]
        full = [5, 12, 15, 25, 31, 36]
        raw = markers(short) + b"FITNESS_PICKER duration elapsed_ms=93\n" + markers(full)
        self.assertEqual(list(rows(raw)), [short, full])
        self.assertEqual(list(rows(markers([12, 13, 1, 21, 22, 32]))), [[12, 13]])

    def test_handles_interleaved_console_prefix_without_exposing_it(self):
        data = markers([1, 3, 5, 6, 8]) + b"other output Fitness[22:FITNESS_PICKER selectionReady elapsed_ms=11\n"
        self.assertEqual(list(rows(data)), [[1, 3, 5, 6, 8, 11]])
        self.assertEqual(list(rows(b"FITNESS_PICKER verified elapsed_ms=123 private\n")), [])

    @unittest.skipUnless(shutil.which("zstd"), "zstd is required to test Xcode compression")
    def test_compressed_application_logs_only(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "data.test"
            for header in [HEADER, b"unrelated "]:
                data = header + b"1\n" + markers([1, 2, 3, 4, 5, 6])
                path.write_bytes(subprocess.check_output(["zstd", "-qc"], input=data))
                self.assertEqual(bool(list(rows(read_console(path)))), header == HEADER)
