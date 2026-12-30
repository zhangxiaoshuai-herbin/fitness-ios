"""Exercise the real file picker, report, WASM pose worker and persisted local sets."""
from training_photo import Files, model_files, ROOT, MOVIES
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import expect, sync_playwright
from pathlib import Path
import os


def check(browser, origin, fixture, movement, width, setup=None):
    context=browser.new_context(viewport={'width':width,'height':874},is_mobile=True)
    page=context.new_page()
    page.set_default_timeout(8000)
    if setup: setup(page)
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.on("request",lambda r:errors.append(r.method) if r.method!='GET' or not r.url.startswith((origin,'blob:','data:')) else None)
    q=page.locator
    def click(label):
        page.get_by_role('button',name=label,exact=True).click()
    def log():
        return page.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0]")
    def shot(stage):
        if os.getenv('FITNESS_PHOTO_PREVIEW'):
            page.screenshot(path=str(Path(os.environ['FITNESS_PHOTO_PREVIEW'])/(fixture+'-'+stage+'.png')))
    page.goto(origin+'#today')
    q('[data-action=workout]').first.click()
    q('[name=exercise]').select_option(movement)
    with page.expect_file_chooser() as event:
        click('从相册导入')
    event.value.set_files(MOVIES/(fixture+'.mp4'))
    click('保存到本次训练')
    click('仅用录像完成')
    q('.result-page').wait_for()
    assert log()['sets']==0
    click('分析动作')
    if fixture=='squat-observed':
        q('#count-cancel').click()
        expect(q('.clip-count')).to_have_attribute('data-state','idle')
        q('#count-start').click()
        q('[name=movement]').select_option('传统硬拉')
        expect(q('.clip-count')).to_be_hidden()
        expect(q('#count-confirm')).to_have_count(0)
        q('[name=movement]').select_option(movement)
        q('#count-start').click()
    q('#count-confirm').wait_for(timeout=45000)
    bench=movement=='杠铃卧推'
    if bench:
        expect(q('#count-confirm')).to_have_text('是我的杠铃，开始分析')
        expect(q('[data-person]')).to_have_count(0)
    shot('pick')
    if fixture=='squat-two-lanes':
        expect(q('#count-confirm')).to_be_disabled()
        for lane,expected in enumerate([[3.25,6.25],[5.25]]):
            if lane:
                q('#count-start').click()
                q('#count-confirm').wait_for(timeout=45000)
                expect(q('#count-confirm')).to_be_disabled()
            people=q('[data-person]').all()
            assert len(people)==2
            sorted(people,key=lambda b:b.bounding_box()['x'])[lane].click()
            q('#count-confirm').click()
            expect(q('.clip-count')).to_have_attribute('data-state','done',timeout=65000)
            times=[float(value.split(':')[-1]) for value in q('.count-times button').all_text_contents()]
            print('lane',lane,times,flush=True)
            assert len(times)==len(expected) and all(abs(a-b)<=.32 for a,b in zip(times,expected))
            assert not q('#count-break').count() and log()['sets']==0
            if lane: expect(q('#count-apply')).to_have_count(0)
            else: expect(q('#count-apply')).to_have_text('采用 2 次')
            shot('right' if lane else 'left')
        assert not errors, errors
        context.close()
        return
    q('#count-confirm').click()
    page.wait_for_function("['idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=65000)
    print(fixture,q('.clip-count').inner_text(),errors,flush=True)
    blocked=fixture in ('squat-crossing','pulldown-occluded','bench-occluded','bench-frame-gap')
    if not blocked:
        expect(q('.count-note')).to_contain_text('已停在第 ')
    shot('result')
    assert log()['sets']==0 and not q('[name=reps]').input_value()
    if blocked:
        expect(q('#count-break')).to_be_visible()
        assert q('dialog video').evaluate('v=>v.paused && v.currentTime<=.1')
        expect(q('#count-apply')).to_have_count(0)
        assert q('.count-times button').count()<=1
        if bench:
            expect(q('.count-times button')).to_have_count(1)
            assert abs(float(q('.count-times button').inner_text().split(':')[-1])-2.38)<=.25
            expect(q('.coach-found')).to_have_count(0)
    else:
        pull=movement=='高位下拉'
        count=2 if pull else 4 if fixture=='bench-front-view' else 3
        expect(q('.count-times button')).to_have_count(count)
        expect(q('.coach-tip')).to_be_visible()
        expect(q('#count-save')).to_have_count(0)
        q('.count-area .coach-details summary').click()
        q('.count-bottom button').first.click()
        page.wait_for_function("!document.querySelector('dialog video').seeking")
        assert (.4 if bench else 1)<q('dialog video').evaluate("v=>v.currentTime")<3.5
        q('#count-apply').click()
        expect(q('[name=reps]')).to_have_value(str(count))
        assert log()['sets']==0
        click('保存并计入训练')
        expect(q('.motion-summary')).to_be_visible()
        entry=log()['entries'][0]
        assert len(entry['motionReview']['cycles'])==count
        assert entry['returnMarksMs']==[c['end'] for c in entry['motionReview']['cycles']]
        expected=[3250,6250,9250] if fixture=='squat-observed' else [3400,7120,10500]
        if bench:
            expected=[1500,3330,5000,6670] if count==4 else [2380,4250,6120]
            assert all(abs(a-b)<=250 for a,b in zip(entry['returnMarksMs'],expected)),entry
            for i,c in enumerate(entry['motionReview']['cycles']):
                assert c['source']=='bar' and 'angle' not in c and 'issue' not in c
                if count==3:
                    assert abs(c['bottom']-[1500,3380,5250][i])<=180
            expect(q('.motion-summary')).to_contain_text('推起约')
        elif pull:
            a,b=entry['returnMarksMs']
            assert 3900<=a<=4550 and 7350<=b<=7950,(a,b)
            assert all('issue' not in c for c in entry['motionReview']['cycles'])
        else:
            assert all(abs(a-b)<=250 for a,b in zip(entry['returnMarksMs'],expected)),entry
        page.reload()
        q('.motion-summary').scroll_into_view_if_needed()
        shot('saved')
        before=log()
        q('.compare-open').click()
        pair=q('.rep-compare')
        expect(pair).to_have_attribute('data-state','ready',timeout=15000)
        assert not page.evaluate("document.querySelector('dialog').scrollWidth>document.querySelector('dialog').clientWidth")
        assert len(pair.locator('canvas').all())==2
        cycles=entry['motionReview']['cycles']
        def verify(field):
            expect(pair).to_have_attribute('data-state','ready',timeout=12000)
            which=pair.locator('select').evaluate_all("a=>a.map(s=>s.selectedIndex)")
            assert which[0]!=which[1]
            times=pair.locator('canvas').evaluate_all("a=>a.map(c=>Number(c.dataset.ms))")
            expected=[cycles[i][field] for i in which]
            assert times==expected,(times,expected)
            # Confirm actual pixels against the same positions in an independent player.
            differences=page.evaluate("""async times=>{
              const v=document.createElement('video');v.muted=true;v.playsInline=true;
              await new Promise((ok,no)=>{v.onloadeddata=ok;v.onerror=no;v.src=document.querySelector('.clip-detail a[download]').href});
              const out=[];
              for(const [i,c] of Array.from(document.querySelectorAll('.rep-compare canvas')).entries()){
                await new Promise((ok,no)=>{v.onseeked=ok;v.onerror=no;v.currentTime=times[i]/1000});
                const temp=document.createElement('canvas');temp.width=c.width;temp.height=c.height;
                const ctx=temp.getContext('2d',{alpha:false});
                ctx.drawImage(v,0,0,c.width,c.height);
                const a=ctx.getImageData(0,0,c.width,c.height).data;
                const b=c.getContext('2d').getImageData(0,0,c.width,c.height).data;
                out.push(a.reduce((n,x,i)=>n+Number(Math.abs(x-b[i])>3),0)/a.length);
              }
              v.removeAttribute('src');v.load();return out;
            }""",times)
            assert max(differences)<.002,differences
        verify('bottom')
        shot('compare')
        if bench:
            expect(pair).not_to_contain_text('角约')
            expect(pair).not_to_contain_text('起身')
        if pull:
            expect(pair).to_contain_text('肘角')
            for phase,label in [(25,'下拉'),(75,'上放')]:
                pair.locator('input').evaluate(" (s,v)=>{s.value=v;s.dispatchEvent(new Event('input'))}",str(phase))
                expect(pair).to_have_attribute('data-state','ready',timeout=12000)
                assert label in pair.locator('canvas').first.get_attribute('aria-label')
        if count>2:
            pair.locator('select').first.select_option(str(count-1))
            pair.locator('select').last.select_option('0')
        else:
            expect(pair.locator('select').first).to_be_disabled()
        pair.locator('input').evaluate("""s=>{for(let i=0;i<=100;i++){s.value=i;s.dispatchEvent(new Event('input'))}}""")
        verify('end')
        shot('compare-end')
        pair.locator('[data-phase="0"]').click()
        verify('start')
        pair.locator('[data-phase="50"]').click()
        page.evaluate("dialog.close()")
        expect(q('.rep-compare canvas')).to_have_count(0)
        assert log()==before
        assert not errors,errors
        print('PASS unmodified report, comparison frames and 101 rapid changes',fixture,flush=True)
        q('.motion-summary button').first.click()
        expect(q('[name=reps]')).to_have_value(str(count))
        expect(q('.marker-list>div')).to_have_count(count)
        if fixture=='squat-observed':
            q('#count-start').click()
            q('#count-confirm').click()
            expect(q('.clip-count')).to_have_attribute('data-state','done',timeout=50000)
            expect(q('#count-apply')).to_have_count(0)
            expect(q('.count-area')).to_contain_text('已保留原记录')
            q('dialog video').evaluate("v=>v.currentTime=4")
            page.wait_for_function("!document.querySelector('dialog video').seeking")
            q('.review-window summary').click()
            q('[data-at=start]').click()
            expect(q('.clip-count')).to_have_attribute('data-state','idle')
            expect(q('.marker-list .outside-range')).to_have_count(1)
            q('#count-start').click()
            q('#count-confirm').click()
            expect(q('.clip-count')).to_have_attribute('data-state','done',timeout=50000)
            expect(q('.clip-count .count-times button')).to_have_count(2)
            assert log()['entries'][0]==entry
            q('[data-reset]').click()
            q('[name=reps]').fill('4')
            click('更新已关联的一组')
            expect(q('.motion-summary')).to_have_count(0)
            assert log()['entries'][0]['amount']==4 and not log()['entries'][0].get('motionReview')
        elif bench:
            q('#count-start').click()
            q('#count-cancel').click()
            assert log()['entries'][0]==entry
        else:
            page.route('**/pose/*',lambda route:route.fulfill(status=503))
            q('#count-start').click()
            expect(q('.count-note')).to_contain_text('暂时无法分析',timeout=18000)
            expect(q('[name=reps]')).to_have_value(str(count))
            assert log()['entries'][0]==entry
    assert not errors,errors
    context.close()


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                for name,movement,width in [('bench-observed','杠铃卧推',402),('bench-front-view','杠铃卧推',320),
                        ('bench-occluded','杠铃卧推',402),('bench-frame-gap','杠铃卧推',402),
                        ('squat-observed','徒手深蹲',402),('pushup-observed','俯卧撑',320),
                        ('pulldown-observed','高位下拉',393),('pulldown-occluded','高位下拉',320),
                        ('squat-crossing','杠铃背蹲',402),('squat-two-lanes','徒手深蹲',402)]:
                    if not os.getenv('ONLY_CLIP') or os.getenv('ONLY_CLIP')==name:
                        check(browser,f'http://127.0.0.1:{server.server_port}/',name,movement,width)
                browser.close()
        finally:
            server.shutdown()
