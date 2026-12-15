"""Mobile workout timer, per-set corrections and persistence with an isolated clock."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles


def check(browser, origin):
    context=browser.new_context(viewport={'width':402,'height':874},is_mobile=True,has_touch=True,timezone_id='Asia/Shanghai')
    pg=context.new_page()
    pg.set_default_timeout(7500)
    errors=[]
    pg.on('pageerror',lambda e:errors.append(str(e)))
    pg.clock.install(time='2026-12-14T10:29:59+08:00')
    pg.clock.pause_at('2026-12-14T10:30:00+08:00')
    pg.goto(origin)
    q=pg.locator
    def click(name):
        pg.get_by_role('button',name=name,exact=True).click()
    def state():
        return pg.evaluate("JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))")
    def current():
        return [(int(e['sets']),int(e['amount']),e.get('kg')) for e in state()['entries'] if int(e['sets'])]
    q('[data-action=workout]').first.click()
    q('[name=exercise]').select_option('杠铃卧推')
    expect(q('#rest-seconds')).to_have_value('90')
    timer=q('#rest-clock [role=timer]')
    expect(timer).to_be_hidden()
    q('[name=nextAmount]').fill('8')
    q('[name=nextKg]').fill('42.5')
    click('记一组')
    expect(timer).to_have_text('1:30')
    pg.clock.fast_forward(20000)
    expect(timer).to_have_text('1:10')
    q('[data-rest="15"]').click()
    expect(timer).to_have_text('1:25')
    q('#rest-seconds').select_option('120')
    expect(timer).to_have_text('1:55')
    pg.reload()
    expect(timer).to_have_text('1:55')
    q('[data-rest="-15"]').click()
    expect(timer).to_have_text('1:40')
    q('[name=nextKg]').fill('47.5')
    pg.clock.fast_forward(98000)
    expect(timer).to_have_text('0:02')
    expect(q('[name=nextKg]')).to_have_value('47.5')
    q('[data-rest="-15"]').click()
    expect(timer).to_be_hidden()
    q('[name=nextKg]').fill('42.5')
    click('记一组')
    click('记一组')
    expect(timer).to_have_text('2:00')
    assert current()==[(3,8,'42.5')],current()
    deadline=state()['restEndsAt']
    q('[name=nextKg]').fill('46')
    click('逐组更正')
    click('更正一组')
    q('dialog [name=position]').fill('2')
    q('dialog [name=amount]').fill('7')
    q('dialog [name=kg]').fill('45')
    click('保存更正')
    assert current()==[(1,8,'42.5'),(1,7,'45'),(1,8,'42.5')],current()
    assert state()['restEndsAt']==deadline
    assert sum('pendingSet' in e for e in state()['entries'])==1
    pg.reload()
    expect(q('[name=nextKg]')).to_have_value('46')
    click('记一组')
    assert current()[-1]==(1,8,'46')
    q('#undo-set').click()
    expect(timer).to_be_hidden()
    assert current()==[(1,8,'42.5'),(1,7,'45'),(1,8,'42.5')]
    pg.set_viewport_size({'width':320,'height':568})
    click('记一组')
    assert current()[-1]==(2,8,'42.5')
    assert q('#main').evaluate('el=>el.scrollWidth<=el.clientWidth+1')
    click('跳过')
    expect(timer).to_be_hidden()
    q('#undo-set').click()
    assert current()[-1]==(1,8,'42.5')
    click('记一组')
    q('#remove-exercise').click()
    click('保留记录')
    assert current()[-1]==(2,8,'42.5')
    pg.clock.fast_forward(120000)
    expect(timer).to_be_hidden()
    expect(q('#notice')).to_have_text('休息结束')
    click('记一组')
    pg.goto(origin+'#today')
    pg.clock.fast_forward(122000)
    q('[data-action=workout]').first.click()
    expect(timer).to_be_hidden()
    q('#rest-seconds').select_option('180')
    expect(timer).to_be_hidden()
    click('记一组')
    expect(timer).to_have_text('3:00')
    q('#rest-seconds').select_option('0')
    expect(timer).to_be_hidden()
    click('记一组')
    expect(timer).to_be_hidden()
    q('#rest-seconds').select_option('60')
    click('记一组')
    expect(timer).to_have_text('1:00')
    q('[name=exercise]').select_option('平板支撑')
    click('记一组')
    expect(timer).to_be_hidden()
    click('逐组更正')
    click('更正一组')
    assert not q('dialog [name=kg]').count()
    q('dialog [name=amount]').fill('31')
    click('保存更正')
    assert current()[-1][:2]==(1,31)
    click('逐组更正')
    click('更正一组')
    other=context.new_page()
    other.clock.set_fixed_time('2026-12-14T10:34:00+08:00')
    other.goto(origin+'#workout')
    other.locator('#record-set').click()
    expect(q('#recorded-summary')).to_have_text('本动作已记 2 组')
    click('保存更正')
    expect(q('dialog [role=status]')).to_contain_text('训练已更新')
    click('关闭')
    other.close()
    click('完成训练')
    pg.wait_for_selector('.result-page')
    assert state() is None
    assert pg.evaluate('data.logs[0].entries[1].kg===45 && data.logs[0].entries.at(-1).amount===31')
    q('[data-correct-result-set]').first.evaluate('el=>el.closest("details").open=true')
    q('[data-correct-result-set]').first.click()
    q('dialog [name=kg]').fill('41')
    click('保存更正')
    assert pg.evaluate('data.logs[0].entries[0].kg===41')
    click('按这次再练')
    expect(q('#rest-seconds')).to_have_value('60')
    expect(timer).to_be_hidden()
    click('记一组')
    q('#remove-exercise').click()
    click('确认移除')
    assert current()==[]
    expect(timer).to_be_hidden()
    assert not errors,errors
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
    print('PASS rest clock, persisted defaults, one-off changes, per-set corrections, undo and conflicts')
