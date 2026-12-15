"""Review the annotated squat fixture through the actual file picker and report."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles


def check(browser, origin):
    context = browser.new_context(viewport={'width':402, 'height':874}, is_mobile=True)
    page = context.new_page()
    page.set_default_timeout(6500)
    errors = []
    page.on('pageerror',lambda e: errors.append(str(e)))
    outbound=[]
    page.on("request",lambda request:outbound.append(request.url) if request.method in ("POST","PUT","PATCH") else None)
    page.goto(origin + '#today')
    page.locator('[data-action=workout]').first.click()
    page.locator('[name=exercise]').select_option('杠铃背蹲')
    root=Path(__file__).resolve().parents[2]
    file=Path(os.getenv('FITNESS_TEST_SQUAT',str(root/'Tests/Fixtures/squat-observed.mp4')))
    assert file.is_file(), 'Set FITNESS_TEST_SQUAT to the repository squat-observed.mp4 fixture.'
    def click(name):
        page.get_by_role('button',name=name,exact=True).click()
    def select(source):
        with page.expect_file_chooser() as event:
            click('从相册导入')
        event.value.set_files(source)
    def state():
        return page.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0]")
    select({'name':'broken.mp4','mimeType':'video/mp4','buffer':b'not a movie'})
    expect(page.locator('dialog [role=status]')).to_contain_text('不能播放')
    expect(page.get_by_role('button',name='保存到本次训练')).to_be_disabled()
    click('关闭')
    select(file)
    expect(page.get_by_role('button',name='保存到本次训练')).to_be_enabled()
    click('关闭')
    assert page.evaluate('FitnessClips.count(FitnessWorkout.id())')==0
    other=context.new_page()
    other.goto(page.url)
    select(file)
    expect(page.get_by_role('button',name='保存到本次训练')).to_be_enabled()
    other.locator('[name=exercise]').select_option('俯卧撑')
    expect(page.locator('[name=exercise]')).to_have_value('俯卧撑')
    click('保存到本次训练')
    expect(page.locator('dialog [role=status]')).to_contain_text('训练已更新')
    click('关闭')
    other.close()
    assert page.evaluate('FitnessClips.count(FitnessWorkout.id())')==0
    page.locator('[name=exercise]').select_option('杠铃背蹲')
    select(file)
    click('保存到本次训练')
    expect(page.locator('#workout-clip')).to_contain_text('外部录像 · 未校准机位')
    assert page.evaluate('FitnessClips.count(FitnessWorkout.id())')==1
    click('仅用录像完成')
    page.wait_for_selector('.result-page')
    assert state()['sets']==0 and state()['capturedClips']==1
    click('回看')
    page.get_by_label('播放速度').select_option('0.25')
    v=page.locator('dialog video')
    page.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
    v.evaluate('async v=>{v.muted=true;await v.play()}')
    page.wait_for_function("document.querySelector('dialog video').currentTime>0.10")
    assert v.evaluate('v=>v.playbackRate')==0.25
    v.evaluate('v=>v.pause()')
    for t in [3.25,6.25,9.25]:
        v.evaluate('(v,t)=>{v.currentTime=t}',t)
        page.wait_for_function("!document.querySelector('dialog video').seeking")
        click('标一次回位')
    click('填入 3 次')
    click('保存并计入训练')
    expect(page.locator('.clip-linked')).to_contain_text('杠铃背蹲 3 次')
    assert state()['entries'][0]['returnMarksMs']==[3250,6250,9250]
    assert state()['sets']==1 and state()['total']==3
    timing=page.locator('.clip-detail .timing-panel')
    expect(timing.locator('.timing-rows button')).to_have_count(2)
    expect(timing.locator('.timing-heading')).to_contain_text('中位 3.0 秒')
    before=state()
    for width in (320,375,402):
        page.set_viewport_size({'width':width,'height':874})
        assert timing.evaluate('e=>e.scrollWidth<=e.clientWidth+1 && e.getBoundingClientRect().right<=innerWidth+1')
    timing.locator('.timing-rows button').first.click()
    preview=page.locator('dialog .timing-review')
    expect(preview.locator('.timing-heading')).to_contain_text('第 1–2 次')
    page.wait_for_function("document.querySelector('dialog video').currentTime>3.5")
    page.get_by_label('播放速度').select_option('0.5')
    click('暂停')
    assert v.evaluate('v=>v.paused&&v.playbackRate===0.5')
    for width in (320,375,402):
        page.set_viewport_size({'width':width,'height':874})
        assert page.locator('dialog').evaluate('d=>d.scrollWidth<=d.clientWidth+1')
    if os.getenv('FITNESS_TEMPO_SCREENSHOT'):
        page.screenshot(path=os.environ['FITNESS_TEMPO_SCREENSHOT'])
    preview.locator('.timing-rows button').nth(1).click()
    page.wait_for_function("document.querySelector('dialog video').currentTime>6.3")
    expect(preview.locator('.timing-heading')).to_contain_text('第 2–3 次')
    assert 6.24<=v.evaluate('v=>v.currentTime')<9.3
    v.evaluate('v=>{v.currentTime=9.19}')
    page.wait_for_function("document.querySelector('dialog video').currentTime<6.65")
    click('后退 0.25 秒')
    page.wait_for_function("!document.querySelector('dialog video').seeking")
    assert v.evaluate('v=>v.paused&&v.currentTime>=6.25')
    click('循环回看')
    page.wait_for_function("!document.querySelector('dialog video').paused")
    click('关闭')
    page.wait_for_function("!document.querySelector('dialog video')?.getAttribute('src')")
    assert state()==before
    timing.scroll_into_view_if_needed()
    if os.getenv('FITNESS_REPORT_SCREENSHOT'):
        page.screenshot(path=os.environ['FITNESS_REPORT_SCREENSHOT'])
    page.reload()
    click('回看')
    expect(page.locator('.marker-list>div')).to_have_count(3)
    page.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
    page.locator('.marker-list>div').nth(1).locator('button').first.click()
    page.wait_for_function("!document.querySelector('dialog video').seeking")
    assert abs(v.evaluate('v=>v.currentTime')-6.25)<0.03
    def seek(t):
        v.evaluate('(v,t)=>{v.pause();v.currentTime=t}',t)
        page.wait_for_function("!document.querySelector('dialog video').seeking")
    page.locator('.review-window summary').click()
    seek(5.5)
    click('设为起点')
    seek(5.6)
    click('设为终点')
    expect(page.locator('.review-window small')).to_contain_text('至少晚 0.5 秒')
    seek(6.75)
    click('设为终点')
    expect(page.locator('.outside-range')).to_have_count(2)
    expect(page.locator('dialog [name=reps]')).to_have_value('3')
    expect(page.locator('#use-marks')).to_have_text('填入 1 次')
    v.evaluate("""v=>{v.muted=true;window.rangeLoops=0;
        v.addEventListener('seeked',()=>{if(Math.abs(v.currentTime-5.5)<0.15)window.rangeLoops++})}""")
    click('循环回看')
    page.wait_for_function('window.rangeLoops>=2')
    assert 5.45<=v.evaluate('v=>v.currentTime')<6.85
    click('停止循环')
    assert v.evaluate('v=>v.paused')
    seek(6.25)
    page.locator('dialog').evaluate('d=>d.scrollTop=0')
    if os.getenv('FITNESS_WINDOW_SCREENSHOT'):
        page.screenshot(path=os.environ['FITNESS_WINDOW_SCREENSHOT'])
    for width in (320,375,402):
        page.set_viewport_size({'width':width,'height':874})
        assert page.locator('dialog').evaluate('d=>d.scrollWidth<=d.clientWidth+1')
    click('填入 1 次')
    click('更新已关联的一组')
    expect(page.locator('.clip-linked')).to_contain_text('杠铃背蹲 1 次')
    expect(timing).to_have_count(0)
    assert state()['entries'][0]['reviewRangeMs']==[5500,6750]
    assert state()['entries'][0]['returnMarksMs']==[3250,6250,9250]
    assert state()['sets']==1 and state()['total']==1
    page.reload()
    click('回看')
    page.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
    expect(page.locator('.review-window summary')).to_have_text('0:05.50 – 0:06.75')
    expect(page.locator('.outside-range')).to_have_count(2)
    page.locator('.review-window summary').click()
    click('恢复整段')
    expect(page.locator('dialog [name=reps]')).to_have_value('1')
    expect(page.locator('#use-marks')).to_have_text('填入 3 次')
    click('填入 3 次')
    click('更新已关联的一组')
    expect(page.locator('.clip-linked')).to_contain_text('杠铃背蹲 3 次')
    assert state()['entries'][0]['reviewRangeMs'] is None
    assert state()['sets']==1 and state()['total']==3
    def set_marks(points,amount=3,selected=None):
        page.evaluate("""args=>{
            const data=JSON.parse(localStorage.getItem(storageKey));
            const entry=data.logs[0].entries[0];
            Object.assign(entry,{returnMarksMs:args[0],amount:args[1],reviewRangeMs:args[2]});
            localStorage.setItem(storageKey,JSON.stringify(data));
        }""",[points,amount,selected])
        page.reload()
        expect(page.locator('.clip-linked')).to_have_count(1)
    set_marks([500,1800,3800,8100],4)
    expect(timing.locator('.timing-heading')).to_contain_text('中位 2.0 秒')
    expect(timing.locator('.timing-high')).to_contain_text('第 3–4 次')
    expect(timing).to_contain_text('比最短多 3.0 秒')
    set_marks([500,1800,3800,8100],3,[1000,8500])
    expect(timing.locator('.timing-heading')).to_contain_text('中位 3.2 秒')
    expect(timing.locator('.timing-rows button').first).to_contain_text('第 2–3 次')
    set_marks([500,1800,3800,8100],2,[1000,4200])
    expect(timing.locator('.timing-rows button')).to_have_count(1)
    set_marks([500,1800,3800],4)
    expect(page.locator('.timing-warning')).to_contain_text('记录次数不同')
    set_marks([500,600,3800])
    expect(page.locator('.timing-warning')).to_contain_text('重复标记')
    set_marks([500,1800,900])
    expect(timing).to_have_count(0)
    assert not errors,errors
    assert not outbound,outbound
    context.close()


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as p:
                browser=p.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                check(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
    print('PASS local MP4 preview, cancel, unsupported media, video-only report, interval playback, timing safeguards, scoped marks and full restoration')
