"""Real local camera pipeline, from training photo through MediaRecorder into report."""
from training_photo import Files, model_files, ROOT, MOVIES
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import sync_playwright, expect
import os


def start_locked(browser,origin,android_camera=None,*,rack=False,before_lock=False):
    options={"user_agent":"Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile"} if android_camera else {}
    page=browser.new_page(viewport={'width':402,'height':874}, is_mobile=True,**options)
    page.set_default_timeout(12000)
    q=page.locator
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.on("request",lambda r:errors.append(r.method) if r.method!='GET' or not r.url.startswith((origin,'blob:','data:')) else None)
    page.goto(origin+'#train')
    if android_camera:
        page.evaluate("""async()=>{
          window.movie=await (await fetch('/samples/squat-observed.mp4')).blob();
          FitnessWorkout.start('自由训练','徒手深蹲');
        }""")
        # Match startFrozenCamera on Android. Its framing log observes the mounted preview.
        q('#workout-camera').click()
        q('#camera-status').wait_for(state='attached')
        page.evaluate(android_camera.read_text(encoding="utf8"))
        # Passing the function itself to Playwright would start playback.
        page.wait_for_function("Boolean(window.performSet || window.testError)", timeout=45000)
        assert not page.evaluate('window.testError'), page.evaluate('window.testError')
        assert not page.evaluate('window.delivery || window.finishedSet || window.testError')
    else:
        page.evaluate("""async rack=>{
          const c=document.createElement('canvas');c.width=720;c.height=406;
          const ctx=c.getContext('2d',{alpha:false});
          const v=window.fixture=document.createElement('video');v.muted=true;v.playsInline=true;
          await new Promise((ok,no)=>{v.onloadeddata=ok;v.onerror=no;v.src='/samples/squat-observed.mp4';});
          function draw(){
            ctx.drawImage(v,0,0,c.width,c.height);
            if(window.away)ctx.fillRect(285,0,175,406);
          }
          setInterval(draw,1000/30);draw();
          navigator.mediaDevices.getUserMedia=async()=>c.captureStream(24);
          if(rack){
            // The public video does not match the guide. Isolate review and
            // accounting here; rack_capture.py exercises real alignment.
            const create=FitnessAlignment.create;
            FitnessAlignment.create=()=>({...create(),sampleMachine:()=>({
              ready:true,code:'ready',equipment:'rackSide',progress:1,message:'模拟测试取景'
            })});
          }
          FitnessWorkout.start('自由训练',rack?'杠铃背蹲':'徒手深蹲');
        }""", rack)
        q('#workout-camera').click()
    q('#camera-start').click()
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-mode','confirm',timeout=40000)
    if before_lock:
        return page, errors
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-matched','yes')
    return page, errors


def run(browser,origin):
    page,errors=start_locked(browser,origin)
    q=page.locator
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    page.wait_for_timeout(600)
    page.evaluate("fixture.play()")
    page.wait_for_function("fixture.ended",timeout=18000)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    q('#camera-back').click()
    expect(q('#workout-video-only')).to_have_text('完成训练并分析')
    expect(q('.workout-actions button:visible')).to_have_count(2)
    # A second clip must require manual choice. Removing that clip should
    # restore the direct path without a reload or losing the opening cue.
    with page.expect_file_chooser() as chooser:
        q('#import-clip').click()
    chooser.value.set_files(MOVIES/'squat-observed.mp4')
    page.get_by_role('button',name='保存到本次训练',exact=True).click()
    expect(q('#workout-video-only')).to_have_text('仅用录像完成')
    expect(q('#workout-clip strong')).to_have_count(2)
    q('#workout-clip').get_by_role('button',name='删除',exact=True).first.click()
    page.get_by_role('button',name='删除录像',exact=True).click()
    expect(q('#workout-clip strong')).to_have_count(1)
    expect(q('#workout-video-only')).to_have_text('完成训练并分析')
    q('#workout-video-only').click()
    q('.result-page').wait_for()
    page.wait_for_function("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)",timeout=35000)
    expect(q('#count-confirm')).to_have_count(0)
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
    page.wait_for_function("['idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=55000)
    print(q('.clip-count').inner_text())
    assert not errors,errors
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
    expect(q('#count-start')).to_have_text('重新选人')
    expect(q('#count-save')).to_have_text('保存这组 · 3 次',timeout=1500)
    expect(q('.clip-verification')).not_to_be_visible()
    expect(q('.coach-tip')).to_contain_text('下一组')
    expect(q('.cue-transport')).to_be_visible()
    assert q('dialog video').evaluate('v=>v.readyState>=2 && !v.controls && v.paused && !v.seeking && v.currentTime>0')
    q('#count-save').click()
    expect(q('.motion-summary')).to_be_visible()
    page.reload()
    expect(q('.motion-summary')).to_be_visible()
    expect(q('dialog[open]')).to_have_count(0)
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].total')==3
    print('PASS capture, verified direct analysis, report, explicit adoption and reload')


