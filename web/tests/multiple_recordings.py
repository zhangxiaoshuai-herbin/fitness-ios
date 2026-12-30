"""One live camera, two actual MediaRecorder clips, review in reverse order."""
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from pathlib import Path
import os
import argparse

from playwright.sync_api import sync_playwright, expect
from training_photo import Files, ROOT, model_files
from photo_to_report import start_locked
from recording_subject import ROWS


def check(browser, origin, android_camera=None, save="edit"):
    page,errors=start_locked(browser,origin,android_camera)
    q=page.locator
    def click(label):
        page.get_by_role('button',name=label,exact=True).click()
    def log():
        return page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0]')
    def shot(stage):
        if folder:=os.environ.get('FITNESS_MULTI_SCREENSHOTS'):
            page.screenshot(path=str(Path(folder)/(stage+'.png')))
    owner=page.evaluate("FitnessWorkout.id()")
    for index in range(2):
        if index:
            page.evaluate("rewindSet()" if android_camera else "fixture.currentTime=0")
            expect(q('#camera-record')).to_have_text('录下一组')
            page.wait_for_function("['yes','check'].includes(document.querySelector('#training-photo').dataset.matched)")
            if q('#photo-verify').is_visible():
                q('#photo-verify').click()
            expect(q('#training-photo')).to_have_attribute('data-matched','yes')
        if index:
            # A new frame must restore the user's original confirmation.
            # Clicking while it becomes enabled would deselect it.
            expect(q('#camera-confirm')).to_be_checked(timeout=8000)
            expect(q('#camera-record')).to_be_enabled(timeout=8000)
        else:
            q('#camera-confirm').check()
        q('#camera-record').click()
        q('#camera-stop').wait_for()
        if android_camera:
            page.wait_for_timeout(1600)
            page.evaluate('performSet()' if index else 'performSet(6.72)')
            delivery=page.evaluate('window.delivery')
            print('Camera delivery',delivery,flush=True)
            assert delivery['frames']==(150 if index else 101),delivery
            assert page.evaluate("window.encodedType.includes('vp8') && !window.testError")
        else:
            page.wait_for_timeout(650)
            page.evaluate("fixture.play()")
            if not index:
                page.wait_for_function("fixture.currentTime >= 6.72")
                page.evaluate('fixture.pause()')
            else:
                page.wait_for_function('fixture.ended')
        expect(q('#camera-status')).to_contain_text('等 1 秒')
        # Follow the same finish cue as in the Android recording test.
        # performSet keeps the stream live for 400 ms after the last lift.
        page.wait_for_timeout(600 if android_camera else 1000)
        q('#camera-stop').click()
        page.wait_for_function('n=>FitnessClips.count(FitnessWorkout.id()).then(x=>x===n)',arg=index+1)
    expect(q('#camera-saved')).to_contain_text('本次已存 2 段')
    clips=page.evaluate(ROWS)
    assert len(clips)==2 and all(c['owner']==owner and c.get('subjectHint') and c['size']>0 for c in clips),clips
    if android_camera:
        page.evaluate("endCamera()")
    q('#camera-back').click()
    expect(q('.workout-actions button:visible')).to_have_count(2)
    q('#workout-video-only').click()
    expect(q('.clip-detail')).to_have_count(2)
    assert not page.evaluate("id=>TrainingPhoto.hasReference(id)",owner)
    assert log()['sets']==0
    expect(q('dialog[open]')).to_have_count(0)
    shot('start')
    q('.clip-detail').nth(1).get_by_role('button',name='分析动作').click()
    for i in [1,0]:
        expect(q('#dialog-title')).to_contain_text(f'第 {i+1} 段')
        expect(q('#count-confirm')).to_be_enabled(timeout=35000)
        expect(q('.count-note')).to_contain_text('开录位置预选')
        expect(q('dialog [name=reps]')).to_have_value('')
        expect(q('dialog [name=kg]')).to_have_value('')
        q('#count-confirm').click()
        page.wait_for_function("['idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=55000)
        print('clip',i+1,q('.clip-count').inner_text(),flush=True)
        expect(q('#count-apply')).to_have_text('改次数或填重量')
        expect(q('#count-save')).to_be_visible()
        expect(q('#count-only')).to_have_count(i)
        if save!='edit':
            assert log()['sets']==1-i
            expect(q('.clip-verification')).to_be_hidden()
            expect(q('#count-save')).to_have_text('保存这组，继续下一段' if i else '保存这组 · 2 次')
            if i and save=='only':
                q('#count-only').click()
                expect(q('dialog[open]')).to_have_count(0)
                expect(q('.clip-series .checked')).to_have_count(1)
                assert log()['total']==3 and log()['entries'][0]['videoClipID']==clips[1]['id']
                page.reload()
                expect(q('.clip-detail')).to_have_count(2)
                expect(q('dialog[open]')).to_have_count(0)
                q('.clip-detail').first.get_by_role('button',name='分析动作').click()
            else:
                q('#count-save').click()
            continue
        q('#count-apply').click()
        q('dialog [name=kg]').fill(str(10+i*5))
        assert log()['sets']==1-i
        if i:
            expect(q('#review-next')).not_to_be_checked()
            q('#review-next').check()
            shot('onward')
        else:
            expect(q('#review-next')).to_have_count(0)
        click('保存并计入训练')
    expect(q('.clip-series .checked')).to_have_count(2)
    page.reload()
    expect(q('.motion-summary')).to_have_count(2)
    expect(q('dialog[open]')).to_have_count(0)
    for width in [320,402]:
        page.set_viewport_size({'width':width,'height':874})
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
        shot('report'+str(width))
    saved=log()
    assert (saved['sets'],saved['total'])==(2,5)
    assert [e['videoClipID'] for e in saved['entries']]==[c['id'] for c in clips]
    expected=[(2,10),(3,15)] if save=='edit' else [(2,None),(3,None)]
    assert [(e['amount'],e['kg']) for e in saved['entries']]==expected
    assert all(len(e['motionReview']['cycles'])==e['amount'] for e in saved['entries'])
    q('.clip-series button').nth(1).click()
    q('.clip-detail').nth(1).get_by_role('button',name='回看',exact=True).click()
    expect(q('dialog [name=reps]')).to_have_value('3')
    q('dialog [name=reps]').fill('4')
    click('更新已关联的一组')
    expect(q('.motion-summary')).to_have_count(1)
    assert log()['entries'][0]==saved['entries'][0] and log()['sets']==2 and log()['total']==6
    assert not errors, errors
    print('PASS one photo, 2 + 3, reverse review, reload, isolated correction',save)
    page.close()


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--android-fixture',action='store_true',
        help='Run the emulator camera input in Chromium after python android/prepare_assets.py')
    parser.add_argument('--save',choices=['edit','next','only'],default='edit',
        help='Edit weight, save and continue, or save only the current clip')
    args=parser.parse_args()
    android=args.android_fixture
    app=ROOT.parent/'android/app'
    camera=app/'src/androidTest/assets/record-camera.js' if android else None
    root=app/'build/generated/fitness' if android else ROOT/'dist'
    if android and not (root/'media-decode.mjs').is_file():
        parser.error("Run python android/prepare_assets.py before this test")
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                check(browser,f'http://127.0.0.1:{server.server_port}/',camera,args.save)
                browser.close()
        finally:
            server.shutdown()
