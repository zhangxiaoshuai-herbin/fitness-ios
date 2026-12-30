"""Switch stations in a single open preview. No guide choice or point selection."""
from rack_capture import (ROOT, StaticFiles, ThreadingHTTPServer, Thread, partial,
                          sync_playwright, expect, os, Path)
from equipment_rails import SCENES

CAMERA = """scenes=>{
  const c=document.createElement('canvas'),g=c.getContext('2d');
  c.width=960;c.height=720;
  let tick=0;
  window.scene='rackSide';
  window.opens=0;
  function paint(){
    g.setTransform(2.4,0,0,2.4,0,0);
    g.fillStyle='#292927';g.fillRect(0,0,400,300);
    g.lineWidth=6;g.strokeStyle='#dbdcda';g.fillStyle='#dbdcda';
    for(const name of scene.split('+')){
      for(const path of scenes[name]||[])g.stroke(new Path2D(path));
    }
    g.fillRect(20+(tick++%12)*3,278,10,10);
  }
  navigator.mediaDevices.getUserMedia=async()=>{
    opens++;paint();
    const timer=setInterval(paint,65),stream=c.captureStream(15);
    const track=stream.getVideoTracks()[0],stop=track.stop.bind(track);
    track.stop=()=>{clearInterval(timer);stop()};
    return stream;
  };
}"""


def check(browser, origin):
    p=browser.new_page(viewport={'width':402,'height':874},is_mobile=True,has_touch=True)
    errors=[]
    p.on('pageerror',lambda e:errors.append(str(e)))
    q=p.locator
    p.goto(origin+'#camera')
    p.evaluate(CAMERA,SCENES)
    q('#camera-start').click()
    guide=q('#camera-viewport')
    record=q('#camera-record')
    status=q('#camera-status')
    def see(name):
        expect(guide).to_have_attribute('data-guide',name,timeout=9000)
        expect(record).to_be_enabled(timeout=9000)
        expect(status).not_to_contain_text('已沿用')
        expect(q('#camera-equipment')).to_have_value('auto')
        expect(q('#camera-confirm,#point-layer')).to_have_count(0)
        assert p.evaluate("opens===1 && document.querySelector('#live').srcObject.active")
        print('PASS',name,flush=True)

    see('rackSide')
    record.click()
    q('#camera-stop').wait_for()
    p.wait_for_timeout(1100)
    q('#camera-stop').click()
    expect(status).to_contain_text('已沿用')
    expect(record).to_be_enabled()
    p.evaluate("window.scene='rackSide+bench'")
    expect(record).to_be_disabled()
    expect(status).to_contain_text('多种')
    for name in ['bench','pulldown','legpress','mat','rack','rackSide']:
        p.evaluate('s=>window.scene=s',name)
        expect(record).to_be_disabled()
        see(name)
    assert not errors,errors
    p.close()

    p=browser.new_page(viewport={'width':402,'height':874},is_mobile=True,has_touch=True)
    p.on('pageerror',lambda e:errors.append(str(e)))
    q=p.locator
    p.goto(origin)
    p.evaluate("FitnessWorkout.start('自由训练','杠铃背蹲')")
    q('#workout-camera').click()
    p.evaluate(CAMERA,SCENES)
    q('#camera-start').click()
    expect(q('#camera-record')).to_be_enabled(timeout=9000)
    p.evaluate("window.scene='bench'")
    expect(q('#camera-status')).to_contain_text('更像平板训练凳')
    expect(q('#camera-record')).to_be_disabled()
    p.wait_for_timeout(1400)
    expect(q('#camera-equipment')).to_have_value('rackSide')
    expect(q('#camera-record')).to_be_disabled()
    p.evaluate("window.scene='rackSide'")
    expect(q('#camera-record')).to_be_enabled(timeout=9000)
    assert p.evaluate("opens===1")
    assert not errors,errors
    p.close()
    print('PASS barbell squat stays on rack guide and recovers',flush=True)


if __name__=='__main__':
    root=Path(os.environ.get('FITNESS_DIST',ROOT/'web/dist'))
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                b=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                check(b,f'http://127.0.0.1:{server.server_port}/')
                b.close()
        finally:
            server.shutdown()
