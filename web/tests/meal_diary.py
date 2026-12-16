"""Exercise the daily meal diary with two tabs in an isolated browser context."""
import os
from datetime import date, timedelta
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


def choose_another(page):
    page.get_by_role('button', name='换一道', exact=True).click()
    current = page.locator('dialog [data-meal-choice][aria-pressed=true]')
    expect(current).to_have_count(1)
    alternative = page.locator('dialog [data-meal-choice][aria-pressed=false]').first
    name = alternative.locator('strong').inner_text()
    alternative.click()
    expect(page.locator('dialog')).not_to_be_visible()
    expect(page.locator('.meal-suggestion h2')).to_have_text(name)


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
    expect(field).to_have_value('')
    expect(page.get_by_role('button', name='保存用餐记录')).to_be_disabled()
    page.locator('[data-fill-meal]').click()
    expect(field).to_have_value(page.locator('.meal-suggestion h2').inner_text())
    field.fill('牛肉面 <半份>')
    page.get_by_role('button',name='保存用餐记录').click()
    expect(page.locator('.meal-paper')).to_contain_text('牛肉面 <半份>')
    expect(page.get_by_role('button', name='换一道')).to_have_count(0)
    page.get_by_role('button',name='晚餐',exact=True).click()
    choose_another(page)
    page.get_by_role('button',name='哈尔滨',exact=True).click()
    page.reload()
    expect(lunch).to_contain_text('牛肉面 <半份>')
    date_input = page.get_by_label('用餐记录日期')
    today = date.fromisoformat(date_input.input_value())
    yesterday = (today - timedelta(days=1)).isoformat()
    date_input.fill(yesterday)
    expect(lunch).to_contain_text('补记午餐')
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

def check_meal_cards(browser, origin, width):
    context = browser.new_context(viewport={"width": width, "height": 874 if width > 320 else 640},
                                  is_mobile=True, has_touch=True, timezone_id='Asia/Shanghai')
    errors = []
    page = context.new_page()
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_default_timeout(5000)
    page.clock.set_fixed_time('2026-12-10T12:30:00+08:00')
    page.goto(origin + '#meals')
    q = page.locator
    active = q('[data-action=meal-tab][aria-pressed=true]')
    date_field = page.get_by_label('用餐记录日期')
    detail = q('.meal-detail')
    btn = lambda label: page.get_by_role('button', name=label, exact=True)

    def check_layout(state):
        assert q('#view').evaluate('el=>el.scrollWidth<=el.clientWidth+1'), state
        assert detail.evaluate('el=>el.scrollWidth<=el.clientWidth+1'), state
        if folder := os.getenv('FITNESS_MEAL_SCREENSHOTS'):
            q('#main').evaluate('(el)=>el.scrollTop=0')
            page.screenshot(path=str(Path(folder) / f'meal-{state}-{width}.png'))

    expect(active).to_have_text('午餐')
    btn('北京').click()
    check_layout('suggestion')
    btn('换一道').click()
    expect(q('dialog [data-meal-choice]')).to_have_count(7)
    assert q('dialog').evaluate('el=>el.scrollWidth<=el.clientWidth+1')
    if folder := os.getenv('FITNESS_MEAL_SCREENSHOTS'):
        page.screenshot(path=str(Path(folder) / f'meal-choices-{width}.png'))
    btn('关闭').click()
    btn('记录实际用餐').first.click()
    actual = page.get_by_label('实际吃了什么')
    actual.fill('楼下小馆的番茄牛肉面\n多加了一个蛋')
    btn('保存用餐记录').click()
    expect(detail).to_contain_text('楼下小馆的番茄牛肉面')
    expect(detail).not_to_contain_text('蛋白质')
    expect(detail).not_to_contain_text('¥')
    expect(q('[data-shop-order],[data-action=meal-delivery],[data-action=merchant]')).to_have_count(0)
    check_layout('actual')
    btn('修改午餐记录').click()
    actual.fill('午餐 <已改> ' + 'a'*96)
    btn('保存用餐记录').click()
    expect(detail).to_contain_text('午餐 <已改>')
    check_layout('long')
    date_field.fill('2026-12-09')
    expect(active).to_have_text('午餐')
    expect(q('[data-action=meal-city],[data-action=swap],[data-action=diet]')).to_have_count(0)
    expect(detail).not_to_contain_text('¥')
    check_layout('past')
    btn('补记午餐').click()
    expect(actual).to_have_value('')
    actual.fill('昨晚剩的牛肉饭')
    btn('保存用餐记录').click()
    expect(detail).to_contain_text('昨晚剩的牛肉饭')
    btn('回到今天').click()
    expect(date_field).to_have_value('2026-12-10')
    expect(active).to_have_text('晚餐')
    date_field.fill('2026-12-09')
    page.goto(origin+'#train')
    page.goto(origin+'#meals')
    expect(date_field).to_have_value('2026-12-10')
    expect(active).to_have_text('晚餐')
    btn('早餐').click()
    expect(active).to_have_text('早餐')
    page.clock.set_fixed_time('2026-12-10T16:00:00+08:00')
    page.evaluate("window.dispatchEvent(new Event('pageshow'))")
    expect(active).to_have_text('早餐')
    page.clock.set_fixed_time('2026-12-11T07:00:00+08:00')
    page.evaluate("window.dispatchEvent(new Event('pageshow'))")
    expect(date_field).to_have_value('2026-12-11')
    expect(q('[data-diary-slot="1"]')).not_to_contain_text('午餐 <已改>')
    assert not errors, errors
    context.close()


