"""Exercise the live recorder in a fresh browser profile. Run with Playwright installed."""
import os
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright


def check(url):
    with sync_playwright() as playwright:
        executable = os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
        browser = playwright.chromium.launch(executable_path=executable)
        page = browser.new_page(viewport={"width": 402, "height": 874}, is_mobile=True)
        page.set_default_timeout(6000)
        errors = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.goto(url)
        button = lambda name: page.get_by_role("button", name=name, exact=True)
        field = lambda name: page.locator(f'[name="{name}"]')
        page.locator('[data-action="workout"]').first.click()
        field("exercise").select_option("站姿提踵")
        button("完成训练").click()
        assert page.url.endswith("#workout")
        field("nextAmount").fill("10")
        field("nextKg").fill("20")
        button("记一组").click()
        page.get_by_text("本动作已记 1 组", exact=True).wait_for()
        field("nextAmount").fill("8")
        field("nextKg").fill("25.5")
        page.locator(".focus-back").first.click()
        page.get_by_text("站姿提踵 · 已记 1 组", exact=True).wait_for()
        button("继续训练").click()
        page.reload()
        assert field("nextKg").input_value() == "25.5"
        assert field("nextAmount").input_value() == "8"
        button("记一组").click()
        button("记一组").click()
        page.get_by_text("本动作已记 3 组", exact=True).wait_for()

        field("exercise").select_option("平板支撑")
        field("nextAmount").fill("30")
        assert field("nextKg").count() == 0
        button("记一组").click()
        # An unconfirmed amount must never enter a completed report.
        field("nextAmount").fill("60")
        field("exercise").select_option("站姿提踵")
        button("完成训练").click()
        button("回到待记的一组").click()
        assert field("exercise").input_value() == "平板支撑"
        assert field("nextAmount").input_value() == "60"
        button("完成训练").click()
        button("仅保存已记组").click()
        page.wait_for_selector(".result-page")
        entries = page.evaluate("data.logs[0].entries")
        actual = [(e["name"], e["sets"], e["amount"], e["kg"]) for e in entries]
        assert actual == [("站姿提踵", 1, 10, 20), ("站姿提踵", 2, 8, 25.5),
                          ("平板支撑", 1, 30, None)], actual

        page.goto(url.split("#")[0] + "#today")
        page.get_by_text("完成 4 组 · 26 次 · 30 秒", exact=True).wait_for()
        button("查看训练报告").click()
        button("按这次再练").click()
        button("记一组").click()
        page.locator('[data-entry="1"]').click()
        assert field("nextKg").input_value() == "25.5"
        page.locator("#batch-set summary").click()
        field("sets").fill("2")
        field("amount").fill("7")
        page.locator("#batch-set summary").click()
        page.reload()
        button("完成训练").click()
        page.wait_for_selector(".result-page")
        assert page.evaluate("data.logs[0].total") == 24

        page.goto(url.split("#")[0] + "#today")
        page.locator('[data-action="workout"]').first.click()
        field("exercise").select_option("站姿提踵")
        assert field("nextAmount").input_value() == "10"
        assert field("nextKg").input_value() == "20"
        button("查看动作历史（2 次）").click()
        page.locator("dialog .history-visit").first.get_by_text("2 组 × 7 次 · 25.5 kg").wait_for()
        button("关闭").click()
        page.set_viewport_size({"width": 320, "height": 568})
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        assert not errors, errors
        browser.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    check(sys.argv[1] if len(sys.argv) > 1 else (root / "dist/index.html").as_uri())
    print("Verified set logging, changing loads, timed sets, drafts, repeat sessions and history.")
