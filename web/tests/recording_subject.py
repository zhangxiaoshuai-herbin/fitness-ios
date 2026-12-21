"""Exercise real recording boundaries and IndexedDB on local sample pixels."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import sync_playwright, expect
from training_photo import Files, ROOT, model_files, open_camera


# Return metadata only; the original blobs are never read by the test driver.
ROWS = """
async () => new Promise((ok,fail) => {
  const db=indexedDB.open('fitness-training-videos',1);
  db.onerror=()=>fail(db.error);
  db.onsuccess=()=>{
    const request=db.result.transaction('clips').objectStore('clips').getAll();
    request.onerror=()=>fail(request.error);
    request.onsuccess=()=>{
      ok(request.result.map(({blob,...rest})=>({...rest,size:blob.size})).sort((a,b)=>a.time-b.time));
      db.result.close();
    };
  };
})
"""


def run(page, origin):
    blocked, errors = [], []

    def local_only(route):
        req = route.request
        if req.method == "GET" and req.url.startswith(origin):
            return route.continue_()
        blocked.append(req.method)
        route.abort()

    page.context.route("**/*", local_only)
    page.on("pageerror", lambda error: errors.append(str(error)))
    open_camera(page, origin, workout=True)
    owner = page.evaluate("FitnessWorkout.id()")
    q = page.locator
    panel = q("#training-photo")
    q("#photo-action").click()
    expect(panel).to_have_attribute("data-mode", "confirm", timeout=35000)
    q("#photo-action").click()
    expect(panel).to_have_attribute("data-matched", "yes", timeout=10000)

    def record(total):
        expect(q("#camera-confirm")).to_be_enabled(timeout=12000)
        q("#camera-confirm").check()
        q("#camera-record").click()
        expect(q("#camera-stop")).to_be_visible()
        page.wait_for_timeout(1350)
        q("#camera-stop").click()
        page.wait_for_function("async n => await FitnessClips.count(FitnessWorkout.id())===n", arg=total)
        return page.evaluate(ROWS)

    first, = record(1)
    assert first["size"] > 0 and first["owner"] == owner
    assert set(first) == {"id", "owner", "label", "ext", "imported", "time", "size", "subjectHint", "subjectHintMs"}, first
    assert 0 <= first["subjectHintMs"] <= 1000
    box = first["subjectHint"]
    assert set(box) == {"x", "y", "width", "height"}
    # The preview is a cropped portrait area. The stored coordinates are
    # from the original landscape movie, in which the torso is right of centre.
    assert .54 < box["x"] + box["width"] / 2 < .66 and .09 < box["width"] < .22, box
    assert .26 < box["y"] + box["height"] / 2 < .49 and .2 < box["height"] < .48, box
    q("#photo-secondary").click()
    expect(panel).to_have_attribute("data-mode", "idle")
    old, second = record(2)
    assert old == first and second["id"] != old["id"]
    assert "subjectHint" not in second and "subjectHintMs" not in second

    q("#camera-back").click()
    review = q("#workout-clip").get_by_role("button", name="回看", exact=True)
    expect(review).to_have_count(2)
    review.first.click()
    expect(q(".opening-jump")).to_have_count(0)
    page.evaluate("document.querySelector('dialog').close()")
    review.last.click()
    q(".opening-jump").click()
    expect(q(".opening-review i")).to_be_visible()
    expect(q(".opening-jump")).to_have_attribute("aria-pressed", "true")
    actual = page.evaluate("""() => {
      const v=document.querySelector('dialog video'), b=document.querySelector('.opening-review i');
      const s=Math.min(v.clientWidth/v.videoWidth,v.clientHeight/v.videoHeight);
      return [(parseFloat(b.style.left)-(v.clientWidth-s*v.videoWidth)/2)/(v.videoWidth*s),
              (parseFloat(b.style.top)-(v.clientHeight-s*v.videoHeight)/2)/(v.videoHeight*s)];
    }""")
    assert abs(actual[0]-box["x"])<.002 and abs(actual[1]-box["y"])<.002
    if os.getenv("FITNESS_PHOTO_PREVIEW"):
        page.screenshot(path=os.path.join(os.environ["FITNESS_PHOTO_PREVIEW"],"lock-replay.png"))
    q("dialog video").evaluate("video=>video.play()")
    expect(q(".opening-review i")).to_be_hidden()
    page.evaluate("document.querySelector('dialog').close()")

    # Imports, detached captures, out-of-range coordinates, and a stale
    # owner must not pass metadata through even if the caller provides it.
    await_save = """async owner => {
      const valid={owner,subjectHint:{x:.4,y:.4,width:.2,height:.2},subjectHintMs:150};
      const sample=new Blob(['fixture'],{type:'video/webm'});
      for (const [id,external,meta] of [
        [owner,true,valid],[undefined,false,valid],['new-session',false,valid],
        [owner,false,{...valid,subjectHintMs:1001}],
        [owner,false,{...valid,subjectHint:{...valid.subjectHint,x:.95}}],
        [owner,false,{...valid,subjectHint:{...valid.subjectHint,y:NaN}}]
      ]) await FitnessClips.save(sample,id,'fixture','webm',external,meta);
    }"""
    page.evaluate(await_save, owner)
    page.reload()
    rows = page.evaluate(ROWS)
    assert len(rows) == 8 and [r for r in rows if "subjectHint" in r or "subjectHintMs" in r] == [first]
    assert not blocked and not errors, (blocked, errors)
    print("PASS one opening hint, raw coordinates at", first["subjectHintMs"], "ms, reload and unrelated recordings")


def slow_opening(browser, origin, crowded):
    # Force the live observations to arrive too late for the 370 ms gate.
    # Timing of the independent review must not turn a bystander into a hint.
    page=browser.new_page(viewport={'width':402,'height':874})
    page.add_init_script('''const BaseWorker=window.Worker;
        window.checks=0;
        window.Worker=class extends BaseWorker{
          set onmessage(fn){
            super.onmessage=!fn?null:event=>{
              if('match' in event.data)setTimeout(()=>fn(event),480);else fn(event);
            };
          }
          postMessage(data,ports){
            if(data.opening)window.checks++;
            return super.postMessage(data,ports);
          }
        };''')
    open_camera(page, origin, workout=True)
    q=page.locator
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-mode','confirm',timeout=35000)
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-matched','yes',timeout=10000)
    q('#camera-confirm').check()
    q('#camera-record').click()
    if crowded:
        page.evaluate("setScene('squat-two-lanes')")
    page.wait_for_function('window.checks===1', timeout=4000)
    page.wait_for_timeout(1600)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    saved,=page.evaluate(ROWS)
    assert ('subjectHint' in saved)==(not crowded),saved
    if not crowded:
        assert 0<saved['subjectHintMs']<1000
    page.close()
    print('PASS delayed opening with', 'two people' if crowded else 'one person')


if __name__ == "__main__":
    Files.models = model_files()
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Files, directory=str(ROOT / "dist"))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--autoplay-policy=no-user-gesture-required", "--enable-unsafe-swiftshader"])
                run(browser.new_page(locale="zh-CN", viewport={"width": 402, "height": 874}),
                    f"http://127.0.0.1:{server.server_port}/")
                for crowded in (False,True):
                    slow_opening(browser, f"http://127.0.0.1:{server.server_port}/", crowded)
                browser.close()
        finally:
            server.shutdown()
