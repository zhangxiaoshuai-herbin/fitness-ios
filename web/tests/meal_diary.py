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



def check_next_meal(browser, origin):
    context = browser.new_context(viewport={'width': 402, 'height': 874}, timezone_id='Asia/Shanghai')
    page = context.new_page()
    page.set_default_timeout(8000)
    page.clock.set_fixed_time('2026-12-10T12:30:00+08:00')
    page.goto(origin + '#meals')
    def record(slot, food):
        row = page.locator(f'[data-diary-slot="{slot}"]')
        row.click()
        page.get_by_label('实际吃了什么').fill(food)
        page.get_by_role('button', name='保存用餐记录').click()
        expect(row).to_contain_text(food)

    record(1, '牛肉面')
    page.goto(origin + '#today')
    card = page.locator('.meal-peek')
    expect(card).to_have_attribute('data-meal', '2')
    expect(card).to_contain_text('晚餐吃什么')
    card.click()
    active = page.locator('button[data-action=meal-tab][aria-pressed=true]')
    expect(active).to_have_text('晚餐')
    page.goto(origin + '#today')
    page.locator('[data-action=workout]').first.click()
    page.locator('#record-set').click()
    page.get_by_role('button', name='完成训练', exact=True).click()
    page.locator('.result-page').wait_for()
    page.goto(origin + '#today')
    expect(card).to_contain_text('练后这餐 · 晚餐')
    page.reload()
    expect(card).to_contain_text('练后这餐 · 晚餐')
    card.click()
    expect(page.locator('.meal-detail')).to_contain_text('练后这餐')
    page.get_by_role('button', name='午餐', exact=True).click()
    expect(page.locator('.meal-detail')).not_to_contain_text('练后这餐')
    dinner = '鸡肉饭 <半份>' + 'a'*60
    record(2, dinner)
    page.get_by_role('button', name='晚餐', exact=True).click()
    expect(page.locator('.meal-detail')).to_contain_text('练后这餐')
    page.get_by_label('用餐记录日期').fill('2026-12-09')
    page.goto(origin + '#today')
    expect(card).to_contain_text('今天的晚餐已记录')
    expect(card).to_contain_text(dinner)
    assert card.evaluate('el=>el.scrollWidth<=el.clientWidth+1')
    card.click()
    expect(page.get_by_label('用餐记录日期')).to_have_value('2026-12-10')
    expect(page.locator('[data-diary-slot="2"]')).to_be_in_viewport()
    page.goto(origin + '#today')
    expect(card).to_be_visible()
    page.clock.set_fixed_time('2026-12-11T08:15:00+08:00')
    page.evaluate("window.dispatchEvent(new Event('pageshow'))")
    expect(card).to_contain_text('早餐吃什么')
    card.click()
    expect(active).to_have_text('早餐')
    expect(page.get_by_label('用餐记录日期')).to_have_value('2026-12-11')
    expect(page.locator('[data-diary-slot="2"]')).to_contain_text('记录实际用餐')
    context.close()

if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as p:
                browser=p.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                check(browser,f'http://127.0.0.1:{server.server_port}/')
                check_next_meal(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
    print('PASS meal diary: explicit records, dates, edits, deletion, tab conflicts and mobile layout')