def unlocked(browser,origin,relock=False):
    page,errors=start_locked(browser,origin)
    q=page.locator
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    page.wait_for_timeout(1600)
    page.evaluate("fixture.play()")
    page.wait_for_function("fixture.ended",timeout=18000)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    q('#camera-back').click()
    expect(q('#workout-video-only')).to_have_text('完成训练并分析')
    assert page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
    q('#workout-unlock').click()
    assert not page.evaluate('TrainingPhoto.hasReference(FitnessWorkout.id())')
    if relock:
        page.evaluate("fixture.currentTime=0")
        q('#workout-camera').click()
        q('#camera-start').click()
        q('#photo-action').click()
        expect(q('#training-photo')).to_have_attribute('data-mode','confirm',timeout=40000)
        q('#photo-action').click()
        expect(q('#training-photo')).to_have_attribute('data-matched','yes')
        q('#camera-back').click()
        expect(q('#workout-unlock')).to_be_visible()
        assert page.evaluate('TrainingPhoto.hasReference(FitnessWorkout.id())')
        assert not page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
    q('#workout-video-only').click()
    page.wait_for_function("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)",timeout=35000)
    state=q('.clip-count').get_attribute('data-state')
    assert state=='pick',state
    expect(q('#count-confirm')).to_be_visible()
    expect(q('#count-save')).to_have_count(0)
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
    assert not errors,errors
    page.close()
    print('PASS unlock requires confirmation before counting, same outfit retaken:',relock)


def displaced(browser,origin):
    page,errors=start_locked(browser,origin)
    q=page.locator
    from recording_subject import ROWS
    page.evaluate('''()=>{
      const save=FitnessClips.save;
      // Move just the old opening box to the far side of the screen.
      FitnessClips.save=(blob,owner,label,ext,imported,hint)=>
        save(blob,owner,label,ext,imported,{...hint,subjectHint:{...hint.subjectHint,x:.01}});
    }''')
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    page.wait_for_timeout(2100)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    q('#camera-back').click()
    expect(q('#workout-video-only')).to_have_text('完成训练并分析')
    assert page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
    rows=page.evaluate(ROWS)
    assert 'verified' not in rows[0] and rows[0]['subjectHint']['x']==.01
    q('#workout-video-only').click()
    expect(q('#count-confirm')).to_be_disabled(timeout=28000)
    expect(q('.count-note')).to_contain_text('位置和开录时对不上')
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
    assert not errors,errors
    print('PASS displaced opening rejected, not selected, no stored proof or reps')


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                run(browser,f'http://127.0.0.1:{server.server_port}/')
                displaced(browser,f'http://127.0.0.1:{server.server_port}/')
                unlocked(browser,f'http://127.0.0.1:{server.server_port}/')
                unlocked(browser,f'http://127.0.0.1:{server.server_port}/',relock=True)
                browser.close()
        finally:
            server.shutdown()
