"""Follow a photo-locked recording into a set without finishing the workout."""
from photo_to_report import (start_locked, Files, model_files, ROOT, ThreadingHTTPServer,
                             partial, Thread, sync_playwright, expect, os)

DRAFT="JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))"
REPORT="JSON.parse(localStorage.getItem(storageKey))?.logs?.[0]"


def run(browser,origin):
    page,errors=start_locked(browser,origin)
    q=page.locator
    q('#camera-confirm').check()
    page.evaluate("window.firstStream=document.getElementById('live').srcObject")
    for n in range(2):
        if n:
            page.evaluate("fixture.currentTime=0")
            page.wait_for_timeout(1200)
            page.wait_for_function("['yes','check'].includes(document.querySelector('#training-photo').dataset.matched)")
            if q('#photo-verify').is_visible():
                q('#photo-verify').click()
            expect(q('#training-photo')).to_have_attribute('data-matched','yes')
        q('#camera-record').click()
        q('#camera-analyze').wait_for()
        page.wait_for_timeout(1100)
        page.evaluate("fixture.play()")
        page.wait_for_function("fixture.ended",timeout=18000)
        q('#camera-analyze').click()
        expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
        q('dialog[open] .clip-count').wait_for()
        page.wait_for_function("['pick','idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=70000)
        print(q('dialog').inner_text()[:310],flush=True)
        assert not errors,errors
        if q('#count-confirm').count():
            assert not page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
            q('#count-confirm').click()
            expect(q('.clip-count')).to_have_attribute('data-state','done',timeout=70000)
        else:
            assert page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
        expect(q('#count-save')).to_have_text('保存这组 · 3 次')
        assert page.evaluate(DRAFT+".entries.filter(e=>e.videoClipID).length")==n
        assert not page.evaluate(REPORT)
        if n==0:
            q('#count-save').click()
        else:
            q('#count-apply').click()
            q('dialog [name=kg]').fill('12.5')
            q('.clip-verification [type=submit]').click()
        expect(q('dialog[open]')).to_have_count(0)
        expect(q('#camera-saved')).to_contain_text('已记入本次训练')
        assert page.evaluate("firstStream===document.getElementById('live').srcObject && firstStream.active")
        expect(q('#camera-record')).to_be_enabled()
        assert page.evaluate(DRAFT+".entries.filter(e=>e.videoClipID).length")==n+1
    q('#camera-back').click()
    expect(q('#recorded-summary')).to_contain_text('已记 2 组')
    page.reload()
    expect(q('#recorded-summary')).to_contain_text('已记 2 组')
    expect(q('#batch-set')).not_to_be_visible()
    q('#record-set').click()
    expect(q('#recorded-summary')).to_contain_text('已记 3 组')
    q('.workout-actions button[type=submit]:visible').click()
    expect(q('.motion-summary')).to_have_count(2)
    log=page.evaluate(REPORT)
    assert log['sets']==3 and log['total']==9 and len(log['entries'])==3,log
    a,b,c=log['entries']
    assert a['videoClipID']!=b['videoClipID'] and 'videoClipID' not in c
    assert a['kg'] is None and b['kg']==c['kg']==12.5
    assert a['motionReview'] and b['motionReview']
    assert not errors,errors
    print("PASS two sets, same preview, edited weight, manual set, reload and report")
    page.close()


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                run(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
