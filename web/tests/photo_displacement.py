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


def check(browser, origin, shift, slow=False):
    p = browser.new_page(viewport={"width": 402, "height": 874})
    p.set_default_timeout(14000)
    p.goto(origin + "#train")
    if slow:
        p.evaluate('''// Delay two actual pose replies. Don't supply or change any model outputs.
late => {
  const Original=window.Worker;
  window.Worker=class extends Original {
    constructor(url,...args) {
      super(url,...args);
      if (!String(url).includes('photo-worker'))return;
      let sentAt=0,index=0;
      const send=this.postMessage.bind(this);
      this.postMessage=(data,...rest)=>{
        const run=window.pendingTest;
        if(run && data.check && run.sent<2){
          index=++run.sent;
          sentAt=performance.now();
          send(data,...rest);
          if(index===1){
            const button=document.getElementById('photo-verify');
            if(button.hidden || button.disabled)throw Error('No candidate');
            const tap=()=>{
              if(button.hidden || button.disabled)throw Error('Candidate expired before tap');
              run.tap=performance.now();
              button.click();
            };
            if(late)setTimeout(tap,280);
            else tap();
          }
        }else send(data,...rest);
      };
      this.addEventListener('message',event=>{
        if(!index || !('count' in event.data))return;
        event.stopImmediatePropagation();
        const run=window.pendingTest,reply=this.onmessage,n=index;
        index=0;
        setTimeout(()=>{
          if(reply!==this.onmessage)throw Error('Concurrent inference');
          reply.call(this,event);
          run.results.push([performance.now()-run.tap,document.getElementById('training-photo').dataset.matched]);
        },Math.max(0,(late && n===1?1081:600)-(performance.now()-sentAt)));
      });
    }
  };
}''', slow=='late')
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
    if slow:
        p.evaluate("window.pendingTest={sent:0,results:[]}")
        p.wait_for_function("pendingTest.results.length===2")
        first,second=p.evaluate("pendingTest.results")
        print("One tap, delayed live replies",first,second,flush=True)
        assert first[1]==("no" if slow=="late" else "check")
        assert second[0]>1050 and second[1]=="yes"
    else:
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
                check(browser, f"http://127.0.0.1:{server.server_port}/", -85, slow=True)
                check(browser, f"http://127.0.0.1:{server.server_port}/", 65, slow="late")
                browser.close()
        finally:
            server.shutdown()
