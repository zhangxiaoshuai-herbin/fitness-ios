"""Simulate a seated machine in a fixed camera, then move the tripod."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import expect, sync_playwright
from rack_capture import StaticFiles, ROOT

# Independent scene in 4:3. Do not read the guide SVG or fake alignment signals.
CAMERA = """() => {
  const canvas=document.createElement('canvas');
  canvas.width=800;canvas.height=600;
  const g=canvas.getContext('2d');
  g.scale(2,2);
  const rect=(x,y,w,h,fill)=>{g.fillStyle=fill;g.fillRect(x,y,w,h)};
  let frame=0;
  window.offset=0;
  function paint(){
    const wall=g.createLinearGradient(0,0,380,210);
    wall.addColorStop(0,'#454843');wall.addColorStop(.42,'#77796f');wall.addColorStop(1,'#393f3e');
    rect(0,0,400,300,wall);
    rect(0,217,400,83,'#2b302e');rect(0,213,400,5,'#151919');
    g.save();
    g.translate(window.offset,0);
    rect(85,54,11,194,'#141a18');rect(86,54,1,194,'#a2adac');
    rect(86,54,190,10,'#161816');rect(86,55,189,1,'#b1b5aa');
    rect(136,64,10,183,'#181d1c');rect(74,245,210,10,'#131a15');
    rect(222,184,65,10,'#101312');rect(246,194,12,50,'#161919');
    rect(102,142,27,94,'#323838');rect(116,63,1,79,'#181C1A');
    g.restore();
    rect(12+(frame++%24)*4,273,12,10,'#fdf7d7');
  }
  navigator.mediaDevices.getUserMedia=async()=>{
    paint();
    const timer=setInterval(paint,65),stream=canvas.captureStream(15);
    const track=stream.getVideoTracks()[0],stop=track.stop.bind(track);
    track.stop=()=>{clearInterval(timer);stop();};
    return stream;
  };
}"""


def check(browser, origin, mode):
    page=browser.new_page(viewport=dict(width=402,height=874),is_mobile=True,has_touch=True)
    page.goto(origin+('#camera' if mode=='auto' else '#today'))
    q=page.locator
    if mode!='auto':
        page.evaluate("FitnessWorkout.start('自由训练','高位下拉')")
        q('#workout-camera').click()
    expect(q('#camera-equipment')).to_have_value(mode)
    page.evaluate(CAMERA)
    q('#camera-start').click()
    record=q('#camera-record')
    expect(record).to_be_enabled(timeout=12000)
    expect(q('#camera-status')).to_contain_text('高位下拉机已对齐')
    expect(q('#camera-confirm,#point-layer,.ref-marker')).to_have_count(0)
    for _ in range(2):
        record.click()
        expect(q('#camera-stop')).to_be_visible()
        page.wait_for_timeout(1200)
        q('#camera-stop').click()
        expect(record).to_be_enabled(timeout=3000)
    page.evaluate("window.offset=30")
    expect(record).to_be_disabled()
    expect(q('#camera-status')).to_contain_text('偏右')
    page.evaluate("window.offset=0")
    expect(record).to_be_enabled()
    print('PASS',mode,'two sets, camera motion and automatic reacquisition',flush=True)
    page.close()


if __name__=='__main__':
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(ROOT/'web/dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                for mode in ['auto','pulldown']:
                    check(browser,f'http://127.0.0.1:{server.server_port}/',mode)
                browser.close()
        finally:
            server.shutdown()
