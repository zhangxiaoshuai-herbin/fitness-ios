"""Validate an exported Android CI squat fixture against the public source video.

Use only fixture.webm from a failed recordedReport or reviewBeforeFinishingWorkout.
Requires opencv-python, numpy, Playwright and android/prepare_assets.py.
"""
from argparse import ArgumentParser
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from threading import Thread

import cv2
import numpy as np
from playwright.sync_api import sync_playwright

from android_replay import Files, ROOT, review


def decode(path):
    video = cv2.VideoCapture(str(path))
    times, pixels = [], []
    try:
        while True:
            ok, image = video.read()
            if not ok:
                break
            # Compare the same crop of the public clip in both files.
            small = cv2.resize(image, (180, 102), interpolation=cv2.INTER_AREA)
            gray = cv2.cvtColor(small, cv2.COLOR_BGR2GRAY)
            pixels.append(gray[4:-6, 60:141].reshape(-1))
            times.append(video.get(cv2.CAP_PROP_POS_MSEC) / 1000)
    finally:
        video.release()
    assert len(times) > 30 and np.all(np.diff(times) >= 0) and times[-1] > 8, path
    return np.array(times), np.stack(pixels).astype(np.float32)


def reference_times(path):
    src_time, src = decode(ROOT / "Tests/Fixtures/squat-observed.mp4")
    times, frames = decode(path)
    # The recorder starts before the simulated set and may repeat or drop
    # pictures. Pick by pixels, independently of the app's pose and rep output.
    mse = ((frames * frames).mean(1)[:, None] + (src * src).mean(1)
           - 2 * (frames @ src.T) / frames.shape[1])
    best = mse.argmin(1)
    rms = np.sqrt(np.maximum(0, mse.min(1)))
    assert np.percentile(rms, 95) < 4, "Not the expected camera fixture"
    aligned = src_time[best]
    # Source times in Tests/Fixtures/SOURCES.md minus 26 seconds of trim.
    reference = []
    for at in (3.25, 6.25, 9.25):
        nearest = np.argmin(abs(aligned - at))
        assert abs(aligned[nearest] - at) < .1 and rms[nearest] < 4, (at, path)
        reference.append(float(times[nearest]))
    assert all(2.5 < b - a < 4 for a, b in zip(reference, reference[1:])), reference
    index = times.searchsorted(4.48, side='right') - 1
    assert index >= 0 and 4.48 - times[index] < .15
    print("Reference returns", reference, "frame at 4.48", times[index],
          "nearest source", round(aligned[index], 3), flush=True)
    return reference


def run(fixture, offsets):
    expected = reference_times(fixture)

    class ReplayFiles(Files):
        def translate_path(self, path):
            if path == "/problem.webm":
                return str(fixture)
            return super().translate_path(path)

    assets = ROOT / "android/app/build/generated/fitness"
    assert (assets / "index.html").is_file(), "Prepare Android assets first"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(ReplayFiles, directory=str(assets))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                                             args=["--enable-unsafe-swiftshader"])
                for start in offsets:
                    page = browser.new_page(viewport={"width":402, "height":874}, is_mobile=True,
                                            user_agent="Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile")
                    page.goto(f"http://127.0.0.1:{server.server_port}/")
                    try:
                        review(page, "problem", start, expected)
                    finally:
                        print("Measured", start, page.locator(".count-times button").all_text_contents(), flush=True)
                        page.close()
                browser.close()
        finally:
            server.shutdown()
    print("PASS count, review and return times", offsets)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("fixture", nargs="?", type=Path,
                        default=ROOT / "web/tests/fixtures/squat-first-rise.webm")
    parser.add_argument("--offsets", type=int, nargs="+", default=list(range(105,115)))
    args = parser.parse_args()
    run(args.fixture.resolve(strict=True), args.offsets)
