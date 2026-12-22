"""Read only the DEBUG picker timing markers from an unpacked UI test result."""
import argparse
from pathlib import Path
import re
import subprocess

MAGIC = b"\x28\xb5\x2f\xfd"
LIMIT = 64 * 1024 * 1024
HEADER = b"Standard output and standard error from com.fitnessprototype.trainingcalendar with process ID "
STAGES = (b"verified", b"saved", b"opening", b"duration", b"firstFrame", b"selectionReady")
MARKER = re.compile(rb"FITNESS_PICKER (" + b"|".join(STAGES) + rb") elapsed_ms=([0-9]{1,10})\r?$", re.M)


def read_console(path):
    with path.open("rb", buffering=0) as source:
        head = source.read(len(HEADER))
        if head == HEADER:
            return source.read(LIMIT)
        if not head.startswith(MAGIC):
            return b""
        # Xcode can store UI application stdout separately from the test
        # runner's console. Never print arbitrary contents of either log.
        source.seek(0)
        with subprocess.Popen(["zstd", "-qd", "-c", "-M64MB"], stdin=source,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
            try:
                if proc.stdout.read(len(HEADER)) == HEADER:
                    return proc.stdout.read(LIMIT)
                return b""
            finally:
                proc.stdout.close()
                if proc.poll() is None:
                    proc.terminate()


def rows(data):
    """Keep partial attempts visible. A new movie must start with validation."""
    current = []
    for step, value in MARKER.findall(data):
        if step == STAGES[0] and current:
            yield current
            current = []
        if step != STAGES[len(current)] or (current and int(value) < current[-1]):
            if current:
                yield current
                current = []
            continue
        current.append(int(value))
        if len(current) == len(STAGES):
            yield current
            current = []
    if current:
        yield current


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("result", type=Path)
    args = parser.parse_args()
    total = 0
    complete = 0
    for path in sorted((args.result / "Data").glob("data.*")):
        if path.is_symlink() or not path.is_file() or not 32 <= path.stat().st_size <= LIMIT:
            continue
        for times in rows(read_console(path)):
            total += 1
            complete += len(times) == len(STAGES)
            print("FITNESS_PICKER", total, "elapsed_ms", " ".join(
                f"{key.decode()}={value}" for key, value in zip(STAGES, times)))
    if not complete:
        raise SystemExit("No complete picker timings found")


if __name__ == "__main__":
    main()
