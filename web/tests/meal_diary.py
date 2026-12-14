"""Exercise the daily meal diary with two tabs in an isolated browser context."""
import os
from datetime import date, timedelta
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


def check(browser, origin):
    context = browser.new_context(viewport={"width": 402, "height": 874})
    page = context.new_page()
    page.goto(origin + "#meals")
    lunch = page.locator('[data-diary-slot="1"]')
    page.get_by_role("button", name="午餐", exact=True).click()
    page.get_by_role("button", name="北京", exact=True).click()
    page.get_by_role("button", name="找附近外卖", exact=True).click()
    page.get_by_role("button", name="关闭", exact=True).click()
    expect(lunch).to_contain_text('记录实际用餐')

    lunch.click()
    field = page.get_by_label('实际吃了什么')
    assert field.input_value()
    field.fill('牛肉面 <半份>')
    page.get_by_role('button',name='保存用餐记录').click()
    page.get_by_role('button',name='换一道').click()
    page.get_by_role('button',name='哈尔滨',exact=True).click()
    page.reload()
    expect(lunch).to_contain_text('牛肉面 <半份>')
    date_input = page.get_by_label('用餐记录日期')
    today = date.fromisoformat(date_input.input_value())
    yesterday = (today - timedelta(days=1)).isoformat()
    date_input.fill(yesterday)
    expect(lunch).to_contain_text('记录实际用餐')
    lunch.click()
    expect(field).to_have_value('')
    field.fill('番茄炒蛋')
    page.get_by_role('button',name='保存用餐记录').click()
    expect(lunch).to_contain_text('番茄炒蛋')
    date_input.fill(today.isoformat())
    lunch.click()
    other = context.new_page()
    other.goto(origin + '#meals')
    other.locator('[data-diary-slot="1"]').click()
    other.get_by_label('实际吃了什么').fill('牛肉面和青菜')
    other.get_by_role('button',name='保存用餐记录').click()
    field.fill('旧页面上的内容')
    page.get_by_role('button',name='保存用餐记录').click()
    expect(page.locator('dialog')).to_contain_text('这餐已在其他页面修改')
    page.get_by_role('button',name='关闭',exact=True).click()
    expect(lunch).to_contain_text('牛肉面和青菜')
    lunch.click()
    page.get_by_role('button',name='删除这餐记录').click()
    page.get_by_role('button',name='确认删除').click()
    expect(lunch).to_contain_text('记录实际用餐')
    expect(other.locator('[data-diary-slot="1"]')).to_contain_text('记录实际用餐')
    date_input.fill(yesterday)
    expect(lunch).to_contain_text('番茄炒蛋')
    page.set_viewport_size({"width": 320, "height": 568})
    assert page.locator('[data-diary]').evaluate('el=>el.scrollWidth <= el.clientWidth+1')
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
    print('PASS meal diary: explicit records, dates, edits, deletion, tab conflicts and mobile layout')
