"""Use real media with scripted observations. Run on the web or extracted APK assets."""
import base64
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
import sys
from threading import Thread

from playwright.sync_api import sync_playwright, expect
from report_navigation import StaticFiles

root=Path(__file__).resolve().parents[2]
assets=Path(sys.argv[1]) if len(sys.argv)>1 else root/'web/dist'
sample=base64.b64encode((root/'Tests/Fixtures/squat-observed.mp4').read_bytes()).decode()
fixture=(root/'android/tests/focus-fixture.js').read_text(encoding='utf8')

def check(br,origin,width):
    p=br.new_page(viewport={'width':width,'height':854},is_mobile=True)
    p.set_default_timeout(8000)
    errors=[]
    p.on('pageerror',lambda error:errors.append(str(error)))
    q=p.locator
    def shot(selector,tag):
        q(selector).evaluate("e=>e.scrollIntoView({block:'center'})")
        p.wait_for_timeout(350)
        assert p.evaluate('document.documentElement.scrollWidth<=innerWidth'),tag
        if os.getenv('FOCUS_SCREEN_DIR'):
            p.screenshot(path=str(Path(os.environ['FOCUS_SCREEN_DIR'])/f'{tag}-{width}.png'))
    def jump(index,time):
        q('.focus-links button').nth(index).click()
        p.wait_for_function("""time=>{const v=document.querySelector('dialog video');
          return v && v.readyState>=2 && v.paused && !v.seeking && Math.abs(v.currentTime-time)<.025}""",arg=time)
    def close():
        p.evaluate("document.querySelector('dialog').close()")
        expect(q('dialog[open]')).to_have_count(0)
        expect(q('.focus-links')).to_be_visible()
    p.goto(origin)
    p.evaluate("s=>window.movie=new Blob([Uint8Array.from(atob(s),c=>c.charCodeAt(0))],{type:'video/mp4'})",sample)
    p.evaluate(fixture)
    expect(q('.focus-title')).to_contain_text('2 段有相同提示')
    expect(q('.focus-links button')).to_have_text(['第 1 段 · 第 1 次','第 3 段 · 第 2 次'])
    expect(q('.clip-detail').first.locator('.cue-jump')).to_have_count(0)
    original=p.evaluate('data.logs[0]')
    shot('.report-focus','focus')
    # On a busy WebView the seek can finish before a decoded frame is ready.
    # Delay only the ready signal, leave the actual player and the seek intact.
    if width==320:
        p.evaluate("""()=>{
          const proto=HTMLMediaElement.prototype;
          const native=Object.getOwnPropertyDescriptor(proto,'readyState');
          window.releaseFrame=()=>Object.defineProperty(proto,'readyState',native);
          Object.defineProperty(proto,'readyState',{...native,get(){
            const state=native.get.call(this);
            return this.matches('dialog video') ? Math.min(1,state) : state;
          }});
        }""")
        q('.focus-links button').first.click()
        p.wait_for_function("()=>document.querySelector('dialog video')?.currentTime===2.5")
        p.wait_for_timeout(2800)
        expect(q('dialog .cue-transport')).to_have_count(0)
        p.evaluate("""()=>{
          releaseFrame();document.querySelector('dialog video').dispatchEvent(new Event('canplay'));
        }""")
        expect(q('dialog .cue-transport')).to_have_count(1,timeout=2500)
        assert q('dialog video').evaluate('v=>v.readyState>=2 && !v.controls && v.paused && Math.abs(v.currentTime-2.5)<.025')
    else:
        jump(0,2.5)
    if width==402:
        # The first close event may run after the next clip has opened.
        # Force that ordering instead of relying on WebView scheduling.
        p.evaluate("""()=>{
          window.previousPlayer=dialog.querySelector('video');
          dialog.close();
          document.querySelectorAll('.focus-links button')[1].click();
        }""")
        p.wait_for_function("""()=>{
          const v=dialog.querySelector('video');
          return !previousPlayer.hasAttribute('src') && v!==previousPlayer && dialog.open &&
            v?.readyState>=2 && !v.seeking && v.paused && Math.abs(v.currentTime-5.5)<.025;
        }""")
    else:
        close()
        jump(1,5.5)
    expect(q('dialog .cue-transport')).to_have_count(1)
    assert q('dialog video').evaluate("v=>!v.controls")
    shot('dialog .move-note','replay')
    q('dialog .cue-transport button').click()
    p.wait_for_function("()=>{const v=document.querySelector('dialog video');return v.controls && v.currentTime>5.53}")
    q('dialog video').evaluate('v=>v.pause()')
    q('dialog .move-note button').click()
    expect(q('dialog textarea')).to_have_value('稳住躯干，脚踩住地面，让肩上的杠和臀部一起升起。')
    q('dialog .note-save').click()
    expect(q('dialog .move-note small')).to_contain_text('已保存')
    p.evaluate("window.lastPlayer=dialog.querySelector('video')")
    close()
    p.wait_for_function("!lastPlayer.hasAttribute('src')")
    assert p.evaluate('data.logs[0]')==original
    p.reload()
    jump(1,5.5)
    q('dialog [name=reps]').fill('4')
    p.get_by_role('button',name='更新已关联的一组').click()
    expect(q('.focus-links button')).to_have_text(['第 1 段 · 第 1 次'])
    expect(q('.focus-title small')).to_have_count(0)
    q('.clip-detail').first.get_by_role('button',name='删除',exact=True).click()
    p.get_by_role('button',name='删除录像',exact=True).click()
    expect(q('.clip-detail')).to_have_count(3)
    expect(q('.report-focus')).to_have_count(0)
    p.evaluate("FitnessWorkout.start('自由训练','杠铃背蹲')")
    expect(q('#workout-entry .move-note')).to_contain_text('肩上的杠')
    shot('#workout-entry .move-note','next')
    q('#workout-entry .move-note button').click()
    q('#workout-entry textarea').fill('练前 <b>试试</b>')
    q('#workout-entry .note-save').click()
    q('[name=exercise]').select_option('俯卧撑')
    expect(q('#workout-entry .move-note')).to_have_count(0)
    q('[name=exercise]').select_option('杠铃背蹲')
    p.reload()
    expect(q('#workout-entry .move-note p')).to_have_text('练前 <b>试试</b>')
    q('#workout-entry .move-note button').click()
    for text in ('移除提醒','确认移除'):
        p.get_by_role('button',name=text,exact=True).click()
    expect(q('#workout-entry .move-note')).to_have_count(0)
    assert not errors,errors
    p.close()
    print('PASS',width,'timed replay, edit counts, remove film, save/edit/remove reminder')

with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(assets))) as server:
    Thread(target=server.serve_forever,daemon=True).start()
    try:
        with sync_playwright() as pw:
            br=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
            for width in [402,320]:
                check(br,f'http://127.0.0.1:{server.server_port}/',width)
            br.close()
    finally:
        server.shutdown()
