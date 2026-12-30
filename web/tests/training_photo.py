"""End-to-end, with prerecorded camera pixels and the actual browser pose worker.

Set FITNESS_POSE_ASSET_DIR to the four digest-checked public binaries named in
worker/pose-assets.mjs. The browser has no external network or camera access.
"""

from functools import partial
from hashlib import sha256
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlparse
import os
import re
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1]
MOVIES = ROOT.parent / "Tests" / "Fixtures"
CAPTURE = """
async () => {
  const canvas=document.createElement('canvas');
  canvas.width=720; canvas.height=406;
  const ctx=canvas.getContext('2d');
  let picture;
  window.setScene=async name=>{
    const video=document.createElement('video');
    video.muted=true;
    await new Promise((resolve,reject)=>{
      video.onloadeddata=resolve;
      video.onerror=()=>reject(new Error('Fixture could not be read: '+name));
      video.src='/samples/'+name+'.mp4?frame='+performance.now();
    });
    const next=await createImageBitmap(video);
    picture?.close(); picture=next;
    ctx.drawImage(picture,0,0);
  };
  await setScene('squat-observed');
  setInterval(()=>ctx.drawImage(picture,0,0),60);
  navigator.mediaDevices.getUserMedia=async()=>canvas.captureStream(15);
}
"""


def model_files():
    folder = Path(os.environ["FITNESS_POSE_ASSET_DIR"])
    script = (ROOT / "worker/pose-assets.mjs").read_text(encoding="utf8")
    specs = re.findall(r"\['/pose/([^']+)',\s*\{[^}]*sha:\s*'([a-f0-9]{64})'", script)
    assert len(specs) == 4
    files = {}
    for name, digest in specs:
        path = folder / name
        assert sha256(path.read_bytes()).hexdigest() == digest, name
        files["/pose/" + name] = path
    return files


class Files(SimpleHTTPRequestHandler):
    def translate_path(self, path):
        clean = urlparse(path).path
        if clean in self.models:
            return str(self.models[clean])
        if clean in ["/samples/squat-observed.mp4", "/samples/squat-two-lanes.mp4"]:
            return str(MOVIES / Path(clean).name)
        return super().translate_path(path)

    def log_message(self, *args):
        pass


def open_camera(page, origin, workout):
    page.goto(origin + ("#train" if workout else "#camera"))
    page.evaluate(CAPTURE)
    if workout:
        page.evaluate("FitnessWorkout.start('自由训练', '徒手深蹲')")
        page.locator("#workout-camera").click()
    page.locator("#camera-start").click()
    expect(page.locator("#photo-action")).to_be_visible()


