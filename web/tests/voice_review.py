"""Real recording and count, with one simulated coaching diagnosis at the worker boundary."""
from live_set import (start_locked, Files, model_files, ROOT, ThreadingHTTPServer,
                      partial, Thread, sync_playwright, expect, os, DRAFT)


def run(browser,origin):
    page,errors=start_locked(browser,origin)
    q=page.locator
    worker=(ROOT/'dist/review-worker.js').read_text(encoding='utf8')
    send='self.postMessage(await analyze(data));'
    assert worker.count(send)==1
    worker=worker.replace(send,"""
      const result=await analyze(data);
      if(data.type==='finish' && result.cycles?.length && !result.partial){
        const c=result.cycles[0];
        c.issue='hipsFirst';
        c.at=Math.floor((c.bottom+c.end)/2);
      }
      self.postMessage(result);
    """)
    page.route('**/review-worker.js*',lambda route:route.fulfill(content_type='application/javascript',body=worker))
    q('#camera-confirm').check()
    expect(q('#coach-mode')).to_have_value('off')
    q('#camera-record').click()
    q('#camera-analyze').wait_for()
    page.wait_for_timeout(1100)
    page.evaluate("fixture.play()")
    page.wait_for_function("fixture.ended",timeout=18000)
    q('#camera-analyze').click()
    expect(q('#count-save')).to_have_text('保存这组 · 3 次',timeout=70000)
    assert page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')
    q('#count-save').click()
    expect(q('dialog[open]')).to_have_count(0)
    entry=page.evaluate(DRAFT+".entries.find(e=>e.videoClipID)")
    assert entry["motionReview"]["cycles"][0]["issue"]=="hipsFirst",entry
    assert not page.evaluate("FitnessWorkout.reviewedSet(FitnessWorkout.id(),'徒手深蹲','other')")
    page.evaluate("fixture.currentTime=0")
    page.wait_for_timeout(1200)
    page.wait_for_function("['yes','check'].includes(document.querySelector('#training-photo').dataset.matched)")
    if q('#photo-verify').is_visible():
        q('#photo-verify').click()
    expect(q('#training-photo')).to_have_attribute('data-matched','yes')
    # Desktop runs of APK assets have the Android bridge but no OS audio endpoint.
    native=page.evaluate("!!window.trainingHeadset")
    if native:
        page.evaluate("""()=>{
          window.spoken=[];
          const channel=new MessageChannel();
          channel.port1.onmessage=e=>{
            spoken.push(e.data);
            if(e.data==='on')channel.port1.postMessage('ready');
          };
          window.dispatchEvent(new MessageEvent('message',{data:'training-headset',ports:[channel.port2]}));
        }""")
    q('#coach-mode').select_option('live')
    if native:
        page.wait_for_function("spoken.includes('preview')")
    q('#camera-record').click()
    expect(q('#coach-control small')).to_contain_text('上次臀部先抬了')
    if native:
        page.wait_for_function("spoken.includes('last_hipsFirst')")
        assert page.evaluate("spoken.filter(c=>c==='last_hipsFirst').length===1 && !spoken.includes('squat')")
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    assert page.evaluate(DRAFT+".entries.filter(e=>e.videoClipID).length")==1
    assert not errors,errors
    page.close()
    print('PASS 3 squats, adopted review, next take uses simulated saved issue without live cues')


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
