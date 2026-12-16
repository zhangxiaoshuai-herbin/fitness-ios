"""Mobile report parity, carry-forward safety and mixed time units."""
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


def seed(page):
    page.evaluate("""() => {
        const bench=(sets,amount,kg)=>({name:'杠铃卧推',sets,amount,unit:'次',kg});
        const row=(sets,kg)=>({name:'坐姿绳索划船',sets,amount:10,unit:'次',kg});
        const hold={name:'平板支撑',sets:1,amount:40,unit:'秒'};
        const current={id:'mixed',name:'上肢力量',date:'2026-12-15',withinPlan:true,
          startedAt:'2026-12-15T18:24:00+08:00',finishedAt:'2026-12-15T19:06:28+08:00',
          sets:4,total:25,seconds:40,minutes:0,
          entries:[bench(1,8,40),bench(1,7,40),row(1,null),hold],
          planTargets:[bench(3,8,40),row(2,35),hold]};
        const old={id:'prior',date:'2026-12-11',finishedAt:'2026-12-12T00:12:47+08:00',
            name:'卧推',entries:[bench(1,7,40),bench(1,6,40)]};
        window.example={logs:[current,old],rotation:1,mode:'rotation'};
        localStorage.setItem(storageKey,JSON.stringify(example));
        data={...defaults,...example};render();
    }""")


