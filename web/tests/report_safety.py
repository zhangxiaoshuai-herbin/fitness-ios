"""Check immediate reports, delayed video counts, legacy logs and rotation on mobile."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles


def check(browser, origin):
    context = browser.new_context(viewport={"width": 402, "height": 874}, is_mobile=True,
                                  has_touch=True, timezone_id="Asia/Shanghai")
    pg = context.new_page()
    pg.set_default_timeout(6000)
    errors = []
    pg.on("pageerror", lambda e: errors.append(str(e)))
    pg.clock.install(time="2026-12-14T10:29:59+08:00")
    pg.clock.pause_at("2026-12-14T10:30:00+08:00")
    pg.goto(origin)
    q = pg.locator

    def click(name):
        pg.get_by_role("button", name=name, exact=True).click()

    def log():
        return pg.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0]")

    def draft():
        return pg.evaluate("JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))")

    # The video store remains pending until explicitly released. The manual
    # report must already be committed and visible with the clock frozen.
    pg.evaluate("""() => {
        window.realCount=FitnessClips.count;
        FitnessClips.count=()=>new Promise(resolve=>window.releaseCount=resolve);
    }""")
    q("[data-action=workout]").first.click()
    click("记一组")
    started = draft()["startedAt"]
    pg.clock.fast_forward(85000)
    click("完成训练")
    expect(q(".result-page")).to_be_visible()
    assert draft() is None and log()["startedAt"] == started
    assert log()["finishedAt"] == "2026-12-14T02:31:25.000Z"
    assert log()["sets"] == 1 and not log().get("capturedClips")
    # Correct the set before the late count returns. The updater must not
    # clobber this change, introduce a schedule, or overwrite unrelated data.
    q("[data-correct-result-set]").first.evaluate('el=>el.closest("details").open=true')
    q("[data-correct-result-set]").first.click()
    q("dialog [name=amount]").fill("12")
    click("保存更正")
    pg.evaluate("""() => {
        const latest=JSON.parse(localStorage.getItem(storageKey));
        latest.nickname='小麦';
        localStorage.setItem(storageKey,JSON.stringify(latest));
        releaseCount(2);
    }""")
    pg.wait_for_function("data.logs[0].capturedClips===2")
    assert log()["total"] == 12 and log()["startedAt"] == started
    assert pg.evaluate("data.nickname==='小麦' && !data.scheduleConfigured")
    pg.goto(origin + "#today")
    q("[data-action=workout]").first.click()
    click("记一组")
    click("完成训练")
    expect(q(".result-page")).to_be_visible()
    pg.evaluate("""() => {
        const latest=JSON.parse(localStorage.getItem(storageKey));
        latest.logs.shift();
        localStorage.setItem(storageKey,JSON.stringify(latest));
        releaseCount(5);
        FitnessClips.count=realCount;
    }""")
    assert pg.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs.length") == 1
    assert log()["capturedClips"] == 2

    # Only the existing video can finish this workout. Neither a failure nor
    # a timeout may drop the typed, unconfirmed set or consume the draft.
    pg.reload()
    pg.goto(origin + "#today")
    q("[data-action=workout]").first.click()
    q("[name=nextAmount]").fill("17")
    pg.evaluate("""async () => {
        await FitnessClips.save(new Blob(['test'],{type:'video/mp4'}),FitnessWorkout.id(),'徒手深蹲','mp4');
        window.dispatchEvent(new Event('fitness-clip-ready'));
    }""")
    click("仅用录像完成")
    click("回到待记的一组")
    expect(q("[name=nextAmount]")).to_have_value("17")
    pg.evaluate("""() => {
        window.realCount=FitnessClips.count;
        FitnessClips.count=()=>new Promise(()=>{});
    }""")
    click("仅用录像完成")
    click("放弃待记内容，仅保存录像")
    expect(q("#workout-video-only")).to_be_disabled()
    pg.clock.fast_forward(5100)
    expect(q("#notice")).to_contain_text("进度已保留")
    assert draft()["entries"][0]["pendingSet"]["amount"] == "17"
    assert pg.evaluate("data.logs.length") == 1
    pg.evaluate("() => {FitnessClips.count=realCount}")
    click("仅用录像完成")
    click("放弃待记内容，仅保存录像")
    expect(q(".result-page")).to_be_visible()
    assert log()["capturedClips"] == 1 and log()["sets"] == 0 and draft() is None

    # A repeat may share a rotation title, but it is still a free workout.
    pg.evaluate("""() => {
        const history={id:'old',name:'拉训练',date:'2026-12-12',sets:1,total:8,
            entries:[{name:'徒手深蹲',unit:'次',sets:1,amount:8}]};
        localStorage.setItem(storageKey,JSON.stringify({
            mode:'rotation',rotation:0,scheduleConfigured:true,logs:[history],
            plan:['推训练','休息','拉训练','休息','腿部训练','休息','休息']
        }));
    }""")
    pg.goto(origin + "#profile")
    pg.reload()
    q("[data-log-id=old]").click()
    click("按这次再练")
    click("记一组")
    click("完成训练")
    expect(q(".result-page")).to_be_visible()
    assert not log()["withinPlan"] and pg.evaluate("data.rotation") == 0
    pg.goto(origin + "#today")
    expect(q(".today-hero h2")).to_have_text("推训练")
    expect(q(".today-hero")).to_contain_text("计划还没练")
    expect(q(".today-hero [data-action=report]")).to_have_attribute("data-log-id", log()["id"])
    pg.goto(origin + "#train")
    expect(q("[data-action=postpone]")).to_be_visible()
    pg.goto(origin + "#today")
    click("开始训练")
    click("记一组")
    click("完成训练")
    expect(q(".result-page")).to_be_visible()
    assert log()["withinPlan"] and pg.evaluate("data.rotation") == 1
    assert pg.evaluate("weekReview().complete===1 && actualPlan(2)==='拉训练'")
    pg.goto(origin + "#today")
    expect(q(".today-hero")).to_contain_text("今天练完了")

    # Without a completed session on Monday, Wednesday must still say push.
    pg.evaluate("""() => {
        const saved=JSON.parse(localStorage.getItem(storageKey));
        saved.logs=[];saved.rotation=0;
        localStorage.setItem(storageKey,JSON.stringify(saved));
    }""")
    pg.clock.fast_forward(2 * 86400000)
    pg.reload()
    assert pg.evaluate("actualPlan(2)==='推训练' && weekReview().days[2].plan==='推训练'")
    assert pg.evaluate("weekReview().days[0].plan==='推训练'")

    # A legacy report has no stable ID. Other ID-less reports on earlier
    # calendar days are valid comparisons, never the report itself.
    pg.evaluate("""() => {
        const logs=[10,7].map(n=>({name:'旧记录'+n,date:'2026-12-'+n,sets:1,total:n,
            entries:[{name:'徒手深蹲',sets:1,amount:n,unit:'次'}]}));
        localStorage.setItem(storageKey,JSON.stringify({logs}));
    }""")
    pg.goto(origin + "#profile")
    pg.reload()
    q("[data-action=report]").first.click()
    expect(q(".result-entry")).to_contain_text("上次（2026-12-7）")
    assert not errors, errors
    context.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1] / "dist"
    handler = partial(StaticFiles, directory=str(root))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as p:
                browser = p.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                check(browser, f"http://127.0.0.1:{server.server_port}/")
                browser.close()
        finally:
            server.shutdown()
    print("PASS immediate save, delayed count, deletion, timeout, pending set, rotation and legacy reports")
