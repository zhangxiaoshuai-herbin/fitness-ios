"""Inject full-frame detector misses in the test worker only. The crops,
body checks, counter and report run unmodified against the original pixels.
"""
from clip_count import Files, ROOT, check, model_files
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import sync_playwright
import os


def simulate(page, recovered):
    worker = (ROOT/'dist'/'review-worker.js').read_text(encoding='utf8')
    pick = 'follow=ReviewTracking.create(bodies,index,at);'
    examine = 'const region=follow.lane(bodies,time,w);'
    found = 'raw.poses.push(a.pose);'
    for anchor in (pick,examine,found):
        assert worker.count(anchor)==1, anchor
    worker = worker.replace(pick, pick+'self.right=bodies[index].x>w/2;')
    worker = worker.replace(examine, """
    if(time>=2.5 && time<3 && bodies.some(p=>p && (p.x>w/2)!==self.right)){
      for(let i=bodies.length-1;i>=0;i--){
        if(bodies[i] && (bodies[i].x>w/2)===self.right){
          bodies.splice(i,1);poses.splice(i,1);
        }
      }
    }
    """+examine)
    worker = worker.replace(found, found+"""
    if(raw.time>=2.5 && raw.time<3)
      console.info('recovered', Number(self.right), Number(a.body.x>raw.w/2), raw.time);
    """)
    page.route('**/review-worker.js',lambda route:route.fulfill(
        status=200,content_type='text/javascript',body=worker))
    page.on('console',lambda m:recovered.append(m.text.split()[1:]) if m.text.startswith('recovered ') else None)


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                recovered=[]
                check(browser,f'http://127.0.0.1:{server.server_port}/','squat-two-lanes','徒手深蹲',402,
                      setup=partial(simulate,recovered=recovered))
                browser.close()
                assert all(want==found for want,found,_ in recovered), recovered
                for side in ['0','1']:
                    times={time for want,_,time in recovered if want==side}
                    print('recovered',side,sorted(times))
                    assert len(times)>=2, recovered
        finally:
            server.shutdown()
