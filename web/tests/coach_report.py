"""UI integration only. Known observations are injected, never attributed to the sample athlete."""
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import os

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles

ROOT = Path(__file__).resolve().parents[2]


def check(browser, origin, movement, issue, text, width):
    p = browser.new_page(viewport={"width": width, "height": 800}, is_mobile=True)
    errors = []
    p.on("pageerror", lambda error: errors.append(str(error)))
    p.set_default_timeout(8000)
    p.goto(origin)
    q = p.locator
    q("[data-action=workout]").first.click()
    q("[name=exercise]").select_option(movement)
    with p.expect_file_chooser() as picker:
        q("#import-clip").click()
    sample = "pushup-observed.mp4" if movement == "俯卧撑" else "squat-observed.mp4"
    picker.value.set_files(ROOT / "Tests/Fixtures" / sample)
    p.get_by_role("button", name="保存到本次训练", exact=True).click()
    q("#workout-video-only").click()
    p.get_by_role("button", name="分析动作", exact=True).wait_for()
    # Provide a controlled worker response to test the actual player, save and reload.
    worker="""issue=>{
      window.Worker=class {
        terminate(){}
        postMessage({type,image}){
          image?.close();
          const box={x:.2,y:.2,width:.5,height:.5};
          const data=type==='preview'?{options:[{box,selectable:true}]}:
            type==='finish'?{marks:[3000,6500],cycles:[
              {start:1200,bottom:2100,end:3000,angle:80},
              {start:4100,bottom:5100,end:6500,angle:78,issue,at:5520}
            ]}:{ok:true};
          queueMicrotask(()=>this.onmessage({data}));
        }
      }
    }"""
    p.evaluate(worker, issue)
    p.get_by_role("button", name="分析动作", exact=True).click()
    q("#count-confirm").click()
    expect(q(".coach-found")).to_contain_text(text, timeout=16000)
    expect(q(".cue-jump")).to_have_text("回看第 2 次")
    expect(q(".count-note")).to_contain_text("已停在第 2 次动作提示处")
    assert q("dialog video").evaluate("v=>v.paused && !v.seeking && Math.abs(v.currentTime-5.52)<.025")
    assert p.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets")==0
    strip=q(".cue-transport")
    expect(strip).to_have_count(1)
    expect(q(".cue-jump")).not_to_be_visible()
    assert q("dialog video").evaluate("v=>!v.controls && v.readyState>=2")
    assert strip.locator("input").input_value()=="5520"
    assert p.evaluate("document.documentElement.scrollWidth<=innerWidth")
    if width==320:
        q("dialog video").click()
    else:
        strip.locator("button").click()
    p.wait_for_function("()=>{const v=document.querySelector('dialog video');return v.controls && !v.paused && v.currentTime>5.53}")
    expect(strip).to_have_count(0)
    q("dialog video").evaluate("v=>v.pause()")
    q(".cue-jump").click()
    expect(strip).to_have_count(1)
    strip.locator("input").fill("1500")
    expect(strip).to_have_count(0)
    assert q("dialog video").evaluate("v=>v.controls && v.paused && Math.abs(v.currentTime-1.5)<.025")
    expect(q(".count-note")).to_have_text("")
    q("#count-start").click()
    q("#count-confirm").click()
    expect(q(".coach-found")).to_contain_text(text,timeout=16000)
    assert q("dialog video").evaluate("v=>v.paused && Math.abs(v.currentTime-1.5)<.025")
    expect(q(".count-note")).to_have_text("")
    def jump():
        q(".cue-jump").click()
        p.wait_for_function("""()=>{
          const v=document.querySelector('dialog video');
          return v.paused && !v.seeking && Math.abs(v.currentTime-5.52)<.025;
        }""")
    jump()
    q("#count-apply").click()
    p.get_by_role("button", name="保存并计入训练", exact=True).click()
    expect(q(".motion-summary")).to_be_visible()
    p.reload()
    expect(q(".coach-found")).to_contain_text(text)
    def prior_cue():
        return p.evaluate("name=>CoachVoice.reminder(name, JSON.parse(localStorage.getItem(storageKey)).logs)",movement)
    assert prior_cue()==issue
    if movement=="徒手深蹲":
        def saved():
            return p.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0].entries[0]")
        def correct(amount):
            edit=q("[data-correct-result-set]").first
            edit.evaluate("el=>el.closest('details').open=true")
            edit.click()
            q("dialog [name=amount]").fill(str(amount))
            q("dialog [name=kg]").fill("12.5")
            p.get_by_role("button",name="保存更正",exact=True).click()
            expect(q("dialog[open]")).to_have_count(0)
            expect(q(".clip-linked")).to_contain_text(str(amount)+" 次")
        original=saved()
        correct(2)
        assert saved()["motionReview"]==original["motionReview"] and prior_cue()==issue
        correct(4)
        assert prior_cue() is None
        expect(q(".motion-summary")).to_have_count(0)
        correct(2)
        p.reload()
        expect(q(".clip-linked")).to_contain_text("2 次")
        assert prior_cue() is None, "Changing the count back revived the previous cue"
        assert not saved().get("motionReview")
        assert saved()["kg"]==12.5 and saved()["videoClipID"]==original["videoClipID"]
        assert saved()["returnMarksMs"]==original["returnMarksMs"]
        expect(q(".motion-summary")).to_have_count(0)
        expect(p.get_by_role("button",name="分析动作",exact=True)).to_be_visible()
        # Older builds could leave mismatched feedback attached to the set.
        p.evaluate("""review=>{
            const state=JSON.parse(localStorage.getItem(storageKey));
            const row=state.logs[0].entries[0];
            row.motionReview=review;
            row.returnMarksMs[0]+=100;
            localStorage.setItem(storageKey,JSON.stringify(state));
        }""",original["motionReview"])
        p.reload()
        analyze=p.get_by_role("button",name="分析动作",exact=True)
        expect(analyze).to_be_visible()
        assert prior_cue() is None
        expect(q(".motion-summary")).to_have_count(0)
        stale=saved()
        p.evaluate(worker, issue)
        for cancel in (True,False):
            analyze.click()
            q("#count-confirm").click()
            expect(q("#count-apply")).to_contain_text("替换",timeout=18000)
            q("#count-apply").click()
            assert prior_cue() is None and saved()==stale
            if cancel:
                p.evaluate("dialog.close()")
                expect(q("dialog[open]")).to_have_count(0)
                assert saved()==stale

        p.get_by_role("button",name="更新已关联的一组",exact=True).click()
        expect(q(".motion-summary")).to_be_visible()
        assert saved()["kg"]==12.5 and saved()["videoClipID"]==original["videoClipID"]
        assert prior_cue()==issue
        assert not errors, errors
        print("PASS set correction invalidates stale analysis, keeps weight and video")
        p.close()
        return
    assert p.evaluate("document.documentElement.scrollWidth<=innerWidth")
    jump()
    q("dialog [name=reps]").fill("4")
    p.get_by_role("button", name="更新已关联的一组", exact=True).click()
    expect(q("dialog[open]")).to_have_count(0)
    expect(q(".clip-linked")).to_contain_text("4 次")
    expect(q(".coach-found")).to_have_count(0)
    assert prior_cue() is None
    assert not errors, errors
    print("PASS", movement, issue, width, "jump, persist, invalidate")
    p.close()


