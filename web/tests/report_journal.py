"""A personal training note stays local until its author confirms publication."""
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles
from session_recap import seed


def check(browser, origin, width):
    context = browser.new_context(viewport={"width": width, "height": 874 if width > 320 else 650},
                                  is_mobile=True, has_touch=True, timezone_id="Asia/Shanghai")
    page = context.new_page()
    page.set_default_timeout(5000)
    posts, errors = [], []
    page.on("pageerror", lambda err: errors.append(str(err)))

    def community(route):
        request = route.request
        if request.method == "POST":
            posts.append(request.post_data_json)
            route.fulfill(json={"state": "pending"})
        else:
            route.fulfill(json={"rows": [], "requiresReview": True})

    context.route("**/api/community/**", community)
    report = origin + "#result?log=mixed&from=profile"
    page.goto(report)
    seed(page)
    page.goto(origin + "#feed")
    page.wait_for_function("CommunityHub.ready")
    page.goto(report)
    q = page.locator
    state = lambda: page.evaluate("JSON.parse(localStorage.getItem(storageKey))")
    dialog = q("dialog")
    original = state()["logs"]
    saved = os.getenv("FITNESS_REPORT_SCREENSHOTS")

    def snapshot(label):
        if saved:
            page.screenshot(path=str(Path(saved) / f"recap-{width}-{label}.png"))

    def submit():
        q('dialog [type="submit"]').click()

    q(".journal-invite").click()
    expect(dialog).to_contain_text("仅保存在本机")
    expect(q('dialog [name="audience"]')).to_have_count(0)
    q('dialog [name="title"]').fill("换了张凳子")
    q('dialog [name="body"]').fill("窗边第二张凳子矮一点，脚终于能踩实了。下次还找它。")
    q('dialog [name="photo"]').set_input_files(root / "note-gym.webp")
    snapshot("editor")
    submit()
    expect(dialog).not_to_be_visible()
    page.reload()
    leaf = q(".journal-leaf")
    expect(leaf).to_contain_text("换了张凳子")
    expect(leaf.locator("img")).to_have_count(1)
    leaf.evaluate("el=>el.scrollIntoView({block:'center'})")
    page.wait_for_function("document.querySelector('.journal-leaf img').naturalWidth>0")
    snapshot("journal")
    assert q("#main").evaluate("el=>el.clientWidth+1 >= el.scrollWidth")
    assert state()["logs"] == original and not posts
    note = state()["posts"][0]
    assert note["workoutID"] == "mixed" and note["image"].startswith("data:image/jpeg;base64,")
    page.goto(origin + "#today")
    expect(q(".home-notes")).not_to_contain_text(note["title"])
    page.goto(origin + "#result?example=upper")
    expect(q(".journal-invite")).to_have_count(0)
    expect(leaf).to_contain_text("示例手记")
    leaf.click()
    expect(dialog).to_contain_text("第七个还是第八个")
    expect(dialog.locator("[data-edit-note],[data-remove-note],[data-action=community-publish]")).to_have_count(0)
    q('dialog [data-action="close"]').click()
    expect(q("#main")).not_to_contain_text(note["title"])
    page.goto(origin + "#result?log=prior&from=profile")
    expect(q(".journal-invite")).to_be_visible()
    expect(leaf).to_have_count(0)
    page.goto(report)
    leaf.click()
    q("[data-edit-note]").click()
    q('[name="title"]').fill("换了张矮凳 <test>")
    submit()
    expect(leaf).to_contain_text("<test>")
    assert state()["posts"][0]["image"] == note["image"]
    assert len(state()["posts"]) == 1 and not posts
    # Two editors must never turn a stale local edit into a second note.
    leaf.click()
    q("[data-edit-note]").click()
    other = context.new_page()
    other.goto(report)
    other.locator(".journal-leaf").click()
    other.locator("[data-edit-note]").click()
    other.locator('[name="title"]').fill("靠窗的第二张")
    other.locator(".journal-attachment button").click()
    other.locator('dialog [type="submit"]').click()
    expect(other.locator(".journal-leaf")).to_contain_text("靠窗的第二张")
    other.close()
    submit()
    expect(q(".post-error")).to_contain_text("手记在别处改过了")
    assert state()["posts"][0]["title"] == "靠窗的第二张" and not state()["posts"][0]["image"]
    q('dialog [data-action="close"]').click()
    expect(leaf).to_contain_text("靠窗的第二张")
    expect(leaf.locator("img")).to_have_count(0)
    page.goto(origin + "#feed")
    page.wait_for_function("CommunityHub.ready")
    entry = q(".note-open").filter(has_text="靠窗的第二张").first
    preview = q('[data-action="community-publish"]')
    confirm = q('[data-action="community-confirm-publish"]')
    other = context.new_page()
    other.goto(report)
    # Replace the image in another tab after preview. Nothing may go to the server.
    entry.click()
    preview.click()
    expect(dialog).to_contain_text("发布这篇笔记")
    expect(dialog.locator("img")).to_have_count(0)
    other.locator(".journal-leaf").click()
    other.locator("[data-edit-note]").click()
    other.locator('[name="photo"]').set_input_files(root / "note-gym.webp")
    other.locator('dialog [type="submit"]').click()
    expect(other.locator(".journal-leaf img")).to_have_count(1)
    confirm.click()
    expect(dialog).to_contain_text("没有发布")
    q('dialog [data-action="close"]').click()
    expect(entry.locator("img")).to_have_count(1)
    assert not posts
    # The same invariant applies while viewing the detail, even before preview.
    entry.click()
    other.evaluate("""() => {
        const saved=JSON.parse(localStorage.getItem(storageKey));
        localStorage.setItem(storageKey,JSON.stringify({...saved,nickname:'训练同桌'}));
    }""")
    preview.click()
    expect(dialog).to_contain_text("没有发布")
    q('dialog [data-action="close"]').click()
    assert not posts
    entry.click()
    preview.click()
    expect(dialog).to_contain_text("训练同桌")
    expect(dialog).to_contain_text("靠窗的第二张")
    expect(dialog.locator("img")).to_have_count(1)
    assert not posts
    q('[data-action="community-confirm-publish"]').click()
    expect(dialog).not_to_be_visible()
    assert len(posts) == 1
    assert set(posts[0]) == {"id", "author", "title", "body", "topic", "image"}
    assert posts[0]["id"] != "mixed" and "上肢力量" not in str(posts[0])
    assert posts[0]["author"] == "训练同桌" and posts[0]["image"] == state()["posts"][0]["image"]
    other.locator(".journal-leaf").click()
    other.locator("[data-remove-note]").click()
    assert len(state()["posts"]) == 1
    other.locator("[data-remove-confirm]").click()
    expect(other.locator(".journal-invite")).to_be_visible()
    expect(entry).to_have_count(0)
    other.close()
    page.goto(report)
    expect(q(".journal-invite")).to_be_visible()
    assert not state()["posts"] and state()["logs"] == original and len(posts) == 1
    assert not errors, errors
    context.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1] / "dist"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticFiles, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                for width in (402, 320):
                    check(browser, f"http://127.0.0.1:{server.server_port}/", width)
                    print("PASS report journal, photo, cross-tab edit, publication consent and deletion", width)
                browser.close()
        finally:
            server.shutdown()
