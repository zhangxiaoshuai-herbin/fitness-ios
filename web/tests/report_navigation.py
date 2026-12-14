"""Run with Python Playwright and Chromium (or PLAYWRIGHT_CHROMIUM_EXECUTABLE)."""
import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright


class StaticFiles(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def check(browser, origin):
    context = browser.new_context(viewport={"width": 402, "height": 874})
    page = context.new_page()
    page.goto(origin + "#profile")
    page.evaluate("""() => {
        const logs = [
            {id:'leg-day',name:'周三练腿'}, {id:'back-day',name:'周一练背'}, {name:'旧版训练'}
        ].map(item => ({...item,date:'2026-11-20',sets:1,total:8,exercise:'徒手深蹲',
            entries:[{name:'徒手深蹲',unit:'次',sets:1,amount:8}]}));
        localStorage.setItem('fitness-calendar-demo-v1',JSON.stringify({logs}));
    }""")
    page.reload()

    def open_report(name):
        page.locator('button[data-action=report]').filter(has_text=name).click()
        expect(page.get_by_role('heading', name=name, exact=True)).to_be_visible()

    open_report('周一练背')
    back_report = page.url
    page.get_by_role('link', name='返回我的').click()
    open_report('周三练腿')
    assert page.url != back_report
    page.go_back()
    page.go_back()
    expect(page.get_by_role('heading', name='周一练背')).to_be_visible()
    page.reload()
    expect(page.get_by_role('heading', name='周一练背')).to_be_visible()
    page.go_forward()
    page.go_forward()
    expect(page.get_by_role('heading', name='周三练腿')).to_be_visible()

    other = context.new_page()
    other.goto(back_report)
    expect(other.get_by_role('heading', name='周一练背')).to_be_visible()
    page.evaluate("""() => {
        const state=JSON.parse(localStorage.getItem('fitness-calendar-demo-v1'));
        state.logs=state.logs.filter(item=>item.id!=='back-day');
        localStorage.setItem('fitness-calendar-demo-v1',JSON.stringify(state));
    }""")
    expect(other.get_by_role('heading', name='本机找不到这次训练')).to_be_visible()
    expect(other.get_by_role('heading', name='周三练腿')).to_have_count(0)
    other.reload()
    expect(other.get_by_role('link',name='查看训练记录')).to_be_visible()
    page.goto(origin + '#profile')
    open_report('旧版训练')
    page.reload()
    expect(page.get_by_role('heading',name='旧版训练')).to_be_visible()
    expect(page.get_by_role('link',name='返回我的')).to_be_visible()
    context.close()


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as p:
                browser=p.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                check(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
    print('PASS exact report across history, refresh, tabs, deletion, and legacy records')
