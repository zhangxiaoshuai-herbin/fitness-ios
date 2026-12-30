"""Use the same live simulated camera as the Android instrumentation test."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles

ROOT = Path(__file__).resolve().parents[2]
ASSET = ROOT / 'android/app/src/androidTest/assets/rack-camera.js'


def check_tower(browser, origin):
    p = browser.new_page(viewport={'width':402,'height':874},is_mobile=True,
                         device_scale_factor=1,has_touch=True)
    p.set_default_timeout(10000)
    p.goto(origin+"#camera")
    q = p.locator
    expect(q('#camera-equipment')).to_have_value('auto')
    p.evaluate(ASSET.read_text(encoding='utf8'))
    p.evaluate("window.towerSide='right'")
    q('#camera-start').click()
    view=q('#camera-viewport')
    record=q('#camera-record')
    expect(record).to_be_enabled(timeout=10000)
    expect(view).to_have_attribute('data-guide','pulldown')
    expect(view).to_have_attribute('data-reverse','true')
    expect(q('.angle-tag')).to_contain_text('配重塔在右')
    expect(q('.machine-outline svg > g')).to_have_attribute('transform','translate(400 0) scale(-1 1)')
    expect(q('#camera-confirm,#point-layer,.ref-marker')).to_have_count(0)
    expect(q('#camera-equipment')).to_have_value('auto')
    if folder:=os.getenv('FITNESS_CAMERA_SCREENSHOTS'):
        p.screenshot(path=str(Path(folder)/'opposite.png'))
    record.click()
    expect(q('#camera-stop')).to_be_visible()
    p.wait_for_timeout(1300)
    q('#camera-stop').click()
    expect(record).to_be_enabled(timeout=9000)
    expect(q('#camera-status')).to_contain_text('沿用')
    expect(view).to_have_attribute('data-reverse','true')
    p.evaluate("window.towerSide='left'")
    expect(view).to_have_attribute('data-reverse','false')
    expect(record).to_be_disabled()
    expect(q('.angle-tag')).to_contain_text('配重塔在左')
    expect(q('.machine-outline svg > g[transform]')).to_have_count(0)
    expect(record).to_be_enabled(timeout=10000)
    expect(q('#camera-status')).not_to_contain_text('沿用')
    q('#camera-equipment').select_option('pulldown')
    p.evaluate("window.towerSide='right'")
    expect(view).to_have_attribute('data-reverse','true')
    expect(record).to_be_enabled(timeout=10000)
    expect(q('#camera-equipment')).to_have_value('pulldown')
    p.close()
    print('PASS tower on right, repeat, change sides, preset',flush=True)


def check_auto(browser, origin):
    # Start outside a plan and leave the menu alone throughout detection.
    p = browser.new_page(viewport={'width':402,'height':874}, is_mobile=True,
                         device_scale_factor=2, has_touch=True)
    p.goto(origin + "#camera")
    q = p.locator
    expect(q('#camera-equipment')).to_have_value('auto')
    # Offset only the physical rack in the simulated camera, never the on-screen guide.
    camera = ASSET.read_text(encoding='utf8').replace(
        'function paint(){', 'function paint(){g.setTransform(2,0,0,2,window.rackShift||0,0);')
    assert 'window.rackShift' in camera
    p.evaluate(camera)
    p.evaluate("rackMode='ready'")
    q('#camera-start').click()
    expect(q('#camera-record')).to_be_enabled(timeout=10000)
    expect(q('#camera-viewport')).to_have_attribute('data-guide','rackSide')
    expect(q('#camera-equipment')).to_have_value('auto')
    expect(q('#camera-confirm,#point-layer')).to_have_count(0)
    q('#camera-record').click()
    expect(q('#camera-stop')).to_be_visible()
    p.wait_for_timeout(1500)
    p.evaluate("""() => {
        const record = document.querySelector('#camera-record');
        window.resumeDelay = null;
        const observer = new MutationObserver(() => {
            if (record.disabled || record.hidden) return;
            window.resumeDelay = performance.now() - start;
            observer.disconnect();
        });
        observer.observe(record, {attributes:true});
        const start = performance.now();
        document.querySelector('#camera-stop').click();
    }""")
    expect(q('#camera-record')).to_be_enabled(timeout=8000)
    p.wait_for_function('window.resumeDelay!==null')
    print('AUTO second set ready in ms',p.evaluate('resumeDelay'),flush=True)
    if folder:=os.getenv('FITNESS_CAMERA_SCREENSHOTS'):
        p.evaluate("document.querySelector('#camera-viewport').scrollIntoView({block:'center'})")
        p.wait_for_timeout(350)
        p.screenshot(path=str(Path(folder)/'auto-camera.png'))
    # The phone moves during the next set. The new frame must block a third
    # take even if the previous calibration is still within its time limit.
    q('#camera-record').click()
    expect(q('#camera-stop')).to_be_visible()
    p.evaluate("window.rackShift=96")
    p.wait_for_timeout(1200)
    q('#camera-stop').click()
    expect(q('#camera-status')).to_contain_text('实物偏右')
    expect(q('#camera-record')).to_be_disabled()
    p.evaluate("window.rackShift=0")
    expect(q('#camera-record')).to_be_enabled(timeout=10000)
    expect(q('#camera-equipment')).to_have_value('auto')
    expect(q('#camera-confirm,#point-layer')).to_have_count(0)
    q('#camera-equipment').select_option('bench')
    expect(q('#camera-record')).to_be_disabled()
    expect(q('#camera-status')).to_contain_text('更像深蹲架')
    q('#camera-equipment').select_option('auto')
    expect(q('#camera-record')).to_be_enabled(timeout=10000)
    p.close()
    print('PASS automatic detection, repeat set, tripod movement, wrong guide and recovery',flush=True)


def check(browser, origin, width):
    p = browser.new_page(viewport={'width': width, 'height': 874}, is_mobile=True,
                         device_scale_factor=1.75, has_touch=True)
    errors = []
    p.on("pageerror", lambda error: errors.append(str(error)))
    p.set_default_timeout(12000)
    p.goto(origin)
    p.evaluate("FitnessWorkout.start('自由训练','杠铃背蹲')")
    q = p.locator
    q('#workout-camera').click()
    expect(q('#camera-equipment')).to_have_value('rackSide')
    p.evaluate(ASSET.read_text(encoding='utf8'))
    q('#camera-start').click()
    p.wait_for_function("document.querySelector('#live').readyState>=2 && !document.querySelector('#live').paused")
    p.evaluate("document.querySelector('#camera-viewport').scrollIntoView({block:'start'})")
    expect(q('.ref-marker,#camera-undo,#camera-reset,#point-layer')).to_have_count(0)
    expect(q('#camera-status')).to_contain_text('右立柱没对上')
    p.wait_for_timeout(1550)
    print(width, p.evaluate('rackState()'), flush=True)
    expect(q('#camera-record')).to_be_disabled()
    expect(q('[data-rail="1"].miss')).to_have_count(1)
    p.evaluate("rackMode='ready'")
    expect(q('#camera-record')).to_be_enabled()
    expect(q('.machine-outline .miss')).to_have_count(0)
    assert q('#capture-progress').evaluate('v=>v.value') == 1
    p.evaluate("rackMode='covered'")
    expect(q('#camera-record')).to_be_disabled()
    expect(q('.ref-marker.marked')).to_have_count(0)
    p.evaluate("rackMode='ready'")
    expect(q('#camera-record')).to_be_enabled(timeout=10000)
    q('#camera-record').click()
    expect(q('#camera-stop')).to_be_visible()
    p.wait_for_timeout(1200)
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    expect(q('#camera-record')).to_be_enabled()
    expect(q('#camera-record')).to_have_text('录下一组')
    if folder:=os.getenv('FITNESS_CAMERA_SCREENSHOTS'):
        q('.camera-grid').first.screenshot(path=str(Path(folder)/f'auto-{width}.png'))
    q('#camera-record').click()
    expect(q('#camera-stop')).to_be_visible()
    p.wait_for_timeout(1000)
    p.evaluate("rackMode='covered'")
    p.wait_for_timeout(350)
    q('#camera-stop').click()
    expect(q('#camera-record')).to_be_disabled()
    expect(q('#camera-status')).to_contain_text('右立柱没对上')
    expect(q('#camera-saved')).to_contain_text('本次已存 2 段')
    p.evaluate("rackMode='ready'")
    expect(q('#camera-record')).to_be_enabled()
    assert not errors, errors
    p.close()
    print('PASS', width, 'blocked, auto-aligned, two sets, rechecked after obstruction', flush=True)


if __name__ == '__main__':
    handler = partial(StaticFiles, directory=str(ROOT / "web/dist"))
    with ThreadingHTTPServer(('127.0.0.1', 0), handler) as srv:
        Thread(target=srv.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                b = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                check_tower(b, f'http://127.0.0.1:{srv.server_port}/')
                check_auto(b, f'http://127.0.0.1:{srv.server_port}/')
                for w in [412, 320, 402]:
                    check(b, f'http://127.0.0.1:{srv.server_port}/', w)
                b.close()
        finally:
            srv.shutdown()
