"""Exercise the saved-shop directory with two mobile tabs. Never open order links."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


def seed(page):
    page.evaluate("""() => {
        const cityMerchants = {
            哈尔滨: {
                '1-0': {name:'老街小馆', url:'https://shop.example/harbin'},
                '1-1': {name:'哈市豆腐坊', url:'https://shop.example/harbin-tofu'},
                '2-1': {name:'红薯饭馆', url:'https://shop.example/dinner'}
            },
            北京: {
                '1-0': {name:'朝阳店', url:'https://shop.example/beijing'},
                '1-1': {name:'北京豆腐坊', url:'https://shop.example/beijing-tofu'}
            }
        };
        localStorage.setItem(storageKey, JSON.stringify({...data, cityMerchants, mealCity:'哈尔滨',
            dietPrefs:{avoid:['大豆'], budget:28},
            merchants:{'0-0':{name:'未分城市',url:'https://shop.example/legacy'}}}));
        ['牛奶面包','牛肉面','鸡肉饺子'].forEach((meal, i) =>
            localStorage.setItem('fitness-eaten-meal-v1/2026-12-10/' + i, meal));
    }""")
    page.reload()
    expect(page.locator('.diary-calendar')).to_contain_text('已记 3 / 3 餐')


def state(page):
    return page.evaluate('JSON.parse(localStorage.getItem(storageKey))')


def directory(page):
    page.locator('[data-action=saved-shops]').click()
    dialog = page.locator('dialog[open]')
    expect(dialog).to_be_visible()
    return dialog


def row(page, key):
    return page.locator(f'dialog[open] [data-saved-key="{key}"]')


def edit(page, key):
    row(page, key).locator('[data-action=saved-edit]').click()
    editor = page.locator('dialog[open]')
    expect(editor.locator('[name=name]')).to_be_visible()
    return editor


def remove(page, accept):
    prompts = []

    def respond(prompt):
        prompts.append(prompt.type)
        prompt.accept() if accept else prompt.dismiss()

    page.on('dialog', respond)
    try:
        page.locator('dialog [data-action=saved-remove]').click()
    finally:
        page.remove_listener('dialog', respond)
    return prompts


def check_directory(page):
    dialog = directory(page)
    expect(dialog.locator('[data-saved-key]')).to_have_count(3)
    expect(dialog).not_to_contain_text('未分城市')
    expect(row(page, '1-0')).to_contain_text('老街小馆')
    expect(row(page, '1-0').locator('a[data-saved-order]')).to_have_attribute(
        'href', 'https://shop.example/harbin')
    for key, reason in [('1-1', '大豆'), ('2-1', '预算')]:
        item = row(page, key)
        expect(item).to_contain_text(reason)
        expect(item.locator('a[href]')).to_have_count(0)
        expect(item.locator('[data-action=saved-edit]')).to_be_enabled()
    assert dialog.evaluate('el => el.scrollWidth <= el.clientWidth + 1')
    if folder := os.getenv('FITNESS_MEAL_SCREENSHOTS'):
        page.screenshot(path=str(Path(folder) / f'saved-shops-{page.viewport_size["width"]}.png'))

    # Browsing another city must not silently change the delivery city.
    dialog.locator('[data-action=saved-city][data-value="北京"]').click()
    expect(row(page, '1-0')).to_contain_text('朝阳店')
    expect(row(page, '1-0').locator('a[data-saved-order]')).to_have_attribute(
        'href', 'https://shop.example/beijing')
    expect(row(page, '1-1')).to_contain_text('北京豆腐坊')
    expect(row(page, '1-1').locator('a[href]')).to_have_count(0)
    assert state(page)['mealCity'] == '哈尔滨'
    page.reload()
    directory(page)
    # The new editor must accept a copied share message, but reject a non-HTTPS URL.
    dialog.locator('[data-action=saved-add]').click()
    dialog.locator('[name=food]').select_option('0-0')
    dialog.locator('[name=name]').fill('早餐铺 <早市店>')
    url = dialog.locator('[name=url]')
    url.fill('http://shop.example/unsafe')
    assert not url.evaluate('field => field.checkValidity()')
    url.fill('【早餐】https://shop.example/breakfast?a=1&b=2。')
    dialog.locator('button[type=submit]').click()
    expect(row(page, '0-0')).to_contain_text('早餐铺 <早市店>')
    expect(row(page, '0-0').locator('a[data-saved-order]')).to_have_attribute(
        'href', 'https://shop.example/breakfast?a=1&b=2')
    assert state(page)['merchants']['0-0']['name'] == '未分城市'
    editor = edit(page, '1-1')
    expect(editor.locator('[name=name]')).to_have_value('哈市豆腐坊')
    assert remove(page, False) == ['confirm']
    assert '1-1' in state(page)['cityMerchants']['哈尔滨']
    assert remove(page, True) == ['confirm']
    expect(row(page, '1-1')).to_have_count(0)
    expect(row(page, '1-0')).to_contain_text('老街小馆')
    page.reload()
    directory(page)
    expect(row(page, '1-0')).to_contain_text('老街小馆')
    expect(row(page, '1-1')).to_have_count(0)
    dialog.locator('[data-action=saved-city][data-value="北京"]').click()
    expect(row(page, '1-1')).to_contain_text('北京豆腐坊')
    dialog.locator('[data-action=saved-use]').click()
    assert state(page)['mealCity'] == '北京'
    page.reload()
    directory(page)
    expect(row(page, '1-0')).to_contain_text('朝阳店')
    expect(page.locator('.diary-calendar')).to_contain_text('已记 3 / 3 餐')


def check_stale_orders(page, other):
    directory(page)
    link = row(page, '1-0').locator('a[data-saved-order]')
    expect(link).to_have_attribute('rel', 'noopener noreferrer')
    # Change the budget outside the editor. The current tab must hide the link.
    other.evaluate("""() => {
        const latest=JSON.parse(localStorage.getItem(storageKey));
        latest.dietPrefs.budget=10;
        localStorage.setItem(storageKey,JSON.stringify(latest));
    }""")
    expect(row(page, '1-0')).to_contain_text('预算')
    expect(link).to_have_count(0)
    # Exercise the gap before storage notification, without opening an external URL.
    for action in ('click', 'auxclick'):
        seed(page)
        directory(page)
        cancelled = link.evaluate("""(el,type) => {
            const latest=JSON.parse(localStorage.getItem(storageKey));
            delete latest.cityMerchants['哈尔滨']['1-0'];
            localStorage.setItem(storageKey,JSON.stringify(latest));
            const e = new MouseEvent(type, {button:type==='click'?0:1, bubbles:true, cancelable:true});
            return !el.dispatchEvent(e);
        }""", action)
        assert cancelled
        expect(row(page, '1-0')).to_have_count(0)


def check_conflicts(page, other):
    # The editor must compare the original shop with the latest stored value,
    # even after a storage event has refreshed the rest of the meal page.
    for operation, name, url in [
        ('save', '红旗店', 'https://shop.example/hongqi?a=1&b=2'),
        ('remove', '中央大街店', 'https://shop.example/central')
    ]:
        for tab in (page, other):
            tab.reload()
            directory(tab)
            edit(tab, '1-0')
        page.locator('dialog [name=name]').fill('旧页面上的店名')
        other.locator('dialog [name=name]').fill(name)
        other.locator('dialog [name=url]').fill(url)
        other.locator('dialog button[type=submit]').click()
        expect(row(other, '1-0')).to_contain_text(name)
        expect(row(other, '1-0').locator('a[data-saved-order]')).to_have_attribute('href', url)
        if operation == 'save':
            page.locator('dialog button[type=submit]').click()
        else:
            assert remove(page, True) == ['confirm']
        expect(page.locator('dialog [role=alert]')).to_contain_text('店铺已更改')
        saved = state(page)
        assert saved['cityMerchants']['哈尔滨']['1-0'] == {'name': name, 'url': url}
        assert saved['cityMerchants']['北京']['1-0']['name'] == '朝阳店'
        assert saved['merchants']['0-0']['name'] == '未分城市'
        page.reload()
        directory(page)
        expect(row(page, '1-0')).to_contain_text(name)


def check(browser, origin, width):
    context = browser.new_context(viewport={'width': width, 'height': 874 if width > 320 else 640},
                                  is_mobile=True, has_touch=True, timezone_id='Asia/Shanghai')
    errors = []
    try:
        page, other = context.new_page(), context.new_page()
        for tab in (page, other):
            tab.on('pageerror', lambda error: errors.append(str(error)))
            tab.set_default_timeout(5000)
            tab.clock.set_fixed_time('2026-12-10T12:30:00+08:00')
            tab.goto(origin + '#meals')
        seed(page)
        check_directory(page)
        if width == 402:
            seed(page)
            check_stale_orders(page, other)
            seed(page)
            check_conflicts(page, other)
        assert len(context.pages) == 2
        assert not errors, errors
    finally:
        context.close()


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(StaticFiles, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as p:
                browser = p.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                for width in (402, 320):
                    check(browser, f'http://127.0.0.1:{server.server_port}/', width)
                browser.close()
        finally:
            server.shutdown()
    print('PASS saved shops: city isolation, dietary filters, confirmation, edits and tab conflicts')
