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
                for w in [412, 320, 402]:
                    check(b, f'http://127.0.0.1:{srv.server_port}/', w)
                b.close()
        finally:
            srv.shutdown()
