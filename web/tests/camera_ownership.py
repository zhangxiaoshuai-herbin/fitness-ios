"""Cross-tab camera revocation. Uses real MediaRecorder, IndexedDB and WebRTC on loopback."""
import ast
import os
from pathlib import Path
import subprocess
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright
from general_capture import CAMERA

ROOT = Path(__file__).resolve().parents[1]
# The station test runs at import time. Reuse only its literal SQLite worker
# adapter so this test does not start its browser or repeat the entire suite.
ADAPTER = next(ast.literal_eval(node.value) for node in ast.parse(
    (ROOT / "tests/station_handoff.py").read_text(encoding="utf8")).body
    if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", None) == "server_code")

OBSERVE = """(() => {
  const start=MediaRecorder.prototype.start;
  MediaRecorder.prototype.start=function(...args) {
    window.testRecorder=this;
    return start.apply(this,args);
  };
  window.visibilityForTest=hidden=>{
    Object.defineProperty(document,'hidden',{configurable:true,value:hidden});
    document.dispatchEvent(new Event('visibilitychange'));
  };
})()"""


def new_tab(browser, origin, errors, who="trainee"):
    context = browser.new_context(viewport={"width": 393, "height": 852}, is_mobile=True,
                                  extra_http_headers={"oai-authenticated-user-id": "test-" + who})
    context.set_default_timeout(13000)
    # about:blank can run before the secure localhost context exists.
    context.add_init_script("if (navigator.mediaDevices) {" + CAMERA + "}")
    context.add_init_script(OBSERVE)
    context.on("page", lambda p: p.on("pageerror", lambda error: errors.append(str(error))))

    def local_only(route):
        request = route.request
        if not request.url.startswith(origin):
            errors.append("External request")
            return route.abort()
        path = urlsplit(request.url).path
        if request.method != "GET" and not path.startswith("/api/station/"):
            errors.append("Unexpected upload")
            return route.abort()
        # Exercise the working tree even before the worker has been rebuilt.
        if path == "/":
            return route.fulfill(path=ROOT / "dist/index.html", content_type="text/html; charset=utf-8")
        if path.count("/") == 1 and path.endswith((".js", ".css")):
            return route.fulfill(path=ROOT / "dist" / path[1:],
                                 content_type="text/javascript" if path.endswith(".js") else "text/css")
        route.continue_()

    context.route("**/*", local_only)
    return context.new_page()


def enter(page, origin):
    page.goto(origin + "#train")
    page.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
    page.locator("#workout-camera").click()
    page.wait_for_selector("#camera-start")
    page.evaluate("mockCamera.mode='texture'")
    return page.evaluate("FitnessWorkout.id()")


def second_tab(page, origin):
    other = page.context.new_page()
    other.goto(origin + "#workout")
    other.wait_for_selector("#discard-workout")
    return other


def discard(other):
    other.locator("#discard-workout").click()
    other.locator("#confirm-discard").click()
    other.wait_for_function("!FitnessWorkout.id()")


def record(page):
    page.locator("#camera-record").click()
    page.wait_for_function("window.testRecorder?.state==='recording'")
    page.wait_for_timeout(1250)


def closed(page):
    page.wait_for_function("""() => !document.querySelector('#live').srcObject &&
      (!window.testRecorder || testRecorder.state==='inactive' && !testRecorder.stream.active) &&
      (!mockCamera.track || mockCamera.track.readyState==='ended') && !FitnessStation.connected()""",
                           timeout=3500)
    expect(page.locator("#training-photo")).to_be_hidden()
    expect(page.locator("#photo-overlay > *")).to_have_count(0)
    expect(page.locator("#camera-record")).to_be_disabled()
    expect(page.locator("#camera-stop")).to_be_hidden()


def stale(page):
    closed(page)
    expect(page.locator("#camera-status")).to_contain_text("原训练已结束或已切换")
    expect(page.locator("#camera-start")).to_be_disabled()
    page.locator("#camera-start").dispatch_event("click")
    page.wait_for_timeout(260)
    closed(page)


def detached(page, old_id):
    stale(page)
    expect(page.locator("#camera-saved")).to_contain_text("未关联训练")
    expect(page.locator("#camera-download")).to_be_visible()
    assert page.evaluate("FitnessClips.count('standalone')") == 1
    assert page.evaluate("id => FitnessClips.count(id)", old_id) == 0
    assert page.evaluate("id => FitnessCamera.videoFor(id)", old_id) is None
    # The saved recording must be a playable partial movie.
    assert page.evaluate("""() => new Promise(resolve=>{
      const v=document.createElement('video');
      v.onloadeddata=()=>resolve(v.videoWidth>0);
      v.onerror=()=>resolve(false);
      v.src=document.querySelector('#camera-download').href;
    })""")


def local_turn(page, origin, finish):
    owner = enter(page, origin)
    page.locator("#camera-start").click()
    page.locator("#camera-confirm").check()
    record(page)
    other = second_tab(page, origin)
    # Ordinary edits to the same workout must not interrupt the live set.
    other.locator("#record-set").click()
    page.wait_for_function("JSON.parse(localStorage.getItem('fitness-workout-draft-v1')).entries[0].sets==1")
    assert page.evaluate("testRecorder.state==='recording' && mockCamera.track.readyState==='live'")
    if finish:
        other.get_by_role("button", name="完成训练", exact=True).click()
        other.wait_for_selector(".result-page")
    else:
        discard(other)
        other.evaluate("FitnessWorkout.start('下一场','俯卧撑')")
        page.wait_for_function("old=>FitnessWorkout.id() && FitnessWorkout.id()!==old", arg=owner)
    detached(page, owner)
    if finish:
        assert other.evaluate("data.logs[0].capturedClips || 0") == 0
    else:
        assert page.evaluate("FitnessClips.count(FitnessWorkout.id())") == 0
    page.goto(origin + "#train")
    page.goto(origin + "#camera")
    expect(page.locator("#camera-download")).to_be_hidden()
    assert page.locator("#camera-download").get_attribute("href") is None
    page.context.close()


def pending(page, origin, background):
    enter(page, origin)
    page.evaluate("""() => {
        const original=navigator.mediaDevices.getUserMedia;
        navigator.mediaDevices.getUserMedia=async (...args)=>{
            await new Promise(resolve=>{window.allowLater=resolve;});
            return original(...args);
        };
    }""")
    page.locator("#camera-start").click()
    page.wait_for_function("!!window.allowLater")
    if background:
        page.evaluate("visibilityForTest(true); visibilityForTest(false)")
    else:
        discard(second_tab(page, origin))
        page.wait_for_function("!FitnessWorkout.id()")
    page.evaluate("allowLater()")
    page.wait_for_function("mockCamera.track?.readyState==='ended'")
    if background:
        closed(page)
        expect(page.locator("#camera-start")).to_be_enabled()
    else:
        stale(page)
    page.context.close()


def background_preview(page, origin):
    owner = enter(page, origin)
    page.locator("#camera-start").click()
    page.wait_for_function("document.querySelector('#live').videoWidth>0")
    page.evaluate("visibilityForTest(true); visibilityForTest(false)")
    closed(page)
    expect(page.locator("#camera-start")).to_be_enabled()
    page.locator("#camera-start").click()
    page.locator("#camera-confirm").check()
    record(page)
    page.evaluate("visibilityForTest(true); visibilityForTest(false)")
    closed(page)
    expect(page.locator("#camera-download")).to_be_visible()
    page.wait_for_function("async id => await FitnessClips.count(id)===1", arg=owner)
    assert page.evaluate("FitnessClips.count('standalone')") == 0
    page.context.close()


def unreadable_session(page, origin):
    owner = enter(page, origin)
    page.locator("#camera-start").click()
    page.locator("#camera-confirm").check()
    record(page)
    # Permission can change without a storage event or a new draft. A cached
    # workout ID by itself cannot authorize continuing to capture.
    page.evaluate("""() => {
        const get=Storage.prototype.getItem;
        Storage.prototype.getItem=function(key) {
            if(key==='fitness-workout-draft-v1') throw new DOMException('unavailable','SecurityError');
            return get.call(this,key);
        };
    }""")
    detached(page, owner)
    page.context.close()


def station_turn(host, page, origin):
    host.goto(origin + "#station")
    host.evaluate("mockCamera.mode='rack'")
    host.get_by_label("这台设备拍什么").select_option("squat")
    host.locator("#station-open").click()
    host.wait_for_selector("#station-link")
    invitation = host.locator("#station-link").get_attribute("href")
    page.goto(origin + "#train")
    page.evaluate("FitnessWorkout.start('自由训练','杠铃背蹲')")
    page.wait_for_selector("#workout-camera")
    owner = page.evaluate("FitnessWorkout.id()")
    page.goto(invitation)
    page.locator("#camera-attach").check()
    page.locator("#camera-start").click()
    page.wait_for_function("document.querySelector('#live').videoWidth>0")
    viewport = page.locator("#camera-viewport")
    viewport.scroll_into_view_if_needed()
    rect = viewport.bounding_box()
    for point in page.evaluate("FitnessEquipment.templates.find(t=>t.id==='rackSide').anchors"):
        page.mouse.click(rect["x"] + point["x"]*rect["width"], rect["y"] + point["y"]*rect["height"])
    record(page)
    discard(second_tab(page, origin))
    detached(page, owner)
    host.wait_for_function("""old=>mockCamera.track.readyState==='ended' &&
        !document.querySelector('#station-link').hidden && document.querySelector('#station-link').href!==old""",
                           arg=invitation)
    assert not page.evaluate("FitnessStation.invited()")
    host.context.close()
    page.context.close()


if __name__ == "__main__":
    server = subprocess.Popen(["node", "--input-type=module", "-e", ADAPTER], cwd=ROOT,
                              stdout=subprocess.PIPE, text=True)
    try:
        url = f"http://127.0.0.1:{int(server.stdout.readline())}/"
        with sync_playwright() as pw:
            browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                args=["--autoplay-policy=no-user-gesture-required", "--disable-background-timer-throttling"])
            errors = []
            for finish in [True, False]:
                local_turn(new_tab(browser, url, errors), url, finish)
                print("PASS local recording", "finish" if finish else "discard and switch", flush=True)
            for hidden in [True, False]:
                pending(new_tab(browser, url, errors), url, hidden)
                print("PASS late permission", "background" if hidden else "discard", flush=True)
            background_preview(new_tab(browser, url, errors), url)
            print("PASS background preview and recording", flush=True)
            unreadable_session(new_tab(browser, url, errors), url)
            print("PASS revoked local draft access during recording", flush=True)
            station_turn(new_tab(browser, url, errors, "operator"), new_tab(browser, url, errors), url)
            print("PASS active station recording, peer release and new QR", flush=True)
            assert not errors, errors
            browser.close()
    finally:
        server.terminate()
        server.wait(timeout=6)
