"""Exercise the offline iPhone trial form, including old and camera-only records."""
import os
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


TRIAL = Path(__file__).resolve().parents[2] / "scripts" / "phone_trial.html"


def check(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator

    def choose(field, text):
        q("#" + field).select_option(label=text)

    def save():
        q("button[type=submit]").click()

    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("123")
    q("#cameraCheck summary").click()
    choose("cameraCase", "刚开录就点停")
    choose("cameraResult", "一直停在保存中")
    choose("state", "没有做分析")
    expect(q("#actual")).to_be_disabled()
    expect(q("#report")).to_be_disabled()
    save()
    expect(q("#result")).to_contain_text("相机检查 1 次 · 异常 1 次")
    expect(q("#result")).not_to_contain_text("计数完成")
    expect(q("#report")).to_be_enabled()
    expect(q("#cameraCase")).to_have_value("")

    choose("cameraCase", "录制时锁屏再解锁")
    choose("cameraResult", "符合预期")
    choose("cameraCase", "连续拍两段")
    expect(q("#cameraResult")).to_have_value("")
    choose("source", "导入录像")
    expect(q("#cameraCheck")).to_be_hidden()
    expect(q("#cameraCase")).to_have_value("")
    choose("state", "目标不清，暂停待核对")
    choose("resume", "接回本人")
    q("#before").fill("1")
    q("#after").fill("2")
    choose("verdict", "可见次数正确")
    choose("report", "正常打开")
    q("#delay").fill("0")
    choose("saved", "次数、重量和组数都正确")
    save()
    page.reload()
    expect(q("#result")).to_contain_text("实测 1 段，跟对本人且计数完成 0 段")
    expect(q("#result")).to_contain_text("报告异常 0/1 段")
    expect(q("#result")).to_contain_text("报告等待中位数 0 秒")
    expect(q("#result")).to_contain_text("可见次数正确 1 段")
    q("#export").click()
    feedback = q("#feedback").input_value()
    assert "刚开录就点停 · 一直停在保存中" in feedback
    assert "中断前 1 次 · 接续后累计 2 次" in feedback
    assert "连续拍两段" not in feedback
    assert page.evaluate("document.body.scrollWidth <= innerWidth")

    # A sheet saved before the optional checks must still be readable.
    page.evaluate("""() => {
        const key = 'fitness.qa.trial.v1';
        const older = JSON.parse(localStorage.getItem(key))[1];
        for (const field of ['resume','before','after','verdict','cameraCase','cameraResult'])
            delete older[field];
        localStorage.setItem(key, JSON.stringify([older]));
    }""")
    page.reload()
    expect(q("#result")).to_contain_text("未记录 1 段")
    expect(q("#result")).not_to_contain_text("相机检查")
    assert not errors, errors
    context.close()


if __name__ == "__main__":
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        for width in (320, 390, 430):
            check(browser, width)
            print("PASS offline phone trial", width)
        browser.close()
