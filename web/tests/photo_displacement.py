"""Same clothing in a different lane between freeze and confirm, original Worker and camera UI."""

from training_photo import (
    Files,
    model_files,
    ROOT,
    CAPTURE,
    partial,
    ThreadingHTTPServer,
    Thread,
    sync_playwright,
    expect,
    os,
)
from pathlib import Path


def check(browser, origin, shift):
    p = browser.new_page(viewport={"width": 402, "height": 874})
    p.set_default_timeout(14000)
    p.goto(origin + "#train")
    # Slide the original image along the capture canvas. No classifier output is changed.
    p.evaluate(
        CAPTURE.replace("let picture;", "let picture;window.offset=0;").replace(
            "ctx.drawImage(picture,0,0)", "ctx.drawImage(picture,offset,0)"
        )
    )
    p.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
    q = p.locator
    q("#workout-camera").click()
    q("#camera-start").click()
    q("#photo-action").click()
    panel = q("#training-photo")
    expect(panel).to_have_attribute("data-mode", "confirm", timeout=25000)
    before = q(".photo-person").first.bounding_box()
    p.evaluate("x=>window.offset=x", shift)
    p.wait_for_timeout(450)
    p.evaluate(
        """()=>{
      window.states=[];
      const el=document.querySelector('#training-photo');
      new MutationObserver(()=>states.push(el.dataset.matched)).observe(el,{attributes:true,attributeFilter:['data-matched']});
    }"""
    )
    q("#photo-action").click()
    expect(q(".photo-follow")).to_be_visible(timeout=9000)
    p.wait_for_timeout(850)
    after = q(".photo-follow").bounding_box()
    states = p.evaluate("states")
    print(
        "shift",
        shift,
        "screen displacement",
        round(after["x"] - before["x"]),
        "states",
        states,
        flush=True,
    )
    assert abs(after["x"] - before["x"]) > 35
    if os.getenv("FITNESS_PHOTO_PREVIEW"):
        p.screenshot(
            path=str(Path(os.environ["FITNESS_PHOTO_PREVIEW"]) / f"recheck-{shift}.png")
        )
    assert "yes" not in states
    expect(panel).to_have_attribute("data-matched", "check")
    expect(q("#photo-verify")).to_be_visible()
    q("#photo-verify").click()
    expect(panel).to_have_attribute("data-matched", "yes")
    # Move the candidate back after the first green box. The change must
    # also interrupt an already confirmed track without auto-approving it.
    p.evaluate("()=>{states.length=0;offset=0}")
    p.wait_for_timeout(1450)
    print("after second displacement", p.evaluate("states"), flush=True)
    expect(panel).to_have_attribute("data-matched", "check", timeout=3000)
    p.close()


if __name__ == "__main__":
    Files.models = model_files()
    with ThreadingHTTPServer(
        ("127.0.0.1", 0), partial(Files, directory=str(ROOT / "dist"))
    ) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(
                    executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--enable-unsafe-swiftshader"],
                )
                for shift in [-85, 65]:
                    check(browser, f"http://127.0.0.1:{server.server_port}/", shift)
                browser.close()
        finally:
            server.shutdown()