def check_shop_refresh(browser, origin):
    context = browser.new_context(viewport={"width": 402, "height": 874}, is_mobile=True,
                                  has_touch=True, timezone_id='Asia/Shanghai')
    a, b = context.new_page(), context.new_page()
    errors = []
    for page in (a,b):
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.set_default_timeout(5000)
        page.clock.set_fixed_time('2026-12-10T12:30:00+08:00')
        page.goto(origin+'#meals')
    btn = lambda page, name: page.get_by_role("button", name=name, exact=True)
    q = a.locator
    link = q('[data-shop-order]')

    def put_shop(name, url):
        page = b
        page.locator('[data-action=merchant]').click()
        page.locator('dialog [name=name]').fill(name)
        page.locator('dialog [name=url]').fill(url)
        btn(page,'保存商家链接').click()

    btn(a,'北京').click()
    btn(a,'找附近外卖').click()
    expect(q('#open-delivery')).to_be_visible()
    btn(b,'哈尔滨').click()
    expect(q('dialog')).not_to_be_visible()
    expect(btn(a,'哈尔滨')).to_have_attribute('aria-pressed','true')
    put_shop('老街小馆', '【午餐】https://example.org/harbin?a=1&b=2。')
    expect(link).to_have_attribute('href','https://example.org/harbin?a=1&b=2')
    btn(a,'管理店铺链接').click()
    put_shop('红旗店', 'https://example.org/hongqi')
    btn(a,'移除我的链接').click()
    expect(q('#shop-link-preview')).to_contain_text('已更改')
    btn(a,'关闭').click()
    expect(link).to_have_attribute('href','https://example.org/hongqi')
    btn(a,'管理店铺链接').click()
    put_shop('中央大街店', 'https://example.org/central')
    btn(a,'保存商家链接').click()
    expect(q('#shop-link-preview')).to_contain_text('已更改')
    btn(a,'关闭').click()
    expect(link).to_have_attribute('href','https://example.org/central')

    # A storage write in this same JS turn simulates the short interval before a
    # storage event arrives. No obsolete order link may navigate or open a tab.
    cancelled = link.evaluate("""el=>{
      const fresh=JSON.parse(localStorage.getItem(storageKey));
      fresh.mealCity='北京'; localStorage.setItem(storageKey,JSON.stringify(fresh));
      return !el.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true}));
    }""")
    assert cancelled and len(context.pages)==2
    expect(btn(a,'北京')).to_have_attribute('aria-pressed','true')
    expect(link).to_have_count(0)
    btn(a,'找附近外卖').click()
    b.reload()
    choose_another(b)
    expect(q('dialog')).not_to_be_visible()
    expect(q('.meal-suggestion h2')).to_have_text(b.locator('.meal-suggestion h2').inner_text())
    btn(a,'记录实际用餐').first.click()
    a.locator('[data-fill-meal]').click()
    expect(a.get_by_label('实际吃了什么')).to_have_value(b.locator('.meal-suggestion h2').inner_text())
    choose_another(b)
    btn(a,'保存用餐记录').click()
    expect(q('dialog [role=status]')).to_contain_text('推荐已变化')
    a.get_by_label('实际吃了什么').fill('我自己做的饭')
    btn(a,'保存用餐记录').click()
    expect(b.locator('.meal-paper')).to_contain_text('我自己做的饭')
    btn(a,'晚餐').click()
    btn(b,'晚餐').click()
    btn(a,'换一道').click()
    choose_another(b)
    picked=b.locator('.meal-suggestion h2').inner_text()
    q('dialog [data-meal-choice]').last.click()
    expect(q('dialog')).not_to_be_visible()
    expect(q('.meal-suggestion h2')).to_have_text(picked)
    assert not errors, errors
    context.close()


