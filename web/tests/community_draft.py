"""Inspect mock publish requests from an iOS photo draft, never the hosted feed."""
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


def check(browser, origin, width, include, body=""):
    ctx = browser.new_context(viewport={"width": width, "height": 820}, is_mobile=True, has_touch=True)
    page = ctx.new_page()
    page.set_default_timeout(6000)
    card = "仅在勾选后附上 · 腿举 80 kg 7 次"
    address = "community-contact-with-long-name@training.example"
    posts, errors = [], []
    page.on("pageerror", lambda err: errors.append(str(err)))

    def community(route):
        if route.request.method == "POST":
            posts.append(route.request.post_data_json)
            route.fulfill(json={"state": "pending"})
        else:
            route.fulfill(json={"rows": [], "requiresReview": True, "supportEmail": address})

    ctx.route("**/api/community/**", community)
    page.goto(origin + "#feed")
    page.wait_for_function("CommunityHub.ready")
    expect(page.locator('a[href^="mailto:"]')).to_have_attribute("href", "mailto:" + address)
    page.evaluate("""([workout, body]) => {
        const canvas = document.createElement('canvas');
        const jpeg = canvas.toDataURL('image/jpeg').split(',')[1];
        window.fitnessCommunitySurface = 'draft';
        window.webkit = {messageHandlers:{communityDraft:{postMessage: async () => ({workout,body,jpeg})}}};
        render();
    }""", [card, body])
    q = page.locator
    expect(q('a[href^="mailto:"]')).to_have_count(0)
    q(".community-contact summary").click()
    expect(q(".community-contact strong")).to_have_text(address)
    assert q(".community-contact").evaluate("e => e.scrollWidth <= e.clientWidth + 1")
    q('[data-action="prepare-journal"]').click()
    expect(q("dialog")).to_be_visible()
    title = q('dialog [name="title"]')
    expect(title).to_have_value(body.strip().split("\n")[0] or "训练日常")
    expect(q('dialog [name="body"]')).to_have_value(body)
    option = q('dialog [name="includeWorkout"]')
    expect(option).not_to_be_checked()
    if include or body:
        option.check()
        if not include:
            option.uncheck()
    assert not posts
    q('dialog [type="submit"]').click()
    page.wait_for_function("document.documentElement.dataset.fitnessCommunity === 'feed'")
    assert len(posts) == 1, posts
    post = posts[0]
    assert post["image"].startswith("data:image/jpeg;base64,")
    assert card not in post["title"]
    assert post["body"] == "\n".join(item for item in [body.strip(), card if include else ""] if item)
    assert (card in str(post)) == include
    assert not errors, errors
    ctx.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1] / "dist"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticFiles, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                for width in (402, 320):
                    for include, body in ((False, ""), (True, ""), (False, "今天换了个机位\n脚能看清了。")):
                        check(browser, f"http://127.0.0.1:{server.server_port}/", width, include, body)
                    print("PASS native draft, optional workout, publish payload and contact", width)
                browser.close()
        finally:
            server.shutdown()
