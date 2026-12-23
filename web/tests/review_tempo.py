"""Check the same real recording on twelve phase offsets and after a reload.

Run python android/prepare_assets.py first. No footage leaves the local server.
"""
from contextlib import redirect_stdout
import io
import os
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
from android_replay import ROOT, review
from review_wait import serve

OFFSETS=(60,66,70,75,80,90,100,110,120,130,140,150)


def check(browser, origin, offset, *, dismiss=False):
    width=320 if offset==90 else 402
    page=browser.new_page(viewport={'width':width,'height':874},is_mobile=True,
                          user_agent='Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile')
    errors=[]
    page.on('pageerror',lambda error:errors.append(str(error)))
    page.set_default_timeout(12000)
    q=page.locator

    def shot(name):
        folder=os.getenv('FITNESS_PHOTO_PREVIEW')
        if folder and offset in (66,90):
            page.screenshot(path=str(Path(folder)/f'tempo-{offset}-{name}.png'))

    try:
        page.goto(origin)
        with redirect_stdout(io.StringIO()):
            review(page,'sample',offset,(4.7,7.7,10.7))
        found=q('.clip-count .coach-found').inner_text()
        assert '回位一次' in found and '含中间休息' in found,found
        expect(q('.count-note')).to_contain_text('第 3 次')
        target=q('dialog video').evaluate('v=>v.currentTime')
        log='JSON.parse(localStorage.getItem(storageKey)).logs[0]'
        assert page.evaluate(log)['sets']==0
        if dismiss:
            q('dialog[open]').get_by_role('button',name='关闭',exact=True).click()
            expect(q('dialog[open]')).to_have_count(0)
            page.reload()
            expect(q('#workout-clip')).to_be_visible()
            data=page.evaluate(log)
            assert data['sets']==0 and data['entries']==[]
            expect(q('.motion-summary')).to_have_count(0)
            assert not errors,errors
            print('PASS dismiss without saving',flush=True)
            return
        shot('fresh')
        save=q('dialog[open] #count-save')
        expect(save).to_be_visible()
        if offset==66:
            # Send both before asynchronous storage has a chance to finish.
            save.evaluate('button=>{button.click();button.click()}')
        else:
            save.click()
        expect(q('.motion-summary .coach-found')).to_have_text(found)
        page.reload()
        expect(q('.motion-summary .coach-found')).to_have_text(found)
        raw=page.evaluate(log)
        assert raw['sets']==len(raw['entries'])==1
        entry=raw['entries'][0]
        cycles=entry['motionReview']['cycles']
        assert len(cycles)==3 and [c['end'] for c in cycles]==entry['returnMarksMs']
        assert abs(cycles[-1]['bottom']/1000-target)<.04
        q('.compare-open').click()
        expect(q('.rep-compare')).to_have_attribute('data-state','ready')
        assert q('.compare-card select').evaluate_all('a=>a.map(e=>e.selectedIndex)')==[0,2]
        assert q('.compare-card canvas').evaluate_all('a=>a.map(e=>Number(e.dataset.ms))')==[
            cycles[i]['bottom'] for i in (0,2)]
        note=q('.compare-note').inner_text()
        assert '慢了' not in note and '接近' not in note,note
        assert page.evaluate('dialog.scrollWidth<=dialog.clientWidth')
        shot('pair')
        assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0]')==raw
        print(offset,[c['end']-c['start'] for c in cycles],found,note,flush=True)
        assert not errors,errors
    finally:
        page.close()


if __name__=='__main__':
    with serve(ROOT/'android/app/build/generated/fitness') as origin, sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                                   args=['--enable-unsafe-swiftshader'])
        check(browser,origin,66,dismiss=True)
        for offset in OFFSETS:
            check(browser,origin,offset)
        browser.close()
        print('PASS 12 offsets, double save, immediate and saved reports, comparison frames and timestamps')
