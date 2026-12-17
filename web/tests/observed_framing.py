"""Replay real movie frames in an offline browser. No user camera or network.

Compare the original, a fixed-background control and an alternating horizontal
shift on the same deterministic 1/6 s sampling clock. The controls exist only
in memory. A stable camera is not a claim about pose or identity.
The fixture sources and their licenses are in Tests/Fixtures/SOURCES.md.
"""
import base64
import os
from pathlib import Path

from playwright.sync_api import sync_playwright


ROOT = Path(__file__).resolve().parents[2]
CLIPS = ("squat", "bench", "pushup", "pulldown", "legpress")
# Windows of visible background travel in the source recordings, in seconds.
# Outside these intervals the handheld camera may settle enough to be usable.
MOVING_WINDOWS = {"pulldown": (0, 3), "legpress": (1.75, 2.5)}

REPLAY = """async src => {
  const video = document.createElement('video');
  const loaded = () => new Promise((resolve, reject) => {
    video.onerror = () => reject(new Error('Could not decode movie'));
    video.onloadeddata = resolve;
  });
  video.preload='auto';
  const ready=loaded();
  video.src=src;
  await ready;
  const makeInput=() => {
    const canvas=document.createElement('canvas');
    canvas.width=canvas.videoWidth=video.videoWidth;
    canvas.height=canvas.videoHeight=video.videoHeight;
    canvas.readyState=4;
    return canvas;
  };
  const raw=makeInput(), fixed=makeInput(), moved=makeInput();
  // Freeze the outer quarters of the 4:3 center crop, not of a widescreen
  // video. Keep drawing the decoded movement through the central half.
  const centerWidth=2*Math.floor(Math.min(raw.width, raw.height*4/3)/4);
  const centerX=Math.floor((raw.width-centerWidth)/2);
  const delta=Math.round(raw.width * 0.055);
  const times=[];
  function track(canvas) {
    const gate=FitnessAlignment.create();
    let streak=0;
    const stats={clear:0, longest:0, changes:0, first:null};
    const sample=time=>{
      canvas.currentTime=time;
      const actual=gate.sampleFree(canvas,time*1000);
      if (actual.ready) {
        stats.clear++;
        stats.first??=time;
        stats.longest=Math.max(stats.longest,++streak);
      } else streak=0;
      if (actual.code==='retap') {stats.changes++; gate.reset();}
      return actual.ready;
    };
    return {stats,sample};
  }
  const original=track(raw), stable=track(fixed), shifted=track(moved);
  for (let i=0; (i+0.5)/6<video.duration; i++) {
    const time=(i+0.5)/6;
    await new Promise((resolve,reject)=>{
      video.onseeked=resolve;
      video.onerror=()=>reject(new Error('Seek failed'));
      video.currentTime=time;
    });
    raw.getContext('2d').drawImage(video,0,0);
    const bg=fixed.getContext('2d');
    if (!i) bg.drawImage(raw,0,0);
    else bg.drawImage(raw,centerX,0,centerWidth,raw.height,centerX,0,centerWidth,raw.height);
    const offset=i%2 ? delta : -delta;
    const ctx=moved.getContext('2d');
    ctx.clearRect(0,0,moved.width,moved.height);
    ctx.drawImage(raw,offset,0);
    times.push([time, original.sample(time)]);
    stable.sample(time);
    shifted.sample(time);
  }
  video.removeAttribute('src');
  video.load();
  return {samples:times.length, original:original.stats, fixed:stable.stats,
          falseLocks:shifted.stats.clear, times};
}"""


def check(page, name):
    file = ROOT / "Tests" / "Fixtures" / f"{name}-observed.mp4"
    uri = "data:video/mp4;base64," + base64.b64encode(file.read_bytes()).decode()
    stats = page.evaluate(REPLAY, uri)
    times = stats.pop("times")
    if name in MOVING_WINDOWS:
        start, end = MOVING_WINDOWS[name]
        moving = [(t, ready) for t, ready in times if start <= t < end]
        assert len(moving) >= 5, (name, "Missing camera motion samples")
        stats["movingSamples"] = len(moving)
        stats["movingLocks"] = [t for t, ready in moving if ready]
    print(name, stats, flush=True)
    assert stats["samples"] >= 24
    assert stats["falseLocks"] == 0, (name, "Displaced camera unlocked")
    assert stats["fixed"]["longest"] >= 12, (name, "No stable background control lock")
    if name in MOVING_WINDOWS:
        assert not stats["movingLocks"], (name, "Moving source camera unlocked")
    else:
        assert stats["original"]["longest"] >= 12, (name, "No two-second window to confirm")


if __name__ == "__main__":
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        page = browser.new_page(offline=True)
        page.add_script_tag(content=(ROOT / "web/dist/alignment.js").read_text(encoding="utf-8"))
        for movement in CLIPS:
            check(page, movement)
        browser.close()
