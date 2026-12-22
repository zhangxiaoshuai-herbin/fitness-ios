"""Offline lane swap during recording. Check native commands, not physical audio timing."""

import sys
from training_photo import (
    Files,
    ROOT,
    CAPTURE,
    partial,
    ThreadingHTTPServer,
    Thread,
    sync_playwright,
    expect,
    os,
)
from pathlib import Path

app = ROOT.parent / "android/app"
assets = Path(sys.argv[1]) if len(sys.argv) > 1 else app / "build/generated/fitness"
assert (
    assets / "android.js"
).is_file(), "First run python android/prepare_assets.py or supply the extracted APK assets directory"
Files.models = {}
with ThreadingHTTPServer(
    ("127.0.0.1", 0), partial(Files, directory=str(assets))
) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        with sync_playwright() as pw:
            b = pw.chromium.launch(
                executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                args=[
                    "--enable-unsafe-swiftshader",
                    "--autoplay-policy=no-user-gesture-required",
                ],
            )
            p = b.new_page(viewport={"width": 402, "height": 874}, is_mobile=True)
            p.set_default_timeout(16000)
            p.goto(f"http://127.0.0.1:{server.server_port}/#train")
            p.evaluate(
                CAPTURE.replace("let picture;", "let picture;window.offset=0;").replace(
                    "ctx.drawImage(picture,0,0)", "ctx.drawImage(picture,offset,0)"
                )
            )
            p.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
            q = p.locator
            # Only the native endpoint is simulated. The real Android message bridge,
            # worker, photo matching, recording and storage are exercised by the page.
            p.evaluate(
                """()=>{
    window.spoken=[];
    const channel=new MessageChannel();
    channel.port1.onmessage=e=>{spoken.push(e.data);if(e.data==='on')channel.port1.postMessage('ready');};
    window.dispatchEvent(new MessageEvent('message',{data:'training-headset',ports:[channel.port2]}));
   }"""
            )
            q("#workout-camera").click()
            q("#camera-start").click()
            q("#photo-action").click()
            row = q("#training-photo")
            expect(row).to_have_attribute("data-mode", "confirm", timeout=22000)
            q("#photo-action").click()
            expect(row).to_have_attribute("data-matched", "yes", timeout=10000)
            q("#coach-mode").select_option("live")
            p.evaluate(
                """()=>{
    const fn=CoachVoice.feedback;
    window.cues=[];
    CoachVoice.feedback=(event,locked)=>{cues.push([event,locked]);fn(event,locked);};
   }"""
            )
            q("#camera-confirm").check()
            q("#camera-record").click()
            q("#camera-stop").wait_for()
            p.wait_for_function("cues.length>=4 && cues.at(-1)[1]===true")
            p.evaluate("window.offset=-85")
            expect(row).to_have_attribute("data-matched", "check", timeout=7000)
            expect(q("#coach-control small")).to_contain_text("已暂停")
            expect(q("#photo-verify")).to_be_hidden()
            p.wait_for_function("spoken.includes('squat') && spoken.at(-1)==='quiet'")
            print(p.evaluate("spoken"))
            p.evaluate("cues.length=0;window.offset=0")
            p.wait_for_function("cues.length>=7")
            assert p.evaluate(
                "cues.every(([event,lock])=>!event&&!lock) && spoken.at(-1)==='quiet'"
            )
            expect(row).to_have_attribute("data-matched", "check")
            expect(q("#camera-stop")).to_be_visible()
            q("#camera-viewport").evaluate("e=>e.scrollIntoView({block:'start'})")
            if os.getenv("FITNESS_PHOTO_PREVIEW"):
                p.screenshot(
                    path=str(Path(os.environ["FITNESS_PHOTO_PREVIEW"]) / "paused.png")
                )
            q("#camera-stop").click()
            expect(q("#camera-saved")).to_contain_text("已保存到本次训练")
            expect(q("#photo-verify")).to_be_visible()
            assert p.evaluate("data.logs.length===0")
            print(
                "PASS",
                assets,
                "recording stayed active, coach paused until stop and no automatic adoption",
            )
            b.close()
    finally:
        server.shutdown()
