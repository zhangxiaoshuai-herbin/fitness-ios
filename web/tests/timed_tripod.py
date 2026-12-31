"""Tripod timer through two real local photo, recording and report cycles."""
from pathlib import Path
from live_set import (start_locked, Files, model_files, ROOT, ThreadingHTTPServer, partial,
                      Thread, sync_playwright, expect, os, REPORT)


def run(browser, origin):
    p, errors = start_locked(browser, origin, before_lock=True)
    q = p.locator
    folder = os.environ.get('FITNESS_REPEAT_SHOTS')
    def shot(name):
        if folder:
            p.screenshot(path=str(Path(folder)/(name+'.png')))
    try:
        shot('offer')
        expect(q('#photo-timed')).to_be_visible()
        expect(q('#photo-timed')).to_have_text('是我，已入镜 · 5 秒后录')
        expect(q('#camera-confirm')).to_be_hidden()
        expect(q('#camera-confirm')).not_to_be_checked()
        expect(q('#photo-overlay button')).to_have_count(0)
        expect(q('.photo-solo')).to_be_visible()
        p.evaluate("""()=>{
          window.livePreview=document.querySelector('#live').srcObject;
          window.starts=[];
          const start=MediaRecorder.prototype.start;
          MediaRecorder.prototype.start=function(...args){
            starts.push(performance.now()-startTap);
            return start.apply(this,args);
          };
        }""")
        if os.getenv('FITNESS_CANCEL_FIRST')=='1':
            p.evaluate('window.startTap=performance.now()')
            q('#photo-timed').click()
            expect(q('#training-photo')).to_have_attribute('data-mode','waiting')
            p.evaluate('window.firstLock=TrainingPhoto.lockFor(FitnessWorkout.id())')
            q('#photo-secondary').click()
            expect(q('#training-photo')).to_have_attribute('data-mode','tracking')
            p.wait_for_timeout(6000)
            assert p.evaluate('starts.length===0 && !!firstLock && firstLock===TrainingPhoto.lockFor(FitnessWorkout.id())')
            expect(q('#camera-confirm')).to_be_checked()
            expect(q('#photo-timed')).to_have_text('延时 5 秒')
            expect(q('#photo-timed')).to_be_visible()
            shot('retry')
        for i in range(2):
            if i:
                p.evaluate('fixture.currentTime=0')
                expect(q('#photo-timed')).to_have_text('延时 5 秒',timeout=10000)
            expect(q('#photo-timed')).to_be_enabled()
            shot('ready'+str(i))
            p.evaluate('window.away=true;window.startTap=performance.now()')
            q('#photo-timed').click()
            expect(q('#training-photo')).to_have_attribute('data-mode','waiting')
            expect(q('#camera-confirm')).to_be_checked()
            p.wait_for_timeout(1200)
            assert p.evaluate('starts.length')==i
            shot('countdown')
            p.evaluate('window.away=false')
            q('#camera-analyze').wait_for(timeout=10000)
            elapsed=p.evaluate('starts.at(-1)')
            print('Single tap to capture',elapsed,'ms',flush=True)
            assert 5000<=elapsed<9500
            assert p.evaluate('livePreview===document.querySelector("#live").srcObject')
            p.wait_for_timeout(1250)
            p.evaluate('fixture.play()')
            p.wait_for_function('fixture.ended',timeout=20000)
            q('#camera-analyze').click()
            expect(q('#count-save')).to_have_text('保存这组 · 3 次',timeout=65000)
            expect(q('#count-confirm')).to_have_count(0)
            shot('report'+str(i))
            q('#count-save').click()
            expect(q('dialog[open]')).to_have_count(0)
            expect(q('#camera-record')).to_be_enabled(timeout=9000)
        assert p.evaluate('starts.length')==2
        q('#camera-back').click()
        q('.workout-actions button[type=submit]:visible').click()
        expect(q('.motion-summary')).to_have_count(2)
        p.reload()
        expect(q('.motion-summary')).to_have_count(2)
        log=p.evaluate(REPORT)
        assert (log['sets'],log['total'])==(2,6)
        assert len({e['videoClipID'] for e in log['entries']})==2
        assert not errors,errors
        print('PASS two delayed starts, two distinct three-rep reviews after reload')
    except Exception:
        shot('failure')
        print('Failing page:',p.locator('body').inner_text()[:590],errors)
        raise
    finally:
        p.close()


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
