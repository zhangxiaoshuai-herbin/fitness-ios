"""Check real browser pose responses at known times, without a camera or uploads.

Use the same FITNESS_POSE_ASSET_DIR as training_photo.py. The subject is the
first lifter in squat-observed. Both people in squat-two-lanes are copies of
that lifter. Never infer a usable suggestion there from one lucky detection.
"""

from functools import partial
from http.server import ThreadingHTTPServer
import os
from threading import Thread
from urllib.parse import urlparse

from playwright.sync_api import sync_playwright
from training_photo import Files, MOVIES, ROOT, model_files


class Samples(Files):
    def translate_path(self, path):
        if urlparse(path).path == "/samples/squat-crossing.mp4":
            return str(MOVIES / "squat-crossing.mp4")
        return super().translate_path(path)


# Run the shipping Worker unmodified. Only the timestamps with a match are
# exported. Neither the training photo nor appearance values leave the page.
REPLAY = """
async () => {
  const worker = new Worker('./photo-worker.js');
  function request(input, transfer = []) {
    return new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('Pose timeout')), 25000);
      worker.onmessage = ({data}) => {
        clearTimeout(timeout);
        if (data.failed) reject(new Error('Pose failed'));
        else resolve(data);
      };
      worker.onerror = reject;
      worker.postMessage(input, transfer);
    });
  }
  try {
    if (!(await request({})).ready) throw new Error('Model unavailable');
    const canvas = document.createElement('canvas');
    canvas.width = 720;
    canvas.height = 406;
    const ctx = canvas.getContext('2d', {alpha: false});
    async function infer(check) {
      const image = await createImageBitmap(canvas);
      return request({image, check}, [image]);
    }
    let cue = null;
    const matched = {};
    for (const [name, frames] of [['observed',239], ['crossing',192], ['two-lanes',168]]) {
      const v = document.createElement('video');
      v.muted = true;
      const url = URL.createObjectURL(await (await fetch('/samples/squat-'+name+'.mp4')).blob());
      try {
        await new Promise((ok, fail) => {v.onloadeddata=ok; v.onerror=fail; v.src=url;});
        if (Math.round(v.duration * 24) !== frames) throw new Error('Unexpected duration: '+name);
        matched[name] = [];
        for (let i = 0; i < frames; i++) {
          await new Promise((ok, fail) => {
            v.onseeked=ok; v.onerror=fail; v.currentTime=(i+0.25)/24;
          });
          ctx.drawImage(v, 0, 0, canvas.width, canvas.height);
          if (!cue) {
            const {options} = await infer(null);
            if (options.length !== 1 || !options[0].cue) throw new Error('No single subject');
            cue = options[0].cue;
          }
          if ((await infer(cue)).match) matched[name].push(i);
        }
      } finally {
        URL.revokeObjectURL(url);
      }
    }
    return matched;
  } finally {
    worker.terminate();
  }
}
"""


def check(matched):
    single, crossing, pair = (set(matched[key]) for key in ("observed", "crossing", "two-lanes"))
    print("Single lifter", len(single), "/ 239, same outfit ambiguous frames", sorted(pair))
    # Require a successful setup in each of the three squat cycles.
    for start in [0, 84, 156]:
        assert any(i in single and i+6 in single for i in range(start, start+12)), start
    # Check the central occlusion, with recognisable views on both sides.
    assert crossing.intersection(range(78, 96))
    assert not crossing.intersection(range(108, 151)), sorted(crossing.intersection(range(108, 151)))
    assert crossing.intersection(range(158, 180))
    # A missed skeleton on one frame is possible. Hunt for two votes at
    # plausible live-camera spacings without even relying on the position gate.
    unsafe = [(a, b) for a in pair for b in pair if 5 <= b - a <= 12]
    assert not unsafe, unsafe
    print("PASS 599 frames, intervening subject, identical clothing and setup after a squat")


if __name__ == "__main__":
    Samples.models = model_files()
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Samples, directory=str(ROOT / "dist"))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--enable-unsafe-swiftshader"])
                origin = f"http://127.0.0.1:{server.server_port}/"
                page = browser.new_page()
                blocked = []

                def local_only(route):
                    req = route.request
                    if req.method == "GET" and req.url.startswith(origin):
                        return route.continue_()
                    blocked.append(req.method)
                    route.abort()

                page.context.route("**/*", local_only)
                page.goto(origin+"#camera")
                check(page.evaluate(REPLAY))
                assert not blocked
                browser.close()
        finally:
            server.shutdown()