def check_recent_meals(browser, origin):
    context=browser.new_context(viewport={"width":402,"height":874},is_mobile=True,
                                has_touch=True,timezone_id='Asia/Shanghai')
    page=context.new_page()
    page.set_default_timeout(5000)
    page.clock.set_fixed_time('2026-12-10T12:30:00+08:00')
    page.goto(origin+'#meals')
    btn=lambda name:page.get_by_role('button',name=name,exact=True)
    q=page.locator
    date_field=page.get_by_label('用餐记录日期')
    main=q('.meal-suggestion h2')
    initial=main.inner_text()
    assert page.evaluate('foods.every(items=>items.length>=7)')
    date_field.fill('2026-12-09')
    btn('补记午餐').click()
    page.get_by_label('实际吃了什么').fill('  '+initial+'  ')
    btn('保存用餐记录').click()
    btn('回到今天').click()
    expect(main).not_to_have_text(initial)
    choose_another(page)
    picked=main.inner_text()
    date_field.fill('2026-12-08')
    btn('补记午餐').click()
    page.get_by_label('实际吃了什么').fill(picked)
    btn('保存用餐记录').click()
    btn('回到今天').click()
    expect(main).to_have_text(picked)
    page.reload()
    expect(main).to_have_text(picked)
    # Natural days, same slot, newest exact trimmed match and no substring matches.
    assert page.evaluate("""()=>{
      const save=(day,i,value)=>localStorage.setItem('fitness-eaten-meal-v1/'+day+'/'+i,value);
      const items=foods[1];
      save('2026-12-09',1,' '+items[0].name+' ');
      save('2026-12-08',1,items[2].name);
      save('2026-12-07',1,items[1].name);
      save('2026-12-06',1,items[3].name);
      save('2026-12-09',0,items[4].name);
      const rec=MealDiary.recentlyEaten(1);
      const score=items.map(x=>rec.get(x.name)||0);
      const sequence=mealChoices(1);
      if(score.join()!=='3,1,2,0,0,0,0' || sequence.slice(-3).join()!=='1,2,0') return false;
      save('2026-12-07',1,items[0].name);
      save('2026-12-08',1,items[2].name+' 半份');
      const next=mealChoices(1);
      if(next.at(-1)!==0 || MealDiary.recentlyEaten(1).has(items[2].name))return false;
      data.mealCity='北京';
      data.cityMerchants={'北京':{'1-0':{name:'商家',url:'https://example.org/a'}}};
      if(mealChoices(1)[0]!==0)return false;
      data.dietPrefs={carbDays:[3]};
      if(!items[mealChoices(1)[0]].higherCarbOption)return false;
      return true;
    }""")
    # No photo for some newer dishes. Keep the sketch and changing controls apart.
    page.evaluate("""()=>{
      const idx=foods[1].findIndex(x=>x.id==='cabbageTofu');
      data.dietPrefs={};data.food[dayKey(new Date())]={1:idx};
      render();
    }""")
    expect(q('.meal-suggestion .bowl-sketch')).to_be_visible()
    if folder:=os.getenv('FITNESS_MEAL_SCREENSHOTS'):
        page.screenshot(path=str(Path(folder)/'meal-sketch-402.png'))
    # A dinner-only entry must not turn earlier, unrecorded meals into actuals.
    page.clock.set_fixed_time('2026-12-10T18:00:00+08:00')
    page.evaluate("localStorage.setItem('fitness-eaten-meal-v1/2026-12-10/2','鸡肉饺子')")
    page.goto(origin+'#today')
    card=q('.meal-peek')
    expect(card).to_contain_text('今天的晚餐已记录')
    expect(card).not_to_contain_text('三餐已记录')
    card.click()
    expect(q('.meal-paper')).to_contain_text('鸡肉饺子')
    expect(q('.diary-calendar')).to_contain_text('已记 1 / 3 餐')
    expect(q('[data-diary-slot="0"]')).to_contain_text('记录实际用餐')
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
                for width in (402,320):
                    check_meal_cards(browser,f'http://127.0.0.1:{server.server_port}/',width)
                check_shop_refresh(browser,f'http://127.0.0.1:{server.server_port}/')
                check_recent_meals(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
    print('PASS meal diary: explicit records, dates, edits, deletion, tab conflicts and mobile layout')
