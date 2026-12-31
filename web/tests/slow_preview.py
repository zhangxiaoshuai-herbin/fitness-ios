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


def run(browser, origin, root, mode):
    page = browser.new_page(viewport={"width":402,"height":874}, is_mobile=True)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.add_init_script(TRACE)
    src = (root/'photo-worker.js').read_text(encoding='utf8')
    start = 'const landmarks=reflected'
    end = 'const inferenceMs=' if mode != 'queue' else 'self.postMessage({match: match==null'
    assert src.count(start) == src.count(end) == 1
    latency = LATENCIES if mode == 'trace' else [935]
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
    # A small varying shade outside the body prevents relying on exact duplicates.
    camera = CAPTURE.replace("setInterval(()=>ctx.drawImage(picture,0,0),60);","""
      let n=0;
      setInterval(()=>{
        ctx.drawImage(picture,0,0);
        ctx.fillStyle='rgba(128,128,128,'+(++n%4)*.006+')';ctx.fillRect(250,190,180,110);
        if(window.block){ctx.fillStyle='#ff0000';ctx.fillRect(245,80,180,250);}
      },60);
    """)
    page.evaluate(camera)
    q=page.locator
    page.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
    q('#workout-camera').click()
    q('#camera-start').click()
    q('#photo-action').click()
    expect(q('#training-photo')).to_have_attribute('data-mode','confirm', timeout=30000)
    expect(q('.photo-solo')).to_be_visible()
    q('#photo-action').click()
    if mode == 'blocked':
        # A short intrusion between the model inputs, gone before either reply.
        page.evaluate("setTimeout(()=>window.block=true,320);setTimeout(()=>window.block=false,660)")
    page.wait_for_function("n=>samples.length>=n",arg=len(latency) if mode=='trace' else 3,timeout=24000)
    events = page.evaluate('samples')
    print(mode,events,flush=True)
    assert not errors,errors
    assert all(e[1:3]==[1,True] for e in events),events
    assert events[0][-1]!='yes' and q('#camera-stop').is_hidden()
    if mode=='trace':
        assert events[1][0]>=900 and any(e[-1]=='yes' for e in events[:3]),events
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
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                for case in os.getenv("CASES","trace queue blocked").split():
                    run(browser,f'http://127.0.0.1:{server.server_port}/',root,case)
                browser.close()
        finally:
            server.shutdown()
