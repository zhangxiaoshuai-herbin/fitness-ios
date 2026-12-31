"""Exercise the offline phone trial form, including old and camera-only records."""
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
        for (const field of ['resume','before','after','verdict','cameraCase','cameraResult','duration','processing',
                             'searchResult','searchAction','manualResult','splitResult','tempoResult','stationEnd','stationDownload',
                             'stationSwap','appWrite','appReady','appVideo','appVideoState',
                             'photoCase','photoPick','photoAction'])
            delete older[field];
        localStorage.setItem(key, JSON.stringify([older]));
    }""")
    page.reload()
    expect(q("#result")).to_contain_text("未记录 1 段")
    expect(q("#result")).not_to_contain_text("相机检查")
    expect(q("#result")).not_to_contain_text("按位置找人")
    expect(q("#timing")).to_be_hidden()
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("123")

    def add_timing(length, seconds, recognized="3"):
        choose("state", "始终是本人，计数完成")
        q("#actual").fill("3")
        q("#auto").fill(recognized)
        choose("report", "正常打开")
        q("#video").fill("0")
        choose("saved", "没有测试")
        q("#timing summary").click()
        q("#duration").fill(length)
        q("#processing").fill(seconds)
        save()

    add_timing("10", "6.5")
    add_timing("20", "15")
    add_timing("12", "")
    add_timing("15", "0")
    expect(q("#result")).to_contain_text("7 秒（2 段）")
    expect(q("#result")).to_contain_text("录像等待中位数 0 秒（4 段）")
    q("#build").fill("124")
    add_timing("25", "2.5")
    # Same build, different exercise. Keep the original count, including mistakes.
    choose("exercise", "斜轨腿举（正侧面）")
    expect(q("#legPressHint")).to_be_visible()
    add_timing("15", "9", recognized="2")
    expect(q("#exercise")).to_have_value("斜轨腿举（正侧面）")
    choose("exercise", "深蹲")
    expect(q("#legPressHint")).to_be_hidden()
    page.reload()
    result = q("#result").inner_text()
    assert "构建 123 · 深蹲\n7 秒（2 段）" in result, result
    assert "构建 124 · 深蹲\n1 秒（1 段）" in result, result
    assert "构建 124 · 斜轨腿举（正侧面）\n6 秒（1 段）" in result, result
    assert "其中次数完全一致 5 段" in result
    q("#export").click()
    feedback = q("#feedback").input_value()
    assert "斜轨腿举（正侧面） · 单人完整入镜 · 始终是本人，计数完成（实做 3 次，识别 2 次）" in feedback
    assert "分析片长（秒）10 · 本机用时（秒）6.5" in feedback
    assert "分析片长（秒）12 · 本机用时（秒）未测" in feedback
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    choose("state", "始终是本人，计数完成")
    q("#timing summary").click()
    q("#duration").fill("12")
    q("#processing").fill("4.3")
    choose("state", "跟错了人")
    expect(q("#timing")).to_be_hidden()
    expect(q("#duration")).to_have_value("")
    expect(q("#processing")).to_have_value("")
    # Neither skipping selection nor opening the camera again should enter
    # the automatic-count denominator. Preserve specific failures on export.
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("124")
    choose("source", "手机三脚架")
    q("#cameraCheck summary").click()
    for scenario, instruction, outcome in [
        ("保存后跳过选人", "稍后再选", "跳过后擅自计数或记组"),
        ("从选人页再拍一组", "无需重新调平", "下一段沿用上次选择"),
    ]:
        choose("cameraCase", scenario)
        expect(q("#cameraHint")).to_contain_text(instruction)
        if scenario == "保存后跳过选人":
            choose("exercise", "斜轨腿举（正侧面）")
            expect(q("#cameraHint")).to_contain_text("腿举侧拍计次")
            choose("exercise", "深蹲")
            expect(q("#cameraHint")).to_contain_text("选深蹲架")
        choose("cameraResult", outcome)
        choose("state", "没有做分析")
        save()
    page.reload()
    expect(q("#result")).to_contain_text("相机检查 2 次 · 异常 2 次")
    expect(q("#result")).to_contain_text("跟对本人且计数完成 6 段")
    q("#export").click()
    assert "保存后跳过选人 · 跳过后擅自计数或记组" in q("#feedback").input_value()
    assert "从选人页再拍一组 · 下一段沿用上次选择" in q("#feedback").input_value()

    # Finding a frame, choosing a person and starting the analysis are separate.
    # Only the last one can contribute to counts or latency statistics.
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("125")
    choose("source", "健身房工位")
    choose("scene", "两人交叉或遮挡")
    q("#searchCheck summary").click()
    expect(q("#searchAction")).to_be_disabled()
    choose("searchResult", "只找到旁人")
    choose("state", "没有做分析")
    expect(q("#actual")).to_be_disabled()
    expect(q("#report")).to_be_disabled()
    expect(q("#saved")).to_be_disabled()
    choose("searchAction", "自动选人")
    choose("searchResult", "没有找到")
    expect(q("#searchAction")).to_have_value("")
    q("#searchCheck summary").click()
    save()
    expect(q("#searchAction")).to_be_visible()
    expect(q("#result")).not_to_contain_text("按位置找人")
    choose("source", "导入录像")
    expect(q("#searchResult")).to_have_value("")
    expect(q("#state")).to_have_value("")
    expect(q("#report")).to_be_enabled()
    for outcome, action in [
        ("找到本人所在画面", "没点选，也没入队"),
        ("只找到旁人", "自动选人并入队"),
        ("没有找到", "没能验证"),
        ("取消或返回原处", "自动入队"),
        ("找到本人所在画面", "点了自己却选中旁人"),
    ]:
        choose("searchResult", outcome)
        choose("searchAction", action)
        choose("state", "没有做分析")
        save()
        expect(q("#searchResult")).to_have_value("")
    expect(q("#result")).to_contain_text("实测 7 段，跟对本人且计数完成 6 段")
    expect(q("#result")).to_contain_text("录像等待中位数 0 秒（6 段）")
    expect(q("#result")).to_contain_text("相机检查 2 次 · 异常 2 次")
    choose("searchResult", "找到本人所在画面")
    choose("searchAction", "我手动点选，未自动入队")
    add_timing("10", "2")
    page.reload()
    summary = q("#result").inner_text()
    assert "实测 8 段，跟对本人且计数完成 7 段" in summary
    assert "按位置找人 6 次" in summary
    assert "找到本人所在画面 3 次 · 只找到旁人 1 次" in summary
    assert "点了自己却选中旁人 1 次" in summary
    assert "手动点选 1 次 · 未点选未入队 1 次" in summary
    assert "自动选人 1 次 · 自动入队 2 次" in summary
    assert "没能验证选人或入队 1 次" in summary
    q("#export").click()
    feedback = q("#feedback").input_value()
    assert "按位置找人 · 取消或返回原处 · 自动入队" in feedback
    assert "按位置找人 · 找到本人所在画面 · 我手动点选，未自动入队" in feedback
    assert "按位置找人 · 只找到旁人 · 自动选人并入队" in feedback
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    # A single trial sheet containing only a search should stand on its own.
    page.evaluate("""() => {
        const key = 'fitness.qa.trial.v1';
        const row = JSON.parse(localStorage.getItem(key)).find(r => r.searchResult);
        localStorage.setItem(key, JSON.stringify([row]));
    }""")
    page.reload()
    expect(q("#result")).to_contain_text("按位置找人 1 次")
    expect(q("#result")).not_to_contain_text("计数完成")
    expect(q("#result")).not_to_contain_text("相机检查")
    q("#export").click()
    assert "报告等待" not in q("#feedback").input_value()
    assert "重启复查" not in q("#feedback").input_value()
    q("#list button").click()
    expect(q("#result")).to_contain_text("还没录入实测结果")
    assert not errors, errors
    context.close()


def check_build_filter(browser, width):
    """Exercise filtering in its own sheet, mixing records from two builds."""
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator
    selector, items = q("#buildFilter"), q("#list li")
    review, summary = q("#reviewList"), q("#result")
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")

    def record(build, exercise, state, *, mismatch=False, search=False):
        q("#build").fill(build)
        q("#exercise").select_option(label=exercise)
        if search:
            q("#searchCheck summary").click()
            q("#searchResult").select_option(label="找到本人所在画面")
            q("#searchAction").select_option(label="点了自己却选中旁人")
        q("#state").select_option(label=state)
        if state == "始终是本人，计数完成":
            q("#actual").fill("6")
            q("#auto").fill("4" if mismatch else "6")
        if state != "没有做分析":
            q("#report").select_option(label="卡住或闪退" if mismatch else "正常打开")
            q("#saved").select_option(label="多记或重复记组" if mismatch else "次数、重量和组数都正确")
        q("button[type=submit]").click()

    def export():
        q("#export").click()
        return q("#feedback").input_value()

    coverage = q("#coverageTitle")
    expect(coverage).to_contain_text("0 / 15")
    # The shorter build number is a prefix of the other. Match whole IDs.
    record("123", "深蹲", "始终是本人，计数完成")
    expect(selector).to_be_hidden()
    expect(review).to_be_hidden()
    expect(coverage).to_contain_text("1 / 15")
    q("#scene").select_option(label="两人交叉或遮挡")
    record("1234", "卧推", "跟错了人")
    q("#scene").select_option(label="旁人经过，没有遮挡")
    record("123", "高位下拉", "目标不清，暂停待核对")
    record("1234", "俯卧撑", "始终是本人，计数完成", mismatch=True)
    record("1234", "斜轨腿举（正侧面）", "没有做分析", search=True)
    page.reload()
    expect(selector).to_be_visible()
    expect(selector).to_have_value("")
    expect(items).to_have_count(5)
    expect(coverage).to_contain_text("请先选择一个构建")
    coverage.click()
    expect(q("#coverageGrid")).to_be_hidden()
    expect(review).to_be_visible()
    expect(review.locator("a")).to_have_count(3)
    for issue in ("跟错了人", "次数不一致", "报告打不开", "重启后记组有误", "点了自己却选中旁人"):
        expect(review).to_contain_text(issue)
    expect(review).not_to_contain_text("高位下拉")
    expect(review).not_to_contain_text("深蹲")

    selector.select_option(value="123")
    expect(items).to_have_count(2)
    expect(q("#list")).not_to_contain_text("构建 1234")
    expect(summary).to_contain_text("实测 2 段，跟对本人且计数完成 1 段")
    expect(summary).to_contain_text("中断 1 段 · 跟错人 0 段")
    expect(summary).not_to_contain_text("按位置找人")
    expect(review).to_be_hidden()
    expect(coverage).to_contain_text("2 / 15")
    expect(q("#coverageGrid")).to_be_visible()
    expect(q("#coverageRows tr").nth(2).locator("td").nth(1)).to_have_text("1")
    expect(q("#coverageRows .flagged")).to_have_count(0)
    clean = export()
    assert "手机三脚架 · 2 / 15" in clean
    assert "目标不清，暂停待核对" in clean and "构建 1234" not in clean
    assert "点了自己却选中旁人" not in clean and "俯卧撑" not in clean

    selector.select_option(value="1234")
    expect(q("#feedback")).to_have_value("")
    expect(items).to_have_count(3)
    expect(coverage).to_contain_text("2 / 15")
    expect(q("#coverageRows .flagged")).to_have_count(2)
    expect(q("#coverageRows tr").nth(1).locator("td").nth(2)).to_contain_text("1 段复查")
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    # Camera-only trials, failures before shooting, imports and other equipment
    # cannot fill the gaps in real phone coverage. Repeats increase only the sample size.
    assert page.evaluate("""() => {
        const r=selection().find(r=>r.exercise==="卧推");
        const other={...r,exercise:"深蹲"};
        const report=fieldCoverage([r,r,{...other,state:choice("state",6)},
          {...other,state:choice("state",5)},{...other,source:choice("source",3)},
          {...other,source:choice("source",1)},{...other,source:choice("source",2)},
          {...other,exercise:choice("exercise",4)},{...other,scene:choice("scene",4)}]);
        return report.count.startsWith("1 / 15") && report.matrix[1][2].total===2 &&
          report.matrix[1][2].review===2;
    }""")
    expect(q("#list")).not_to_contain_text("高位下拉")
    expect(summary).to_contain_text("中断 0 段 · 跟错人 1 段")
    expect(summary).to_contain_text("按位置找人 1 次")
    expect(review).to_be_visible()
    # A single trial can have several issues. Its link must still lead to its
    # own source row, which moved from fourth to second after filtering.
    expect(review.locator("a")).to_have_count(3)
    mismatch_link = review.locator("a").filter(has_text="次数不一致")
    expect(mismatch_link).to_contain_text("报告打不开")
    expect(mismatch_link).to_contain_text("重启后记组有误")
    mismatch_link.click()
    expect(q("#list li:target")).to_contain_text("俯卧撑")
    expect(q("#list li:target")).to_contain_text("构建 1234")
    issues = export()
    assert "构建 1234" in issues and "构建 123 ·" not in issues
    assert "斜轨腿举" in issues and "目标不清，暂停待核对" not in issues
    assert issues.count("需复查 ·") == 3 and "重启后记组有误" in issues
    assert page.evaluate("document.body.scrollWidth <= innerWidth")

    # The selected rows are not at indexes 0, 1 and 2 in persistent storage.
    for exercise, remaining in [("卧推", 2), ("俯卧撑", 1), ("斜轨腿举", 0)]:
        items.filter(has_text=exercise).locator("button").click()
        if remaining:
            expect(selector).to_have_value("1234")
            expect(items).to_have_count(remaining)
            expect(review).not_to_contain_text(exercise)
            assert exercise not in export()
    expect(selector).to_be_hidden()
    expect(review).to_be_hidden()
    expect(items).to_have_count(2)
    expect(q("#list")).to_contain_text("高位下拉")
    expect(q("#list")).to_contain_text("深蹲")
    expect(summary).to_contain_text("中断 1 段 · 跟错人 0 段")
    page.reload()
    expect(items).to_have_count(2)
    assert "构建 1234" not in export()

    # Cancelling a filtered clear preserves the selection and all records.
    # Accepting it removes the selected build only, including after reopening.
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")
    record("124", "卧推", "跟错了人")
    record("124", "俯卧撑", "始终是本人，计数完成")
    selector.select_option(value="124")
    expect(q("#clear")).to_have_text("清空这版记录")
    before = export()
    prompts = []

    def answer(dialog, confirmed):
        prompts.append(dialog.message)
        dialog.accept() if confirmed else dialog.dismiss()

    page.once("dialog", lambda dialog: answer(dialog, False))
    q("#clear").click()
    assert len(prompts) == 1 and "构建 124" in prompts[0] and "2 条" in prompts[0]
    expect(selector).to_have_value("124")
    expect(items).to_have_count(2)
    assert export() == before
    selector.select_option(value="")
    expect(items).to_have_count(4)
    selector.select_option(value="124")
    page.once("dialog", lambda dialog: answer(dialog, True))
    q("#clear").click()
    assert prompts == [prompts[0], prompts[0]]
    expect(q("#feedback")).to_have_value("")
    expect(selector).to_be_hidden()
    expect(review).to_be_hidden()
    expect(items).to_have_count(2)
    expect(q("#clear")).to_have_text("清空这轮记录")
    page.reload()
    expect(items).to_have_count(2)
    remaining = export()
    assert "深蹲" in remaining and "高位下拉" in remaining and "构建 124" not in remaining
    # No extra form fields. Separate uninterrupted solo camera scenes from
    # other people crossing, imports and unprocessed setup-only recordings.
    assert "单人深蹲 1 段，其中中断 0 段" in remaining
    q("#model").select_option(label="Android 手机")
    q("#androidModel").fill("Pixel 8")
    q("#os").fill("15")
    q("#scene").select_option(label="单人完整入镜")
    record("116", "徒手深蹲", "目标不清，暂停待核对")
    selector.select_option(value="116")
    expect(summary).to_contain_text("单人深蹲 1 段，其中中断 1 段")
    expect(review).to_contain_text("单人深蹲中断")
    q("#scene").select_option(label="两人交叉或遮挡")
    record("116", "深蹲", "目标不清，暂停待核对")
    q("#scene").select_option(label="单人完整入镜")
    q("#cameraCheck summary").click()
    q("#cameraCase").select_option(label="原机位连拍")
    q("#cameraResult").select_option(label="符合预期")
    record("116", "深蹲", "没有做分析")
    q("#source").select_option(label="导入录像")
    record("116", "深蹲", "目标不清，暂停待核对")
    selector.select_option(value="116")
    expect(review.locator("a")).to_have_count(1)
    expect(summary).to_contain_text("单人深蹲 1 段，其中中断 1 段")
    assert export().count("单人深蹲中断，请回看停在哪一秒")==1
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    assert not errors, errors
    context.close()


def check_review_timing(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(5000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(TRIAL.as_uri())
    q = page.locator
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("180")
    expect(q("#replayCheck")).to_be_hidden()

    def prepare():
        q("#state").select_option(label="始终是本人，计数完成")
        q("#actual").fill("3")
        q("#auto").fill("3")
        q("#report").select_option(label="正常打开")
        q("#delay").fill("1")
        q("#video").fill("6")
        q("#saved").select_option(label="次数、重量和组数都正确")
        q("#replayCheck > summary").click()
        expect(q("#pairResult")).to_have_value("")
        expect(q("#cueResult")).to_have_value("")

    def store_row():
        q("button[type=submit]").click()
        expect(q("#replayCheck")).to_be_hidden()

    prepare()
    q("#pairResult").select_option(index=1)
    q("#pairDelay").fill("0")
    q("#cueResult").select_option(index=1)
    store_row()
    prepare()
    q("#pairResult").select_option(index=1)
    q("#pairDelay").fill("2.5")
    store_row()
    prepare()
    q("#pairResult").select_option(index=1)
    q("#pairDelay").fill("999")
    q("#pairResult").select_option(index=2)
    expect(q("#pairDelay")).to_be_disabled()
    expect(q("#pairDelay")).to_have_value("")
    q("#cueResult").select_option(index=3)
    store_row()
    prepare()
    q("#pairResult").select_option(index=1)
    store_row()
    expect(q("#result")).to_contain_text("两次对照 · 首次打开 3/4 段")
    expect(q("#result")).to_contain_text("对照等待中位数 1.25 秒（2 段）")
    expect(q("#result")).to_contain_text("报告等待中位数 1 秒（4 段）")
    expect(q("#result")).to_contain_text("录像等待中位数 6 秒（4 段）")
    expect(q("#result")).to_contain_text("练前提醒 · 异常 1/2 段")
    expect(q("#issueLinks a")).to_have_count(1)
    expect(q("#reviewList")).to_contain_text("点了还停在报告页")
    expect(q("#reviewList")).to_contain_text("提醒串到了其他动作")
    q("#build").fill("181")
    prepare()
    q("#pairResult").select_option(index=1)
    q("#pairDelay").fill("10")
    q("#cueResult").select_option(index=3)
    q("#report").select_option(label="没有测试")
    expect(q("#pairDelay")).to_have_value("")
    expect(q("#cueResult")).to_have_value("")
    q("#report").select_option(label="正常打开")
    q("#replayCheck > summary").click()
    q("#pairResult").select_option(index=5)
    store_row()
    page.reload()
    q("#buildFilter").select_option("181")
    expect(q("#result")).to_contain_text("未测打开情况 · 无可比动作 1 段")
    expect(q("#result")).not_to_contain_text("对照等待中位数")
    expect(q("#reviewList")).to_be_hidden()
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("181")
    prepare()
    q("#pairResult").select_option(label="符合条件但没有入口")
    store_row()
    expect(q("#result")).to_contain_text("首次打开 0/1 段 · 无可比动作 1 段")
    expect(q("#reviewList")).to_contain_text("符合条件但没有入口")
    expect(q("#result")).not_to_contain_text("对照等待中位数")
    q("#buildFilter").select_option("180")
    q("#export").click()
    feedback = q("#feedback").input_value()
    assert "对照等待中位数 1.25 秒（2 段）" in feedback and "等待 0 秒" in feedback
    assert "提醒串到了其他动作" in feedback and "999" not in feedback
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    assert not errors, errors
    context.close()


def check_manual_and_split(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(5000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("201")
    q("#state").select_option(index=1)
    q("#actual").fill("99")
    q("#auto").fill("98")
    q("#report").select_option(index=1)
    q("#delay").fill("98")
    q("#replayCheck > summary").click()
    q("#splitResult").select_option(index=3)
    expect(q("#tempoCheck")).to_be_hidden()
    q("#exercise").select_option(label="徒手深蹲（仅录像）")
    expect(q("#manualGuide")).to_contain_text("四角虚线")
    for field in ("state", "auto", "actual", "report", "saved", "splitResult"):
        expect(q("#" + field)).to_be_disabled()
        expect(q("#" + field)).to_be_hidden()
    expect(q("#splitResult")).to_have_value("")
    expect(q("#actual")).to_have_value("")
    q("button[type=submit]").click()
    expect(q("#list li")).to_have_count(0)
    q("#manualResult").select_option(index=3)
    q("#source").select_option(label="导入录像")
    expect(q("#manualResult")).to_have_value("")
    expect(q("#manualGuide")).to_contain_text("导入录像")
    q("#source").select_option(label="手机三脚架")
    for index in (1, 2, 8):
        q("#manualResult").select_option(index=index)
        q("button[type=submit]").click()
        expect(q("#manualResult")).to_have_value("")
    expect(q("#result")).to_contain_text("徒手深蹲仅录像 · 正常 1 段 · 异常 1 段 · 没能验证 1 段")
    expect(q("#result")).not_to_contain_text("计数完成")
    expect(q("#issueLinks a")).to_have_count(1)
    expect(q("#issueLinks")).to_contain_text("误用杠铃深蹲或深蹲架")
    expect(q("#coverageTitle")).to_contain_text("0 / 15")
    q("#exercise").select_option(label="深蹲")
    expect(q("#state")).to_be_enabled()
    expect(q("#state")).to_have_value("")
    expect(q("#report")).to_have_value("")
    q("#build").fill("202")
    for index in (1, 2, 4, 7):
        q("#state").select_option(index=1)
        q("#actual").fill("3")
        q("#auto").fill("3")
        q("#report").select_option(index=1)
        q("#saved").select_option(index=1)
        q("#replayCheck > summary").click()
        expect(q("#splitResult")).to_have_value("")
        q("#splitResult").select_option(index=index)
        expect(q("#tempoResult")).to_have_value("")
        if index == 1:
            expect(q("#tempoCheck details p")).not_to_be_visible()
            q("#tempoCheck summary").click()
            expect(q("#tempoCheck details p")).to_be_visible()
            q("#tempoResult").select_option(index=3)
            q("#actual").fill("1")
            expect(q("#tempoCheck")).to_be_hidden()
            expect(q("#tempoResult")).to_have_value("")
            q("#auto").fill("1")
            expect(q("#tempoResult")).to_be_disabled()
            q("#actual").fill("3")
            q("#auto").fill("3")
            expect(q("#tempoCheck details p")).not_to_be_visible()
            q("#tempoResult").select_option(index=2)
            q("#report").select_option(index=2)
            expect(q("#splitResult")).to_have_value("")
            q("#report").select_option(index=1)
            q("#replayCheck > summary").click()
            q("#splitResult").select_option(index=index)
            expect(q("#tempoResult")).to_have_value("")
        q("#tempoResult").select_option(index={1:1,2:5,4:3,7:2}[index])
        q("button[type=submit]").click()
    page.reload()
    expect(q("#list li")).to_have_count(7)
    expect(q("#issueLinks a")).to_have_count(3)
    expect(q("#result")).to_contain_text("节奏读数 · 分清 1 段 · 易混淆 1 段 · 提示矛盾 1 段 · 未同时显示 1 段")
    assert page.evaluate("""() => {
      const row = rows.find(r=>r.tempoResult);
      return validRow(row) && !validRow({...row,auto:1}) && !validRow({...row,tempoResult:"其他"});
    }""")
    expect(q("#result")).to_contain_text("实测 4 段，跟对本人且计数完成 4 段")
    expect(q("#result")).to_contain_text("切换正常 1 段 · 仅整次（符合预期）1 段")
    expect(q("#result")).to_contain_text("分段异常 1 段 · 无法判断 1 段")
    expect(q("#list")).to_contain_text("原名可回看")
    expect(q("#list")).to_contain_text("切换后仍播原片段")
    q("#export").click()
    text = q("#feedback").input_value()
    assert "需复查 · 节奏读数 · 同一组对照在两页的快慢提示不一致" in text
    assert "分段慢放 · 切换后仍播原片段" in text
    assert "需复查 · 节奏读数 · 把回位间隔当成了单次用时" in text
    assert "不满足分段条件，只有整次回放" in text
    assert "徒手深蹲（仅录像）" in text and "误用杠铃深蹲或深蹲架" in text
    assert "99" not in text and "98" not in text
    q("#buildFilter").select_option("201")
    q("#export").click()
    text = q("#feedback").input_value()
    assert "未做动作分析 3 次" in text and "计数完成" not in text and "分段慢放" not in text
    assert "节奏读数" not in text
    q("#buildFilter").select_option("202")
    expect(q("#coverageTitle")).to_contain_text("1 / 15")
    expect(q("#issueLinks a")).to_have_count(2)
    expect(q("#result")).not_to_contain_text("徒手深蹲")
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    assert not errors, errors
    context.close()


def check_station_and_wait(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(5000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator
    q("#model").select_option(label="iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("301")

    def save():
        q("button[type=submit]").click()
        expect(q("#error")).to_have_text("")
        expect(q("#state")).to_have_value("")

    expect(q("#stationCheck")).to_be_hidden()
    q("#source").select_option(label="健身房工位")
    q("#stationCheck summary").click()
    q("#stationEnd").select_option(index=1)
    q("#stationDownload").select_option(index=1)
    q("#stationSwap").select_option(index=1)
    q("#scene").select_option(index=1)
    expect(q("#stationSwap")).to_have_value("已换码，两台手机只看到自己这一组")
    expect(q("#state")).to_have_value("没有做分析")
    expect(q("#report")).to_be_hidden()
    save()
    q("#stationDownload").select_option(index=3)
    q("#stationEnd").select_option(index=3)
    expect(q("#stationDownload")).to_be_disabled()
    expect(q("#stationDownload")).to_have_value("")
    save()
    q("#source").select_option(label="自购设备")
    q("#stationEnd").select_option(index=2)
    q("#stationDownload").select_option(index=2)
    q("#stationSwap").select_option(label="旧手机看到下一组")
    save()
    q("#stationEnd").select_option(label="取景超过 90 秒还能开拍")
    save()
    expect(q("#result")).to_contain_text("扫码交接 4 次 · 待复查 2 次")
    expect(q("#result")).not_to_contain_text("计数完成")
    expect(q("#issueLinks a")).to_have_count(2)
    expect(q("#issueLinks")).to_contain_text("旧手机看到下一组")
    expect(q("#issueLinks")).to_contain_text("找不到下载或打不开")
    expect(q("#issueLinks")).to_contain_text("取景超过 90 秒还能开拍")
    q("#stationSwap").select_option(index=3)
    q("#source").select_option(label="健身房工位")
    expect(q("#state")).to_have_value("")
    expect(q("#stationSwap")).to_have_value("")
    q("#source").select_option(label="手机三脚架")
    expect(q("#stationCheck")).to_be_hidden()

    q("#build").fill("302")
    for index in range(4):
        q("#state").select_option(index=1)
        q("#actual").fill("3")
        q("#auto").fill("3")
        q("#report").select_option(index=1)
        q("#saved").select_option(index=4)
        q("#delay").fill("2")
        q("#video").fill("9")
        q("#appWaitCheck summary").click()
        for field in ("appWrite", "appReady", "appVideo", "appVideoState"):
            expect(q("#" + field)).to_have_value("")
        if index == 0:
            q("#appWrite").fill("0")
            q("#appReady").fill("0.03")
            q("#appVideo").fill("4.82")
        else:
            q("#appVideo").fill("999")
            q("#appVideoState").select_option(index=index)
            expect(q("#appVideo")).to_have_value("")
            expect(q("#appVideo")).to_be_disabled()
        save()
    page.reload()
    expect(q("#list li")).to_have_count(8)
    expect(q("#result")).to_contain_text("实测 4 段，跟对本人且计数完成 4 段")
    expect(q("#result")).to_contain_text("手动报告等待中位数 2 秒（4 段）")
    expect(q("#result")).to_contain_text("手动录像等待中位数 9 秒（4 段）")
    expect(q("#result")).to_contain_text("训练记录已保存 · 不到 0.01 秒 1 条")
    expect(q("#result")).to_contain_text("训练摘要就绪 · 有明确秒数的中位数 0.03 秒（1 条）")
    expect(q("#result")).to_contain_text("录像结果保存（含排队） · 有明确秒数的中位数 4.82 秒（1 条）")
    expect(q("#result")).to_contain_text("结束时可看 1/4 段 · 结束后才出结果 1 段")
    expect(q("#result")).to_contain_text("仍在等 1 段 · 计时中断 1 段")
    expect(q("#result")).to_contain_text("有明确秒数的 1 段，等待中位数 4.82 秒")
    # No implied zero for missing values, and no pooling across device, build or exercise.
    assert page.evaluate("""() => {
        const base=rows.find(r=>r.appVideo===4.82);
        const times=[10,3,4,5,6,7,8,9,2,100,0,null].map(appVideo=>({...base,appVideo}));
        const others=[{model:'iPhone Air'},{os:'26.3'},{build:'303'},{source:'健身房工位'},
            {exercise:'卧推'}].map(change=>({...base,...change,appVideo:null,appVideoState:choice('appVideoState',1)}));
        const out=readyAtFinish([...times,...others]);
        return out.includes("结束时可看 0/11 段 · 结束后才出结果 11 段") &&
            out.includes("等待不足 0.01 秒 1 段") &&
            out.some(line=>line.includes("中位数 6.5 秒 · 90% 在 10 秒内")) &&
            out.filter(line=>line.includes("结束时可看 1/1 段")).length===5 &&
            !readyAtFinish(times.slice(0,9)).some(line=>line.includes("90%")) &&
            readyAtFinish([{...base,appVideo:null}]).length===0;
    }""")
    for status in ("结束时已有结果", "还在等结果", "未测完"):
        expect(q("#result")).to_contain_text(status + " 1 段")
    q("#buildFilter").select_option("301")
    expect(q("#coverageTitle")).to_contain_text("0 / 15")
    expect(q("#issueLinks a")).to_have_count(2)
    q("#export").click()
    text = q("#feedback").input_value()
    assert "扫码交接 4 次 · 待复查 2 次" in text and "未做动作分析 4 次" in text
    assert "点停止后断开" in text and "取景 90 秒未开拍，已断开" in text
    assert "录满 3 分钟自动断开" in text and "旧手机看到下一组" in text
    assert "报告等待" not in text and "App 计时" not in text and "下载的片段不对" not in text
    q("#buildFilter").select_option("302")
    expect(q("#reviewList")).to_be_hidden()
    expect(q("#coverageTitle")).to_contain_text("1 / 15")
    q("#export").click()
    text = q("#feedback").input_value()
    assert "手动报告等待（秒）2" in text and "手动录像等待（秒）9" in text
    assert "训练记录已保存 不到 0.01 秒" in text and "训练摘要就绪 0.03 秒" in text
    assert "录像结果保存（含排队） 4.82 秒" in text and "录像 · 未测完" in text
    assert "结束时可看 1/4 段" in text and "仍在等 1 段" in text
    assert "扫码交接" not in text and "999" not in text
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    assert not errors, errors
    context.close()


def check_photo_lock(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(5000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator

    def choose(field, text):
        q("#" + field).select_option(label=text)

    def save():
        q("button[type=submit]").click()
        expect(q("#error")).to_have_text("")
        for field in ("photoCase", "photoPick", "photoAction", "state"):
            expect(q("#" + field)).to_have_value("")

    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("710")
    q("#photoCheck summary").click()
    expect(q("#photoCheck")).to_contain_text("拍照锁定本人")
    expect(q("#photoCheck")).to_contain_text("是我，加入分析队列")
    expect(q("#photoCheck")).to_contain_text("确认锁定不等于同意分析")
    expect(q("#photoAnswers")).to_be_hidden()
    choose("photoCase", "单人首次选人")
    expect(q("#photoHint")).to_contain_text("自行入队")
    choose("state", "没有做分析")
    q("#photoCheck summary").click()
    q("button[type=submit]").click()
    expect(q("#photoPick")).to_be_visible()
    expect(q("#list li")).to_have_count(0)
    choose("photoPick", "绿框建议本人")
    q("button[type=submit]").click()
    expect(q("#list li")).to_have_count(0)
    choose("photoAction", "没点确认，未入队或分析")
    choose("photoCase", "两人交换站位")
    for field in ("photoPick", "photoAction"):
        expect(q("#" + field)).to_have_value("")
    choose("photoPick", "绿框建议本人")
    choose("photoAction", "点确认后才入队或分析")
    choose("exercise", "徒手深蹲（仅录像）")
    expect(q("#photoCheck")).to_be_hidden()
    for field in ("photoCase", "photoPick", "photoAction"):
        expect(q("#" + field)).to_be_disabled()
        expect(q("#" + field)).to_have_value("")
    choose("exercise", "深蹲")
    expect(q("#state")).to_have_value("")
    choose("photoCase", "核对后手动解除")
    choose("photoPick", "解除后仍显示锁定")
    choose("source", "自购设备")
    expect(q("#photoCase")).to_have_value("")
    expect(q("#photoPick")).to_have_value("")
    choose("source", "手机三脚架")

    def check_only(scenario, suggestion, action="没点确认，未入队或分析"):
        choose("photoCase", scenario)
        choose("photoPick", suggestion)
        choose("photoAction", action)
        choose("state", "没有做分析")
        expect(q("#actual")).to_be_disabled()
        expect(q("#report")).to_be_disabled()
        save()

    check_only("单人首次选人", "绿框建议本人")
    for scenario in ["同装双人同框", "全程靠近或重叠", "本人离场", "核对后手动解除", "结束训练再开一场",
                     "单独拍摄后关闭页面", "完全退出再打开", "拍照后取消锁定", "锁定前已保存的录像",
                     "中断后接续", "已有结果重新分析"]:
        check_only(scenario, "没有建议，等待手选")
    check_only("单人首次选人", "没能锁定，提示重拍", "没能验证")
    expect(q("#result")).to_contain_text("拍照锁定 13 次 · 待复查 0 次")
    expect(q("#result")).to_contain_text("未做动作分析 13 次")
    expect(q("#result")).not_to_contain_text("按位置找人")
    expect(q("#result")).not_to_contain_text("计数完成")
    expect(q("#coverageTitle")).to_contain_text("0 / 15")
    expect(q("#reviewList")).to_be_hidden()
    choose("scene", "旁人经过，没有遮挡")
    choose("photoCase", "两人交换站位")
    choose("photoPick", "绿框建议本人")
    choose("photoAction", "点确认后才入队或分析")
    choose("state", "始终是本人，计数完成")
    q("#actual").fill("3")
    q("#auto").fill("3")
    choose("report", "正常打开")
    choose("saved", "没有测试")
    save()
    expect(q("#coverageTitle")).to_contain_text("1 / 15")
    expect(q("#reviewList")).to_be_hidden()

    q("#build").fill("711")
    check_only("本人离场", "绿框误选旁人", "未确认就入队或分析")
    check_only("核对后手动解除", "解除后仍显示锁定")
    check_only("同装双人同框", "绿框建议本人")
    check_only("中断后接续", "绿框建议本人")
    check_only("已有结果重新分析", "绿框建议本人")
    check_only("拍照后取消锁定", "未确认照片就锁定", "未确认就记组")
    check_only("单人首次选人", "绿框建议本人", "点确认后没有响应")
    # A suggestion is normal for the first photo match only. A location search
    # still requires manual selection and must never silently enqueue anything.
    q("#searchCheck summary").click()
    choose("searchResult", "找到本人所在画面")
    choose("searchAction", "自动选人")
    choose("state", "没有做分析")
    save()
    page.reload()
    expect(q("#list li")).to_have_count(22)
    q("#buildFilter").select_option("711")
    expect(q("#result")).to_contain_text("拍照锁定 7 次 · 待复查 7 次")
    expect(q("#result")).to_contain_text("绿框误选旁人 1 次 · 应手选却仍给出建议 3 次")
    expect(q("#result")).to_contain_text("未确认就入队或分析 1 次 · 未确认就记组 1 次")
    expect(q("#result")).to_contain_text("按位置找人 1 次")
    expect(q("#result")).to_contain_text("自动选人 1 次 · 自动入队 0 次")
    expect(q("#issueLinks a")).to_have_count(8)
    for problem in ["本人离场 · 绿框误选旁人", "本人离场 · 未确认就入队或分析", "解除后仍显示锁定",
                    "中断后接续 · 应手选却仍给出建议", "未确认照片就锁定", "未确认就记组", "点确认后没有响应"]:
        expect(q("#issueLinks")).to_contain_text(problem)
    q("#export").click()
    bad = q("#feedback").input_value()
    assert "按位置找人 · 找到本人所在画面 · 自动选人" in bad
    assert "拍照锁定 · 本人离场 · 绿框误选旁人 · 未确认就入队或分析" in bad
    assert "构建 710" not in bad
    q("#buildFilter").select_option("710")
    expect(q("#feedback")).to_have_value("")
    expect(q("#reviewList")).to_be_hidden()
    expect(q("#result")).to_contain_text("实测 1 段，跟对本人且计数完成 1 段")
    expect(q("#result")).to_contain_text("首次建议本人 2 次 · 等待手选 11 次 · 提示重拍 1 次")
    expect(q("#result")).to_contain_text("确认后才入队或分析 1 次 · 有项目没能验证 1 次")
    q("#export").click()
    good = q("#feedback").input_value()
    assert "按位置找人" not in good and "构建 711" not in good and "需复查" not in good
    assert "拍照锁定 · 两人交换站位 · 绿框建议本人 · 点确认后才入队或分析" in good
    assert page.evaluate("document.body.scrollWidth <= innerWidth")
    assert q("#photoCheck :is(input,textarea):not(#directWait)").count() == 0
    expect(q("#directWait")).to_be_disabled()
    # Test the explicit stop action separately from saving without analysis.
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("710")
    if not q("#photoCase").is_visible():
        q("#photoCheck summary").click()
    for scenario in ["单人结束并分析", "空镜后结束并分析", "开头多人结束并分析"]:
        choose("photoCase", scenario)
        choose("photoPick", "直接分析了本人")
        choose("photoAction", "点结束并分析后直接入队")
        choose("state", "始终是本人，计数完成")
        q("#actual").fill("3")
        q("#auto").fill("3")
        choose("report", "正常打开")
        choose("saved", "没有测试")
        if scenario.startswith("开头多人"):
            expect(q("#directWait")).to_be_disabled()
        else:
            q("#directWait").fill("12.5")
        save()
    expect(q("#result")).to_contain_text("结束后直接分析本人 2 次")
    expect(q("#result")).to_contain_text("停录到次数 · 单人结束并分析")
    expect(q("#result")).to_contain_text("中位数 12.5 秒")
    q("#export").click()
    assert "开头多人结束并分析 · 不应跳过选人确认" in q("#feedback").input_value()
    assert page.evaluate("""() => {
      const row={source:"手机三脚架",photoCase:"单人结束并分析",photoPick:"直接分析了本人",photoAction:"点结束并分析后直接入队"};
      return photoIssues(row).length===0 && photoIssues({...row,source:"自购设备"}).length>0 &&
        photoIssues({...row,photoPick:"直接分析了旁人"}).length>0 &&
        photoIssues({...row,photoAction:"未确认就记组"}).length>0;
    }""")
    # Do not echo free-form or partial fields from a modified local store.
    page.evaluate("""() => {
        const key='fitness.qa.trial.v1', rows=JSON.parse(localStorage.getItem(key));
        const clean=rows[0];
        localStorage.setItem(key, JSON.stringify([clean, {...clean, photoCase:'私密备注'},
            {...clean, photoPick:null}, {...clean, photoAction:'data:image/png;不应导出'}]));
    }""")
    page.reload()
    expect(q("#list li")).to_have_count(1)
    q("#export").click()
    feedback = q("#feedback").input_value()
    assert "私密备注" not in feedback and "data:image" not in feedback
    assert not errors, errors
    context.close()


def check_consecutive_and_voice(browser, width):
    context = browser.new_context(viewport={"width": width, "height": 844}, is_mobile=True,
                                  has_touch=True, locale="zh-CN", offline=True)
    page = context.new_page()
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    page.on("request", lambda req: errors.append(req.url) if not req.url.startswith("file:") else None)
    page.goto(TRIAL.as_uri())
    q = page.locator
    def choose(name, value):
        q("#" + name).select_option(label=value)
    def save():
        choose("state", "没有做分析")
        q("button[type=submit]").click()
        expect(q("#error")).to_be_empty()
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("98")
    choose("exercise", "徒手深蹲")
    expect(q("#manualCheck")).to_be_hidden()
    expect(q("#auto")).to_be_disabled()
    q("#cameraCheck summary").click()
    q("#voiceCheck summary").click()
    choose("cameraCase", "锁定后首组")
    choose("cameraResult", "符合预期")
    q("#pickerWait").fill("1.6")
    choose("voiceRoute", "蓝牙耳机")
    choose("voiceMode", "全程提示")
    choose("voiceResult", "回位后提醒准确")
    q("#voiceWait").fill("0.4")
    assert page.evaluate("document.body.scrollWidth<=innerWidth")
    save()
    expect(q("#result")).to_contain_text("中位数 1.6 秒")
    expect(q("#result")).to_contain_text("中位数 0.4 秒")
    expect(q("#result")).to_contain_text("不足 10 段")
    expect(q("#voiceWait")).to_have_value("")
    choose("cameraCase", "锁定后再拍")
    choose("cameraResult", "符合预期")
    q("#pickerWait").fill("0.7")
    choose("voiceRoute", "有线耳机")
    choose("voiceMode", "只在组间")
    expect(q("#voiceResult option").nth(1)).to_be_disabled()
    choose("voiceResult", "意外外放")
    save()
    choose("cameraCase", "解除后再拍")
    choose("cameraResult", "选人页卡住")
    expect(q("#pickerWait")).to_be_disabled()
    choose("voiceRoute", "未接耳机")
    expect(q("#voiceMode")).to_have_value("尝试开启")
    choose("voiceResult", "未连接时拒绝播放")
    save()
    expect(q("#reviewList")).to_contain_text("选人页卡住")
    expect(q("#reviewList")).to_contain_text("意外外放")
    choose("voiceRoute", "蓝牙耳机")
    choose("voiceMode", "全程提示")
    choose("voiceResult", "跟错人仍在提醒")
    choose("exercise", "卧推")
    expect(q("#voiceCheck")).to_be_hidden()
    expect(q("#voiceResult")).to_have_value("")
    choose("exercise", "徒手深蹲")
    choose("source", "健身房工位")
    expect(q("#voiceCheck")).to_be_hidden()
    expect(q("#cameraCheck")).to_be_hidden()
    page.reload()
    expect(q("#list li")).to_have_count(3)
    q("#export").click()
    text = q("#feedback").input_value()
    for line in ["锁定后首组", "锁定后再拍", "解除后再拍", "停录到选人 0.7 秒", "意外外放 1 次", "回位后 0.4 秒"]:
        assert line in text, line
    assert page.evaluate("""() => {
      const row=rows[0];
      const samples=Array.from({length:10},(_,i)=>({...row,pickerWait:10-i}));
      return captureSummary(samples).join(' ').includes("P90 9 秒") &&
        !validRow({...row,voiceMode:"只在组间"}) && !validRow({...row,voiceResult:"意外外放"}) &&
        !validRow({...row,source:"自购设备"}) && !validRow({...row,voiceRoute:"备注"}) &&
        !validRow({...row,cameraResult:"选人页卡住"}) && !validRow({...row,voiceWait:-1});
    }""")
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("98")
    if not q("#cameraCase").is_visible():
        q("#cameraCheck summary").click()
    choose("exercise", "徒手深蹲")
    for case, tip in [
        ("原机位连拍", "已沿用上组取景"),
        ("三脚架移位", "开关应关闭"),
        ("器械被遮挡后恢复", "不应自动沿用"),
    ]:
        choose("cameraCase", case)
        expect(q("#cameraHint")).to_contain_text(tip)
    choose("exercise", "深蹲")
    expect(q("#cameraHint")).to_contain_text("器械的一条固定边")
    for case, tip, label, seconds in [
        ("自由拍摄识别器械", "不选动作", "首帧到器械对齐", "1.47"),
        ("同一器械换边", "配重塔", "换边到新虚线变绿", "2.14"),
        ("自由拍摄换器械", "保持相机打开", "换器械到新虚线变绿", "1.92"),
        ("原机位连拍", "保持不动", "再拍一组到可开录", "0.63"),
        ("拍照后延时开录", "回到原位", "确认照片到开录", "6.23"),
        ("原机位延时再拍", "记组", "延时再拍到开录", "5.92"),
    ]:
        choose("cameraCase",case)
        expect(q("#cameraHint")).to_contain_text(tip)
        choose("cameraResult","符合预期")
        expect(q("#guideClock")).to_contain_text(label)
        if case in ("拍照后延时开录","原机位延时再拍"):
            q("#guideWait").fill("3.8")
            assert not q("#guideWait").evaluate("e=>e.checkValidity()")
            expect(q("#cameraResult option[data-timer=delayStop]")).to_be_disabled()
        q("#guideWait").fill(seconds)
        save()
        expect(q("#result")).to_contain_text(label)
        expect(q("#result")).to_contain_text("中位数 "+seconds+" 秒")
        expect(q("#guideWait")).to_have_value("")
    for case, problem in [
        ("自由拍摄识别器械","识别成了其他器械"),
        ("自由拍摄换器械","换器械后仍显示原来的虚线"),
        ("同一器械换边","换边后错误沿用旧机位"),
        ("多种器械同时入画","多种器械时擅自选定"),
        ("全身取景后器械入画","确认全身后被换成器械"),
        ("偏移方向提示","方向提示相反"),
        ("开拍按钮和录像计时","第二组计时没有归零"),
        ("拍照后延时开录","站回原位仍未开录"),
        ("原机位延时再拍","下一组又要拍照或校准"),
        ("取消延时开拍","取消后仍开录"),
        ("倒计时中挪动机位","挪动机位后仍开录"),
    ]:
        choose("cameraCase",case)
        choose("cameraResult","符合预期")
        expect(q("#state")).to_have_value("没有做分析")
        if case=="自由拍摄识别器械":
            expect(q("#cameraResult option[data-guide=crowdedGuideCase]")).to_be_disabled()
            q("#guideWait").fill("7.87")
        if case=="同一器械换边":
            expect(q("#cameraResult option[data-guide=changeGuideCase]").first).to_be_disabled()
        if case=="自由拍摄换器械":
            expect(q("#cameraResult option[data-guide=autoGuideCase]").first).to_be_disabled()
            q("#guideWait").fill("7.87")
        if case=="取消延时开拍":
            expect(q("#cameraHint")).to_contain_text("不用重拍照片")
            choose("cameraResult","没有延时入口")
            expect(q("#cameraResult")).to_have_value("没有延时入口")
        if case=="偏移方向提示":
            expect(q("#cameraHint")).to_contain_text("偏移时不能开录")
            expect(q("#cameraResult option[data-guide=recordCase]").first).to_be_disabled()
        if case=="开拍按钮和录像计时":
            expect(q("#cameraHint")).to_contain_text("00:00")
            expect(q("#cameraResult option[data-guide=offsetCase]").first).to_be_disabled()
        choose("cameraResult",problem)
        expect(q("#guideWait")).to_be_disabled()
        expect(q("#guideWait")).to_have_value("")
        save()
        expect(q("#reviewList")).to_contain_text(problem)
    assert page.evaluate("""() => {
        const row=rows.find(r=>r.guideWait===1.47);
        return !!row && validRow(row) && !validRow({...row,guideWait:-1}) &&
            !validRow({...row,source:'自购设备'}) && !validRow({...row,cameraCase:'三脚架移位'}) &&
            !validRow({...row,cameraResult:'没找到器械'});
    }""")
    for case, tip, problem in [
        ("原机位连拍", "保持不动", "原机位仍要求手动校准"),
        ("三脚架移位", "平移", "移位后错误沿用旧机位"),
        ("器械被遮挡后恢复", "纸板", "遮挡时仍能开录"),
    ]:
        choose("cameraCase", case)
        expect(q("#cameraHint")).to_contain_text(tip)
        choose("cameraResult", problem)
        expect(q("#pickerWait")).to_be_disabled()
        save()
        expect(q("#reviewList")).to_contain_text(problem)
    page.reload()
    expect(q("#result")).to_contain_text("中位数 0.63 秒")
    expect(q("#result")).to_contain_text("确认照片到开录")
    expect(q("#result")).to_contain_text("中位数 6.23 秒")
    expect(q("#result")).to_contain_text("中位数 5.92 秒")
    expect(q("#result")).to_contain_text("取消延时开拍 · 符合预期 0 次 · 异常 1 次")
    assert page.evaluate("""() => {
        const row=rows.find(r=>r.guideWait===6.23);
        return !!row && validRow(row) && !validRow({...row,guideWait:3.2}) &&
            !validRow({...row,cameraCase:"原机位连拍",cameraResult:"取消后仍开录",guideWait:null}) &&
            !validRow({...row,source:"自购设备"});
    }""")
    expect(q("#result")).to_contain_text("中位数 1.47 秒")
    expect(q("#result")).to_contain_text("中位数 1.92 秒")
    expect(q("#result")).to_contain_text("中位数 2.14 秒")
    expect(q("#result")).to_contain_text("同一器械换边 · 符合预期 1 次 · 异常 1 次 · 未验证 0 次")
    expect(q("#result")).to_contain_text("自由拍摄换器械 · 符合预期 1 次 · 异常 1 次 · 未验证 0 次")
    expect(q("#result")).not_to_contain_text("7.87")
    for case in ("偏移方向提示","开拍按钮和录像计时"):
        expect(q("#result")).to_contain_text(case+" · 符合预期 0 次 · 异常 1 次 · 未验证 0 次")
    expect(q("#result")).to_contain_text("自由拍摄识别器械 · 符合预期 1 次 · 异常 1 次 · 未验证 0 次")
    choose("model", "iPhone 17")
    q("#os").fill("26.1")
    q("#build").fill("98")
    choose("exercise", "徒手深蹲")
    if not q("#voiceRoute").is_visible():
        q("#voiceCheck summary").click()
    choose("voiceRoute", "未接耳机")
    for i in (12, 13):
        expect(q("#voiceResult option").nth(i)).to_be_disabled()
    for mode, outcome in [("全程提示", "未播"), ("只在组间", "仍播")]:
        choose("voiceRoute", "蓝牙耳机")
        choose("voiceMode", mode)
        if mode == "全程提示":
            choose("voiceResult", "回位后提醒准确")
            q("#voiceWait").fill("8.76")
        choose("voiceResult", "末次已改正，停录后"+outcome+"旧提醒")
        expect(q("#voiceWait")).to_be_disabled()
        expect(q("#voiceWait")).to_have_value("")
        save()
    page.reload()
    summary="末次已改正 · 停录后未播旧提醒 1 次 · 仍播旧提醒 1 次"
    expect(q("#result")).to_contain_text(summary)
    expect(q("#reviewList")).to_contain_text("末次已改正，停录后仍播旧提醒")
    expect(q("#reviewList")).not_to_contain_text("末次已改正，停录后未播旧提醒")
    q("#export").click()
    assert summary in q("#feedback").input_value() and "8.76" not in q("#feedback").input_value()
    assert page.evaluate("document.body.scrollWidth<=innerWidth")
    assert not errors, errors
    context.close()


def check_mobile_confirmation(browser,width):
    context=browser.new_context(viewport={"width":width,"height":844},is_mobile=True,
                                has_touch=True,locale="zh-CN",offline=True)
    page=context.new_page()
    page.set_default_timeout(3500)
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.on('request',lambda req:errors.append(req.url) if not req.url.startswith('file:') else None)
    page.goto(TRIAL.as_uri())
    q=page.locator
    choose=lambda field,label:q("#"+field).select_option(label=label)
    choose("model","Android 手机")
    q("#androidModel").fill("Pixel 8")
    q("#os").fill("15")
    q("#build").fill("115")
    q("#cameraCheck summary").click()
    choose("cameraCase","自由拍摄识别器械")
    expect(q("#cameraHint")).to_contain_text("从自由拍摄进入")
    expect(q("#cameraHint")).not_to_contain_text("iPhone")
    choose("cameraCase","原机位连拍")
    expect(q("#cameraHint")).to_contain_text("录下一组")
    choose("cameraCase","开拍按钮和录像计时")
    choose("cameraResult","录像时计时不走")
    expect(q("#guideWait")).to_be_disabled()
    choose("cameraCase","换位后确认本人")
    expect(q("#cameraResult")).to_have_value("")
    for result in ["符合预期","需要再次点确认","一直停在黄框","误锁旁人","没能验证"]:
        choose("cameraCase","换位后确认本人")
        expect(q("#cameraHint")).to_contain_text("框里是我")
        choose("cameraResult","符合预期")
        q("#confirmWait").fill("1.24" if result=="符合预期" else "9.85")
        if result!="符合预期":
            choose("cameraResult",result)
            expect(q("#confirmWait")).to_be_disabled()
            expect(q("#confirmWait")).to_have_value("")
        expect(q("#pickerWait")).to_be_disabled()
        choose("state","没有做分析")
        q("button[type=submit]").click()
        expect(q("#cameraCase")).to_have_value("")
        expect(q("#androidModel")).to_have_value("Pixel 8")
    page.reload()
    expect(q("#result")).to_contain_text("换位确认 5 次 · 一次通过 1 次 · 需再点 1 次 · 停在黄框 1 次 · 误锁旁人 1 次")
    expect(q("#result")).to_contain_text("相机检查 5 次 · 异常 3 次 · 没能验证 1 次")
    q("#export").click()
    text=q("#feedback").input_value()
    assert "Pixel 8 · Android 15 · 构建 115" in text
    assert "确认到绿框 1.24 秒" in text and "9.85" not in text
    assert "需复查 · 误锁旁人" in text
    assert "iOS 15" not in text and "停录到选人" not in text
    choose("model","iPhone 17")
    expect(q("#androidModel")).to_be_disabled()
    assert not page.evaluate("document.documentElement.scrollWidth>innerWidth")
    assert not errors,errors
    context.close()


if __name__ == "__main__":
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        for width in (320, 390, 430):
            check_mobile_confirmation(browser, width)
            print("PASS camera confirmation timing",width)
            check_consecutive_and_voice(browser, width)
            print("PASS consecutive capture and voice", width)
            check(browser, width)
            print("PASS offline phone trial", width)
            check_build_filter(browser, width)
            print("PASS build filtering and follow-up", width)
            check_review_timing(browser, width)
            print("PASS comparison timing and reminders", width)
            check_manual_and_split(browser, width)
            print("PASS manual-only squat and split replay", width)
            check_station_and_wait(browser, width)
            print("PASS independent station handoff and report clocks", width)
            check_photo_lock(browser, width)
            print("PASS photo-lock suggestion, consent and release", width)
        browser.close()
