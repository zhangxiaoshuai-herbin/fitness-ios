"""Replay slow first-lock observations with the actual local camera and model.

Delays run either inside the measured job or after it completes. No landmark,
outfit, inference duration or identity decision is replaced by the test.
"""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from training_photo import CAPTURE, Files, ROOT, expect, model_files, sync_playwright

# Initial turnaround in Android trial 143 (run 52963996640, capture).
LATENCIES = [867, 936, 962, 723, 970, 934, 766, 974, 795, 946]
TRACE = """
window.samples=[];
const NativeWorker=window.Worker;
window.Worker=class extends NativeWorker {
  constructor(script,...args){
    super(script,...args);
    if(!String(script).includes('photo-worker'))return;
    const send=this.postMessage.bind(this);
    let t;
    this.postMessage=(d,...a)=>{if(d.check)t=performance.now();send(d,...a)};
    this.addEventListener('message',({data:d})=>{
      if(!('count' in d))return;
      const result=[Math.round(performance.now()-t),d.count,!!d.match,Math.round(d.inferenceMs||0)];
      setTimeout(()=>samples.push([...result, document.getElementById('training-photo').dataset.matched]),0);
    });
  }
};
"""


def review(page, errors):
    q=page.locator
    expect(q('#training-photo')).to_have_attribute('data-matched','yes')
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    page.wait_for_timeout(1350)
    page.evaluate('movie.play()')
    page.wait_for_function('movie.ended',timeout=20000)
    page.wait_for_timeout(620)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    q('#camera-back').click()
    expect(q('#workout-video-only')).to_have_text('完成训练并分析')
    verified=page.evaluate('FitnessCamera.videoFor(FitnessWorkout.id())?.verified===true')
    print('Verified opening',verified,flush=True)
    q('#workout-video-only').click()
    page.wait_for_function("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)",timeout=35000)
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
    if verified:
        expect(q('#count-confirm')).to_have_count(0)
    else:
        expect(q('.count-note')).to_contain_text('已按开录位置预选')
        q('#count-confirm').click()
    expect(q('#count-save')).to_have_text('保存这组 · 3 次',timeout=65000)
    expect(q('.coach-tip')).to_contain_text('下一组')
    q('#count-save').click()
    expect(q('.motion-summary')).to_be_visible()
    page.reload()
    expect(q('.motion-summary')).to_be_visible()
    assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].total')==3
    assert not errors,errors
    print('PASS delayed lock -> capture -> 3 reps and saved report after reload')


def run(browser, origin, root, mode):
    page = browser.new_page(viewport={"width":402,"height":874}, is_mobile=True)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.add_init_script(TRACE)
    src = (root/'photo-worker.js').read_text(encoding='utf8')
    start = 'const landmarks=reflected'
    end = 'const inferenceMs=' if mode != 'queue' else 'self.postMessage({match: match==null'
    assert src.count(start) == src.count(end) == 1
    replay = mode in ('trace','report')
    latency = LATENCIES if replay else [919,794,735] if mode=='sparse' else [935]
    pause = f"""
    if(!data.coach){{
      const times={latency};
      const delay=times[(self.n=(self.n||0)+1)-1]??times.at(-1);
      await new Promise(done=>setTimeout(done, Math.max(0,delay-performance.now()+beginTest)));
    }}
    """
    src = src.replace(start,'const beginTest=performance.now();'+start).replace(end,pause+end)
    page.route("**/photo-worker.js",lambda route:route.fulfill(content_type='application/javascript',body=src))
    page.goto(origin+'#train')
    # Vary a small part of the scene to avoid relying on exact duplicate images.
    camera = CAPTURE.replace("setInterval(()=>ctx.drawImage(picture,0,0),60);","""
      let n=0;
      setInterval(()=>{
        ctx.drawImage(picture,0,0);
        ctx.fillStyle='rgba(128,128,128,'+(++n%4)*.006+')';ctx.fillRect(250,190,180,110);
        if(window.block){ctx.fillStyle='#ff0000';ctx.fillRect(245,80,180,250);}
      },60);
    """)
    if mode=='report':
        # Keep the same first image until the recorder is actually running.
        camera = camera.replace("const next=await createImageBitmap(video);",
                                "window.movie=video;const next=video;")
    page.evaluate(camera)
    q=page.locator
    page.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
    q('#workout-camera').click()
    q('#camera-start').click()
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-mode','confirm', timeout=30000)
    expect(q('.photo-solo')).to_be_visible()
    if mode=='sparse':
        # Model the first three turnaround times of run 52969927146. Limit
        # displayed-frame advances only in the first measurement. Its cadence
        # was not recorded on Android, so this is a controlled hypothesis.
        page.evaluate("""()=>{
          const video=document.querySelector('#live');
          const real=video.getVideoPlaybackQuality.bind(video), q=real();
          const at=performance.now(), base=q.totalVideoFrames-q.droppedVideoFrames;
          video.getVideoPlaybackQuality=()=>{
            const elapsed=performance.now()-at;
            if(elapsed>=1000)return real();
            return {totalVideoFrames:base+[215,485,770].filter(t=>elapsed>=t).length,
              droppedVideoFrames:0};
          };
          document.querySelector('#photo-action').click();
        }""")
    else:
        q('#photo-action').click()
    if mode == 'blocked':
        # A short intrusion between the model inputs, gone before either reply.
        page.evaluate("setTimeout(()=>window.block=true,320);setTimeout(()=>window.block=false,660)")
    page.wait_for_function("n=>samples.length>=n",arg=len(latency) if replay else 3,timeout=24000)
    events = page.evaluate('samples')
    print(mode,events,flush=True)
    assert not errors,errors
    assert all(e[1:3]==[1,True] for e in events),events
    assert events[0][-1]!='yes' and q('#camera-stop').is_hidden()
    if mode=='sparse':
        assert [e[-1] for e in events[:3]]==['no','no','yes'],events
    elif replay:
        assert events[1][0]>=900 and any(e[-1]=='yes' for e in events[:3]),events
        if mode=='report':
            review(page, errors)
    else:
        assert all(e[-1]!='yes' for e in events),events
    page.close()


if __name__=="__main__":
    Files.models = model_files()
    root=Path(os.getenv("FITNESS_DIST",ROOT/"dist"))
    with ThreadingHTTPServer(("127.0.0.1",0),partial(Files,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required'])
                for case in os.getenv("CASES","trace queue blocked sparse").split():
                    run(browser,f'http://127.0.0.1:{server.server_port}/',root,case)
                browser.close()
        finally:
            server.shutdown()