def verify(page, origin, width):
    calls, errors = [], []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.context.on("request", lambda req: calls.append((req.method, req.url)))
    page.set_viewport_size({"width": width, "height": 874})
    q = page.locator
    panel = q("#training-photo")
    open_camera(page, origin, workout=True)
    assert not any("/pose/" in url for _, url in calls)
    before = page.evaluate("JSON.stringify([localStorage,sessionStorage])")
    q("#photo-action").click()
    expect(panel).to_have_attribute("data-mode", "counting", timeout=20000)
    expect(q("#camera-record")).to_be_disabled()
    q("#camera-record").dispatch_event("click")
    expect(q("#camera-stop")).to_be_hidden()
    expect(panel).to_have_attribute("data-mode", "confirm", timeout=16000)
    expect(q('.photo-solo')).to_be_visible()
    expect(q('#photo-overlay button')).to_have_count(0)
    assert page.evaluate("document.querySelector('#main').scrollWidth <= document.querySelector('#main').clientWidth+1")
    q("#photo-action").click()
    expect(q("#photo-overlay canvas")).to_have_count(0)
    expect(panel).to_have_attribute("data-matched", "yes", timeout=10000)
    expect(q(".photo-follow")).to_have_count(1)
    assert "跟随中" in q("#camera-viewport").evaluate("node => getComputedStyle(node,'::after').content")
    if os.getenv("FITNESS_PHOTO_PREVIEW"):
        page.screenshot(path=str(Path(os.environ["FITNESS_PHOTO_PREVIEW"])/f"lock-{width}.png"))
    page.evaluate("setScene('squat-two-lanes')")
    expect(panel).to_have_attribute("data-matched", "no")
    expect(q(".photo-follow")).to_have_count(0)
    page.evaluate("setScene('squat-observed')")
    expect(panel).to_have_attribute("data-matched", "check")
    expect(q(".photo-check")).to_have_count(1)
    q("#photo-verify").click()
    expect(panel).to_have_attribute("data-matched", "yes")
    assert page.evaluate("JSON.stringify([localStorage,sessionStorage])") == before
    # Record a real MediaRecorder fragment. The green overlay must not become
    # a second stream, an automatic set, or a side effect of the photo button.
    expect(q("#camera-confirm")).to_be_enabled(timeout=12000)
    q("#camera-confirm").check()
    q("#camera-record").click()
    expect(q("#camera-stop")).to_be_visible()
    expect(q("#photo-action")).to_be_hidden()
    expect(panel).to_have_attribute("data-matched", "yes")
    # Someone crossing the frame must not prompt a lifter to handle the
    # phone with the bar still on their back. Verify only after recording.
    page.evaluate("setScene('squat-two-lanes')")
    expect(panel).to_have_attribute("data-matched", "no")
    expect(q(".photo-follow")).to_have_count(0)
    page.evaluate("setScene('squat-observed')")
    expect(panel).to_have_attribute("data-matched", "check")
    expect(q("#photo-verify")).to_be_hidden()
    expect(q("#photo-hint")).to_contain_text("停录后")
    q("#photo-verify").dispatch_event("click")
    page.wait_for_timeout(650)
    expect(panel).to_have_attribute("data-matched", "check")
    expect(q("#camera-stop")).to_be_visible()
    q("#camera-stop").click()
    expect(q("#camera-saved")).to_contain_text("已保存到本次训练", timeout=10000)
    expect(q("#camera-download")).to_be_visible()
    expect(panel).to_have_attribute("data-mode", "tracking")
    expect(q("#photo-verify")).to_be_visible()
    q("#photo-verify").click()
    expect(panel).to_have_attribute("data-matched", "yes")
    q("#camera-back").click()
    expect(q("#workout-camera")).to_be_visible()
    expect(q("#workout-unlock")).to_be_visible()
    q("#workout-camera").click()
    q("#camera-start").click()
    expect(panel).to_have_attribute("data-matched", "check", timeout=20000)
    q("#photo-verify").click()
    expect(panel).to_have_attribute("data-matched", "yes")
    if width == 402:
        q("#camera-back").click()
        q("#workout-unlock").click()
        expect(q("#workout-unlock")).to_have_count(0)
        q("#workout-camera").click()
        q("#camera-start").click()
    else:
        q("#photo-secondary").click()
    expect(panel).to_have_attribute("data-mode", "idle")
    # Reopen inside the same workout. Explicit release must persist.
    q("#camera-start").click()
    q("#camera-start").click()
    expect(panel).to_have_attribute("data-mode", "idle")
    expect(q("#photo-overlay > *")).to_have_count(0)
    q("#photo-action").click()
    expect(panel).to_have_attribute("data-mode", "counting", timeout=20000)
    q("#camera-start").click()
    expect(panel).to_be_hidden()
    expect(q("#photo-overlay > *")).to_have_count(0)
    q("#camera-start").click()
    expect(panel).to_have_attribute("data-mode", "idle")
    assert len({url for _, url in calls if "/pose/" in url}) == 4
    assert all(method == "GET" and url.startswith(origin) for method, url in calls), calls
    assert not errors, errors
    print("PASS", width, "real pose inference, same outfits, interruption, reconfirmation, session and no uploads", flush=True)


def unavailable(page, origin):
    page.route("**/pose/*", lambda route: route.fulfill(status=503))
    open_camera(page, origin, workout=False)
    q = page.locator
    q("#photo-action").click()
    expect(q("#photo-hint")).to_contain_text("仍可按原来的方式录像", timeout=12000)
    expect(q("#photo-overlay > *")).to_have_count(0)
    # This sample contains a person but no aligned equipment.
    expect(q("#camera-equipment option:checked")).to_have_text("自动识别器械")
    expect(q("#camera-confirm")).to_have_count(0)
    expect(q("#camera-record")).to_be_disabled()
    q("#camera-equipment").select_option(label="全身取景")
    expect(q("#camera-confirm")).to_be_enabled(timeout=10000)
    q("#camera-confirm").check()
    expect(q("#camera-record")).to_be_enabled()
    print("PASS model unavailable, manual camera still works", flush=True)


if __name__ == "__main__":
    Files.models = model_files()
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Files, directory=str(ROOT / "dist"))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--autoplay-policy=no-user-gesture-required", "--enable-unsafe-swiftshader"])
                origin = f"http://127.0.0.1:{server.server_port}/"
                for width in [402, 320]:
                    page = browser.new_page(locale="zh-CN")
                    verify(page, origin, width)
                    page.close()
                unavailable(browser.new_page(), origin)
                browser.close()
        finally:
            server.shutdown()
