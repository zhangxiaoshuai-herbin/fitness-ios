"""Check an older Android WebM in the actual trial APK assets using desktop Chromium.

Run from the repository root with python web/tests/legacy_webm.py <verified-apk>.
This is a re-analysis, not an import of the old date, old workout or user profile.
"""
import argparse
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
import os
from pathlib import Path
import tempfile
from threading import Thread
import zipfile

from playwright.sync_api import expect, sync_playwright

parser=argparse.ArgumentParser()
parser.add_argument('apk',type=Path)
parser.add_argument('--screens',type=Path)
args=parser.parse_args()
if args.screens:
    args.screens.mkdir(exist_ok=True,parents=True)

def preview(page,stage):
    if args.screens:
        page.screenshot(path=str(args.screens/(stage+'.png')))

with tempfile.TemporaryDirectory() as tmp:
    with zipfile.ZipFile(args.apk) as apk:
        for k in apk.namelist():
            if k.startswith('assets/'):
                assert (Path(tmp)/k).resolve().is_relative_to(tmp)
                apk.extract(k,tmp)
    with ThreadingHTTPServer(('127.0.0.1',0),partial(SimpleHTTPRequestHandler,directory=str(Path(tmp)/'assets'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                origin=f'http://127.0.0.1:{server.server_port}/'
                b=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),args=['--enable-unsafe-swiftshader'])
                p=b.new_page(viewport={'width':402,'height':874},is_mobile=True)
                p.set_default_timeout(12000)
                errors=[]
                p.on("pageerror",lambda e:errors.append(str(e)))
                p.on("request",lambda r:errors.append(r.method) if r.method!='GET' or not r.url.startswith((origin,'blob:','data:')) else None)
                def click(t):p.get_by_role("button",name=t,exact=True).click()
                q=p.locator
                p.goto(origin+'#today')
                q('[data-action=workout]').first.click()
                q('[name=exercise]').select_option("徒手深蹲")
                with p.expect_file_chooser() as e:click("从相册导入")
                old=Path('Tests/Fixtures/squat-recorded.webm')
                e.value.set_files(old.resolve())
                click('保存到本次训练')
                click('仅用录像完成')
                click('分析动作')
                q('#count-confirm').wait_for(timeout=45000)
                q('#count-confirm').click()
                p.wait_for_function("['idle','done'].includes(document.querySelector('.clip-count').dataset.state)",timeout=70000)
                print(q('.clip-count').inner_text(),errors)
                expect(q('.cue-transport')).to_be_visible(timeout=10000)
                p.wait_for_function("((v)=>v.readyState>=2 && !v.seeking && v.currentTime>0 && v.paused)(document.querySelector('dialog video'))")
                p.wait_for_timeout(250)
                preview(p,'legacy-review')
                expect(q('#count-apply')).to_have_text('采用 3 次')
                q('#count-apply').click()
                click('保存并计入训练')
                expect(q('.motion-summary')).to_be_visible()
                p.reload()
                expect(q('.motion-summary')).to_be_visible()
                q('.motion-summary').scroll_into_view_if_needed()
                preview(p,'legacy-rebuilt')
                assert p.evaluate("data.logs[0].total===3 && data.logs[0].entries[0].motionReview.cycles.length===3")
                assert not errors,errors
                print('PASS offline WebM reanalysis, opt-in save and reload')
                assert p.evaluate('data.logs.length===1 && data.logs[0].sets===1')
                b.close()
        finally:server.shutdown()
