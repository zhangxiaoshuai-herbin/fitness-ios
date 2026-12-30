"""Exercise the camera recorder, bar confirmation, adoption and return to preview.
The public sample is not framed to the equipment template. Only the alignment
verdict is supplied here. rack_capture.py covers the separate framing gate.
"""
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
import os
from pathlib import Path
from playwright.sync_api import sync_playwright, expect
from training_photo import Files, ROOT, MOVIES


def run(browser, origin):
    p = browser.new_page(viewport={'width':402,'height':874},is_mobile=True)
    errors = []
    p.on("pageerror",lambda err:errors.append(str(err)))
    q = p.locator
    p.goto(origin+'#train')
    p.evaluate("""async()=>{
     const v=window.fixture=document.createElement('video');v.muted=true
     v.src=URL.createObjectURL(await(await fetch('/samples/bench-observed.mp4')).blob());await new Promise(ok=>v.onloadeddata=ok)
     const c=document.createElement('canvas');c.width=v.videoWidth;c.height=v.videoHeight
     const ctx=c.getContext('2d',{alpha:false});let frame=0
     function draw(){ctx.drawImage(v,0,0);ctx.fillStyle='#ff0';ctx.fillRect((frame++%30)*2,15,10,10)}
     draw();setInterval(draw,1000/30)
     navigator.mediaDevices.getUserMedia=async()=>c.captureStream(24)
     const create=FitnessAlignment.create;
     FitnessAlignment.create=()=>({...create(),sampleMachine:()=>({ready:true,code:'ready',equipment:'bench',progress:1,message:'测试'})})
     FitnessWorkout.start('自由训练','杠铃卧推')
    }""")
    q('#workout-camera').click()
    q('#camera-start').click()
    q('#camera-record').click(timeout=8000)
    q('#camera-analyze').wait_for(timeout=8000)
    p.wait_for_timeout(650)
    p.evaluate("fixture.play()")
    p.wait_for_function("fixture.ended",timeout=18000)
    q('#camera-analyze').click()
    q('#count-confirm').wait_for(timeout=20000)
    expect(q('#count-confirm')).to_have_text('是我的杠铃，开始分析')
    q('#count-confirm').click()
    expect(q('.clip-count')).to_have_attribute('data-state','done',timeout=30000)
    print(q('.clip-count').inner_text(), flush=True)
    expect(q('#count-apply')).to_have_text('采用 3 次')
    q('#count-apply').click()
    expect(q('[name=reps]')).to_have_value('3')
    q('dialog form:has([name=reps]) [type=submit]').click()
    expect(q('dialog[open]')).to_have_count(0)
    expect(q('#camera-record')).to_have_text('录下一组')
    q('#camera-back').click()
    expect(q('#recorded-summary')).to_contain_text('已记 1 组')
    q('.workout-actions button[type=submit].primary').click()
    expect(q('.motion-summary')).to_contain_text('推起约')
    assert not errors,errors
    p.close()
    print('PASS fixed-framing bench camera through saved report')


if __name__=='__main__':
    Files.models={'/samples/bench-observed.mp4':MOVIES/'bench-observed.mp4'}
    root=Path(os.getenv('FITNESS_DIST',ROOT/'dist'))
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                b=pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--autoplay-policy=no-user-gesture-required","--enable-unsafe-swiftshader"])
                run(b,f'http://127.0.0.1:{server.server_port}/')
                b.close()
        finally:
            server.shutdown()