def manual(browser, origin):
    for name, cue in [("杠铃卧推", "离凳"), ("传统硬拉", "小腿"), ("杠铃俯身划船", "抬胸"),
                      ("高位下拉", "后仰"), ("坐姿哑铃推举", "拱起")]:
        p = browser.new_page(viewport={"width": 320, "height": 740}, is_mobile=True)
        p.set_default_timeout(5000)
        p.goto(origin)
        p.locator("[data-action=workout]").first.click()
        p.locator("[name=exercise]").select_option(name)
        p.get_by_role("button", name="记一组", exact=True).click()
        p.get_by_role("button", name="完成训练", exact=True).click()
        p.get_by_text("下次练这个动作怎么自查", exact=True).click()
        expect(p.locator(".coach-details p")).to_contain_text(cue)
        expect(p.locator(".coach-found")).to_have_count(0)
        print("PASS self-check only", name)
        p.close()


if __name__ == "__main__":
    handler = partial(StaticFiles, directory=str(ROOT / "web/dist"))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                for case in [("徒手深蹲", "hipsFirst", "肩膀没跟上", 402),
                             ("杠铃背蹲", "hipsFirst", "肩膀没跟上", 320),
                             ("俯卧撑", "hipsLow", "低于", 320),
                             ("俯卧撑", "hipsHigh", "抬得", 402)]:
                    check(browser, f"http://127.0.0.1:{server.server_port}/", *case)
                manual(browser, f"http://127.0.0.1:{server.server_port}/")
                browser.close()
        finally:
            server.shutdown()
