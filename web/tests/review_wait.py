"""Time the Android bundle on a desktop browser, with no uploaded clips.

Run after prepare_assets.py. Optionally supply a trusted earlier APK's extracted
assets directory to alternate versions. These are not phone or camera timings.
"""
import argparse
from contextlib import ExitStack, contextmanager
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from statistics import median
from threading import Thread

from playwright.sync_api import sync_playwright
from android_replay import Files, ROOT, review


@contextmanager
def serve(path):
    assert (path / 'index.html').is_file()
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(Files, directory=str(path))) as srv:
        Thread(target=srv.serve_forever, daemon=True).start()
        try:
            yield f'http://127.0.0.1:{srv.server_port}/'
        finally:
            srv.shutdown()


# Observe the same UI transitions on both versions. Exclude time spent
# inspecting the selected lifter, including Playwright's own click delay.
PROBE = """() => {
  const t=window.waitProbe={};
  document.addEventListener('click',e=>{
    if(e.target.id==='count-start')t.start=performance.now();
    if(e.target.id==='count-confirm')t.confirm=performance.now();
  },true);
  const watcher=new MutationObserver(()=>{
    const host=document.querySelector('.clip-count');
    if(!host)return;
    if(host.dataset.state==='pick' && host.querySelector('#count-confirm'))t.pick??=performance.now();
    if(host.dataset.state==='done' && host.querySelector('#count-save'))t.report??=performance.now();
    if(host.classList.contains('cue-ready')){
      t.ready=performance.now();
      watcher.disconnect();
    }
  });
  watcher.observe(document.body,{attributes:true,subtree:true,childList:true});
}"""


def measure(browser, origin):
    page = browser.new_page(viewport={'width':402,'height':874}, is_mobile=True,
                            user_agent='Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile')
    try:
        page.goto(origin)
        page.evaluate(PROBE)
        review(page, 'sample', 66, (4.7, 7.7, 10.7))
        t = page.evaluate('waitProbe')
        assert t['start'] <= t['pick'] <= t['confirm'] <= t['report'] <= t['ready']
        return (round(t['pick']-t['start']), round(t['report']-t['confirm']), round(t['ready']-t['report']))
    finally:
        page.close()


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--baseline',type=Path)
    parser.add_argument('--runs',type=int,default=4)
    args=parser.parse_args()
    if args.runs<1:
        parser.error('Specify a positive number of runs.')
    with ExitStack() as stack:
        origins={'current':stack.enter_context(serve(ROOT/'android/app/build/generated/fitness'))}
        if args.baseline:
            origins['baseline']=stack.enter_context(serve(args.baseline))
        results={key:[] for key in origins}
        with sync_playwright() as pw:
            browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                                       args=['--enable-unsafe-swiftshader'])
            for i in range(args.runs):
                for key in (reversed(origins) if i%2==0 else origins):
                    values=measure(browser,origins[key])
                    results[key].append(values)
                    print('TIMING',key,i+1,*values,flush=True)
            browser.close()
        for key,rows in results.items():
            print('MEDIAN_MS',key,'start_to_picker confirm_to_report report_to_frame',
                  *(median(col) for col in zip(*rows)))