def check(browser, origin, width=402):
    context = browser.new_context(viewport={"width": width, "height": 874 if width > 320 else 650},
                                  is_mobile=True, has_touch=True, timezone_id="Asia/Shanghai")
    pg = context.new_page()
    pg.set_default_timeout(5500)
    errors = []
    pg.on("pageerror", lambda e: errors.append(str(e)))
    pg.goto(origin + "#result?log=mixed&from=profile")
    seed(pg)
    q = pg.locator

    def save(name):
        folder = os.getenv("FITNESS_REPORT_SCREENSHOTS")
        if folder:
            pg.screenshot(path=str(Path(folder) / f"recap-{width}-{name}.png"))

    def read_draft():
        return pg.evaluate("JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))")

    def fit():
        assert q("#main").evaluate("el=>el.scrollWidth<=el.clientWidth+1")
        assert q(".report-totals").evaluate("el=>el.scrollWidth<=el.clientWidth+1")

    expect(q(".record-span")).to_contain_text("42 分")
    expect(q(".stats")).to_contain_text("40 秒")
    expect(q(".stats")).to_contain_text("600")
    expect(q(".comparison")).to_have_text("同为 2 组 · 比上次多 2 次")
    expect(q(".result-entry").first).to_contain_text("上次（2026-12-12）")
    expect(q(".recap-note")).to_contain_text("第 2 组记录了 7 次")
    assert q(".outcome-legend span").all_inner_texts() == ["达到目标 2 组", "未达目标 1 组", "缺重量 1 组", "未记 2 组"]
    fit()
    expect(q(".result-entry").first).to_contain_text("1 组达标 · 1 组低于目标 · 1 组没记")
    expect(q(".result-entry").nth(1)).to_contain_text("1 组未填重量 · 1 组没记")
    expect(q(".result-entry").nth(1)).not_to_contain_text("低于目标")
    save("report")
    preview = q("[data-action=preview-remaining]")
    preview.click()
    assert q(".remaining-preview li span").all_inner_texts() == ["1 组 × 8 次 · 40 kg", "1 组 × 10 次 · 35 kg"]
    assert q("dialog").evaluate("el=>el.scrollWidth<=el.clientWidth+1")
    expect(q(".remaining-preview")).not_to_contain_text("录像")
    expect(q("#start-remaining")).to_have_text("另开一场练这 2 组")
    save("preview")
    pg.get_by_role("button", name="关闭", exact=True).click()
    assert read_draft() is None
    preview.click()
    # Updating the saved report while this dialog is open invalidates the preview.
    pg.evaluate("""() => {
        const fresh=JSON.parse(localStorage.getItem(storageKey));
        fresh.logs[0].entries[0].kg=50;
        localStorage.setItem(storageKey,JSON.stringify(fresh));
    }""")
    q("#start-remaining").click()
    expect(q(".remaining-preview [role=status]")).to_contain_text("重新核对")
    assert read_draft() is None
    pg.reload()
    expect(q(".comparison")).to_contain_text("不同重量")
    assert "比上次多" not in q(".comparison").inner_text()
    preview.click()
    q("#start-remaining").click()
    expect(q("#workout-entry")).to_be_visible()
    save("workout")
    draft = read_draft()
    assert draft["withinPlan"] is False and draft["repeatFrom"]["unrecorded"] is True
    assert [e["sets"] for e in draft["entries"]] == ["0", "0"]
    assert [e["kg"] for e in draft["entries"]] == [40, 35]
    assert [e["amount"] for e in draft["entries"]] == [8, 10]
    pg.reload()
    expect(q("#workout-entry")).to_be_visible()
    assert read_draft()["id"] == draft["id"]
    pg.goto(origin + "#result?log=mixed&from=profile")
    preview.click()
    expect(q("#start-remaining")).to_have_count(0)
    expect(q(".remaining-preview")).to_contain_text("还有一场训练")
    assert read_draft()["id"] == draft["id"]
    pg.get_by_role("button", name="关闭", exact=True).click()
    pg.goto(origin + "#workout")
    pg.get_by_role("button", name="记一组", exact=True).click()
    pg.get_by_role("button", name="完成训练", exact=True).click()
    expect(q(".result-page")).to_be_visible()
    stored = pg.evaluate("JSON.parse(localStorage.getItem(storageKey))")
    assert stored["rotation"] == 1 and len(stored["logs"]) == 3
    assert stored["logs"][0]["sets"] == 1 and stored["logs"][0]["withinPlan"] is False
    assert stored["logs"][1]["entries"][0]["kg"] == 50
    # Old sessions have no start instant. Timed exercises are still meaningful.
    pg.evaluate("""() => {
        const log=data.logs[0];
        delete log.startedAt; log.minutes=12; log.seconds=75;
        log.entries=[{name:'固定自行车',sets:1,amount:12,unit:'分钟'},
                     {name:'平板支撑',sets:1,amount:75,unit:'秒'}];
        delete log.planTargets;log.total=0;log.sets=2;render();
    }""")
    expect(q(".record-span")).to_have_count(0)
    expect(q(".stats")).to_contain_text("13 分 15 秒")
    fit()
    # The public example is read-only, even when a user already has a workout
    # in progress or a local log happens to share the demo identifier.
    pg.goto(origin + "#profile")
    pg.evaluate("""() => {
        const user={...data.logs[0],id:'example-upper',name:'不应出现在示例里的内容'};
        localStorage.setItem(storageKey,JSON.stringify({...data,logs:[user,...data.logs]}));
        localStorage.setItem('fitness-workout-draft-v1',JSON.stringify({
            id:'real',date:'2026-12-15',name:'我的草稿',selected:0,entries:[{name:'平板支撑',sets:'0'}]}));
    }""")
    before = pg.evaluate("[localStorage.getItem(storageKey),localStorage.getItem('fitness-workout-draft-v1')]")
    pg.goto(origin + "#result?example=upper")
    pg.reload()
    expect(q(".sample-badge")).to_contain_text("不计入记录")
    expect(q(".report-totals h2")).to_have_text("上肢力量")
    expect(q(".comparison")).to_have_text("同为 2 组 · 比上次多 2 次")
    expect(q(".result-page")).not_to_contain_text("不应出现在示例里的内容")
    expect(q("[data-correct-result-set],[data-action=repeat-workout],#workout-clip,[data-action=history-from-report]")).to_have_count(0)
    fit()
    expect(q(".journal-leaf")).to_contain_text("示例手记")
    pg.wait_for_function("document.querySelector('.journal-leaf img').naturalWidth>0")
    save("example")
    q("details").first.locator("summary").click()
    expect(q("details").first).to_contain_text("第 2 组 · 7 次")
    preview.click()
    expect(q("#start-remaining")).to_have_count(0)
    expect(q(".remaining-preview")).to_contain_text("这是示例")
    assert before == pg.evaluate("[localStorage.getItem(storageKey),localStorage.getItem('fitness-workout-draft-v1')]")
    assert not errors, errors
    context.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1] / "dist"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticFiles, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as runtime:
                browser = runtime.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                for width in (402, 320, 430):
                    check(browser, f"http://127.0.0.1:{server.server_port}/", width)
                    print("PASS mobile recap and independent goals", width)
                browser.close()
        finally:
            server.shutdown()
