"""Check recording-to-set links with local synthetic video, no uploads or real camera."""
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
    page.goto(origin + '#today')
    page.locator('[data-action=workout]').first.click()
    page.locator('[name=exercise]').select_option('俯卧撑')
    page.locator('#batch-set summary').click()
    page.locator('[name=sets]').fill('3')
    page.locator('[name=amount]').fill('10')
    page.locator('[name=kg]').fill('5')
    page.evaluate("""async()=>{
        const canvas=document.createElement('canvas');
        canvas.width=320;canvas.height=180;
        const ctx=canvas.getContext('2d'),stream=canvas.captureStream(12);
        const rec=new MediaRecorder(stream,{mimeType:"video/webm;codecs=vp8"}), chunks=[];
        rec.ondataavailable=e=>chunks.push(e.data);
        const done=new Promise(resolve=>rec.onstop=resolve);
        rec.start();
        for(let i=0;i<14;i++){
            ctx.fillStyle=i%2?'#4d4':'#245';ctx.fillRect(0,0,320,180);
            await new Promise(r=>setTimeout(r,100));
        }
        rec.stop();await done;stream.getTracks().forEach(t=>t.stop());
        const clip=new Blob(chunks,{type:'video/webm'});
        if(!clip.size)throw new Error('Recording did not produce video');
        await FitnessClips.save(clip,FitnessWorkout.id(),'俯卧撑','webm');
        await FitnessClips.save(clip,FitnessWorkout.id(),'杠铃卧推','webm');
        await FitnessClips.save(clip,'another-session','高位下拉','webm');
    }""")
    def click(pg, name):
        pg.get_by_role('button',name=name,exact=True).click()
    def play(pg,name):
        pg.locator('#workout-clip strong').filter(has_text=name).locator('..').get_by_role('button',name='回看',exact=True).click()
        pg.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
        return pg.locator('dialog form.clip-verification')
    def log():
        return page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0]')
    click(page,'完成训练')
    page.locator('.result-page').wait_for()
    assert (log()['capturedClips'],log()['sets'],log()['total'])==(2,3,30)
    expect(page.locator('#workout-clip strong')).to_have_count(2)
    form=play(page,'俯卧撑')
    expect(form.locator('[name=movement]')).to_have_value('俯卧撑')
    form.locator('[name=target]').select_option('0/1')
    expect(form.locator('[name=kg]')).to_have_value('5')
    video=page.locator('dialog video')
    page.get_by_label('播放速度').select_option('0.5')
    assert video.evaluate('v=>v.playbackRate')==0.5
    click(page,'前进 0.25 秒')
    page.wait_for_function("!document.querySelector('dialog video').seeking")
    assert abs(video.evaluate('v=>v.currentTime')-0.25)<0.03,video.evaluate('v=>[v.currentTime,v.duration]')
    click(page,'标一次回位')
    click(page,'标一次回位')
    expect(page.locator('.marker-list>div')).to_have_count(1)
    click(page,'前进 0.25 秒')
    click(page,'标一次回位')
    expect(page.locator('.marker-list>div')).to_have_count(2)
    expect(form.locator('[name=reps]')).to_have_value('10')
    click(page,'填入 2 次')
    expect(form.locator('[name=reps]')).to_have_value('2')
    form.locator('[name=target]').select_option('new')
    expect(form.locator('[name=reps]')).to_have_value('2')
    form.locator('[name=target]').select_option('0/1')
    expect(form.locator('[name=reps]')).to_have_value('2')
    click(page,'删除第 1 个标记')
    expect(form.locator('[name=reps]')).to_have_value('2')
    click(page,'后退 0.25 秒')
    click(page,'标一次回位')
    expect(page.locator('.marker-list>div')).to_have_count(2)
    page.locator('.marker-list>div').last.locator('button').first.click()
    page.wait_for_function("!document.querySelector('dialog video').seeking")
    assert abs(video.evaluate('v=>v.currentTime')-0.50)<0.03
    form.locator('[name=reps]').fill('8')
    click(page,'保存并计入训练')
    expect(page.locator('.clip-linked')).to_contain_text('俯卧撑 8 次')
    assert [row['amount'] for row in log()['entries']]==[10,8,10]
    assert log()['entries'][1]['returnMarksMs']==[250,500]
    assert (log()['sets'],log()['total'])==(3,28)
    page.reload()
    form=play(page,'俯卧撑')
    expect(form.locator('[name=target]')).to_be_disabled()
    expect(page.locator('.marker-list>div')).to_have_count(2)
    expect(form.locator('[name=reps]')).to_have_value('8')
    other=context.new_page()
    other.goto(page.url)
    stale=play(other,'俯卧撑')
    form.locator('[name=reps]').fill('12')
    click(page,'更新已关联的一组')
    expect(page.locator('.clip-linked')).to_contain_text('俯卧撑 12 次')
    stale.locator('[name=reps]').fill('17')
    click(other,'更新已关联的一组')
    expect(stale.locator('[role=status]')).to_contain_text('其他页面修改')
    assert (log()['sets'],log()['total'])==(3,32)
    other.close()
    page.set_viewport_size({'width':320,'height':568})
    form=play(page,'杠铃卧推')
    expect(page.locator('.marker-list>div')).to_have_count(0)
    assert page.locator('dialog').evaluate('el=>el.scrollWidth<=el.clientWidth+1')
    form.locator('[name=reps]').fill('5')
    form.locator('[name=kg]').fill('50')
    click(page,'保存并计入训练')
    expect(page.locator('.clip-linked')).to_have_count(2)
    assert (log()['sets'],log()['total'])==(4,37)
    assert len({row['videoClipID'] for row in log()['entries'] if 'videoClipID' in row})==2
    page.locator('#workout-clip strong').filter(has_text='俯卧撑').locator('..').get_by_role('button',name='删除',exact=True).click()
    click(page,'删除录像')
    expect(page.locator('#workout-clip strong')).to_have_count(1)
    page.reload()
    expect(page.locator('.clip-linked')).to_contain_text('杠铃卧推 5 次')
    assert (log()['sets'],log()['total'])==(4,37)
    assert not errors,errors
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
    print('PASS mixed workouts, video verification, replacement, conflicts, new sets and video deletion')
