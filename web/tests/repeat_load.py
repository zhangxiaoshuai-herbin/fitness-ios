"""Real recorder and pose worker. Only the equipment verdict is simulated."""
from pathlib import Path
from live_set import (start_locked, Files, model_files, ROOT, ThreadingHTTPServer, partial,
                      Thread, sync_playwright, expect, os, DRAFT, REPORT)


def run(browser, origin):
    p, errors = start_locked(browser, origin, rack=True)
    q = p.locator
    folder = os.environ.get("FITNESS_REPEAT_SHOTS")
    def shot(name):
        if folder:
            p.screenshot(path=str(Path(folder) / (name + ".png")))
    p.evaluate("window.preview = document.querySelector('#live').srcObject")
    for i in range(2):
        if i:
            p.evaluate("fixture.currentTime=0")
            p.wait_for_timeout(1200)
            p.wait_for_function("['yes','check'].includes(document.querySelector('#training-photo').dataset.matched)")
            if q('#photo-verify').is_visible():
                q('#photo-verify').click()
        expect(q('#training-photo')).to_have_attribute("data-matched", "yes")
        q('#camera-record').click()
        q('#camera-analyze').wait_for()
        p.wait_for_timeout(1250)
        p.evaluate("fixture.play()")
        p.wait_for_function("fixture.ended", timeout=18000)
        q('#camera-analyze').click()
        q('dialog[open] .clip-count').wait_for()
        p.wait_for_function("['pick','idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=70000)
        print("Take", i+1, "verified", p.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified'),
              q('dialog').inner_text()[:278], flush=True)
        assert not errors, errors
        expect(q("#count-confirm")).to_have_count(0)
        assert p.evaluate(DRAFT+".entries.filter(e=>e.videoClipID).length")==i
        assert not p.evaluate(REPORT)
        if not i:
            expect(q("#count-save")).to_have_text("保存这组 · 3 次")
            q("#count-apply").click()
            q("dialog [name=kg]").fill("42.5")
            q(".clip-verification [type=submit]").click()
        else:
            expect(q("#count-save")).to_have_text("沿用上组 42.5 kg，记 3 次")
            expect(q("dialog [name=kg]")).to_have_value("")
            p.wait_for_function("document.querySelector('dialog video').currentTime>0 && !document.querySelector('dialog video').seeking && document.querySelector('.count-note').innerText.startsWith('已停在第 ')")
            shot("second")
            q("#count-save").click()
        expect(q('dialog[open]')).to_have_count(0)
        expect(q('#camera-saved')).to_contain_text("3 次 · 42.5 kg")
        assert p.evaluate("preview===document.querySelector('#live').srcObject && preview.active")
        expect(q("#camera-record")).to_be_enabled()
        shot("saved"+str(i+1))
    q("#camera-back").click()
    expect(q("#recorded-summary")).to_contain_text("已记 2 组")
    p.reload()
    expect(q("#recorded-summary")).to_contain_text("已记 2 组")
    q(".workout-actions button[type=submit]:visible").click()
    expect(q(".motion-summary")).to_have_count(2)
    p.reload()
    expect(q(".motion-summary")).to_have_count(2)
    log = p.evaluate(REPORT)
    assert (log["sets"],log["total"]) == (2,6)
    assert len({e['videoClipID'] for e in log['entries']})==2
    assert all(e['name']=='杠铃背蹲' and e['amount']==3 and e['kg']==42.5 and
               len(e['motionReview']['cycles'])==3 for e in log['entries'])
    shot('history')
    assert not errors, errors
    p.close()
    print("PASS 2 x 3 x 42.5 kg, separate videos, reload and finish")


if __name__ == "__main__":
    Files.models=model_files()
    root=Path(os.environ.get("FITNESS_DIST", ROOT / "dist"))
    with ThreadingHTTPServer(("127.0.0.1",0),partial(Files,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--autoplay-policy=no-user-gesture-required","--enable-unsafe-swiftshader"])
                run(browser,f"http://127.0.0.1:{server.server_port}/")
                browser.close()
        finally:
            server.shutdown()
