"""Check Android's real VP8 retry path and review a previously interrupted clip.
Run after python android/prepare_assets.py. No phone, webcam or network needed.
"""

from pathlib import Path
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
import os

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]


class Files(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def translate_path(self, path):
        if path == "/pushup.mp4":
            return str(ROOT / "Tests/Fixtures/pushup-observed.mp4")
        if path == "/sample.webm":
            return str(ROOT / "Tests/Fixtures/squat-recorded.webm")
        if path in ("/session.webm", "/opening.webm", "/unfinished.webm", "/terminal.webm", "/one-top.webm",
                    "/held.webm", "/sparse.webm", "/regular.webm", "/thigh.webm", "/turn.webm"):
            return str(ROOT / "android/app/src/androidTest/assets" / ("squat-" + path[1:]))
        return super().translate_path(path)


def check_focus(p):
    p.wait_for_function("""()=>{
        const v=document.querySelector('dialog video');
        return !v.controls && v.paused && v.readyState>=2 && !v.seeking && v.currentTime>0 &&
            Math.abs(Number(document.querySelector('.cue-transport input')?.value)/1000-v.currentTime)<.03 &&
            document.querySelector('.count-note').innerText.startsWith('已停在第 ');
    }""", timeout=5000)


def review(p, name, start, expected, *, displaced=False):
    print(name, start)
    p.evaluate(
        """async([name,start,x])=>{
         FitnessWorkout.start('自由训练','徒手深蹲');
         const movie=await(await fetch('/'+name+'.webm')).blob();
         await FitnessClips.save(movie,FitnessWorkout.id(),'徒手深蹲','webm',false,{owner:FitnessWorkout.id(),subjectHintMs:start,subjectHint:name==='thigh'?{x:.512,y:.202,width:.156,height:.353}:{x,y:.3,width:.18,height:.3}});
         window.dispatchEvent(new Event('fitness-clip-ready'));
       }""", [name, start, .17 if displaced else .52]
    )
    p.locator("#workout-video-only").click(timeout=7500)
    p.locator("#workout-clip").get_by_role(
        "button", name="分析动作", exact=True
    ).first.wait_for()
    p.evaluate(
        """()=>{
         if(!document.querySelector('dialog[open]'))
           Array.from(document.querySelectorAll('#workout-clip button')).find(e=>e.textContent.trim()==='分析动作').click();
       }"""
    )
    p.locator("#count-confirm").wait_for(timeout=35000)
    print(p.locator(".count-note").inner_text())
    assert f"0:00.{start // 10:02d}" in p.locator(".count-note").inner_text()
    if displaced:
        assert p.locator('[data-person]').count() == 1
        assert p.locator('#count-confirm').is_disabled()
        assert p.locator('[data-person][aria-pressed=true]').count() == 0
        assert '请点自己的编号' in p.locator('.count-note').inner_text()
        p.locator('[data-person]').click()
        assert '已选 1 号' in p.locator('.count-note').inner_text()
    else:
        assert '按开录位置预选' in p.locator('.count-note').inner_text()
    assert p.locator('#count-confirm').is_enabled()
    p.locator("#count-confirm").click()
    p.wait_for_function(
        "['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",
        timeout=40000,
    )
    print(p.locator(".clip-count").inner_text())
    assert not p.locator("#count-break").count()
    if name in ("unfinished", "one-top"):
        assert not p.locator("#count-apply").count()
        assert "未计入" in p.locator(".count-note").inner_text()
        p.locator("#count-pending").click(timeout=3000)
        p.wait_for_function(
            "Array.from(document.querySelectorAll('video')).some(v=>v.paused && Math.abs(v.currentTime-"+("7.98" if name == "one-top" else "6.71")+")<.71)",
            timeout=5000,
        )
    else:
        check_focus(p)
        assert not p.locator("#count-pending").count()
        assert p.locator("#count-save").inner_text(timeout=1000) == f"保存这组 · {len(expected)} 次"
    marks = p.locator(".count-times button").all_text_contents()
    assert len(marks) == len(expected)
    for mark, target in zip(marks, expected):
        assert abs(float(mark.rsplit(":", 1)[-1]) - target) <= 0.3, mark


def review_pushups(p):
    """Exercise the Android assets and MP4 reader, independently of emulator availability."""
    p.evaluate("""async()=>{
      FitnessWorkout.start('自由训练','俯卧撑');
      const source=await(await fetch('/pushup.mp4')).blob();
      await FitnessClips.save(source,FitnessWorkout.id(),'俯卧撑','mp4',true);
      window.dispatchEvent(new Event('fitness-clip-ready'));
      const open=window.trainingSequence;
      window.decoded=0;
      window.trainingSequence=(...args)=>{
        const read=open(...args);
        if(!read)return;
        const track=async t=>{
          const frame=await read(t);
          if(frame)decoded++;
          return frame;
        };
        return Object.assign(track,read);
      };
    }""")
    p.locator("#workout-video-only").click(timeout=7500)
    p.locator("#workout-clip").get_by_role("button", name="分析动作", exact=True).first.click()
    p.locator("#count-confirm").click(timeout=35000)
    p.wait_for_function(
        "['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",
        timeout=45000,
    )
    marks=[float(x.rsplit(":",1)[-1]) for x in p.locator(".count-times button").all_text_contents()]
    decoded=p.evaluate("decoded")
    check_focus(p)
    print("MP4 pushup",marks,"frames",decoded,flush=True)
    assert not p.locator("#count-break").count() and decoded>=80
    assert len(marks)==3 and all(abs(x-y)<=.25 for x,y in zip(marks,(3.40,7.12,10.50)))
    assert p.locator("#count-apply").inner_text(timeout=1000)=="采用 3 次"
    assert p.evaluate("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets")==0


def compare_two(p, name, count):
    """Read the stored VP8 clip, including an extension at its final frame."""
    p.locator("#count-save").click()
    p.locator(".compare-open").wait_for(timeout=12000)
    p.reload()
    p.locator(".compare-open").click(timeout=12000)
    p.wait_for_selector('.rep-compare[data-state="ready"]', timeout=15000)
    assert p.locator(".compare-card select:disabled").count() == (2 if count==2 else 0)
    for phase in (50, 100, 0):
        p.locator(f'[data-phase="{phase}"]').click()
        p.wait_for_selector('.rep-compare[data-state="ready"]', timeout=15000)
        frames = p.evaluate(
            """async name=>{
             const {Input,WEBM,BlobSource,VideoSampleSink}=await import('/media-decode.mjs');
             const blob=await(await fetch('/'+name+'.webm')).blob();
             const input=new Input({formats:[WEBM],source:new BlobSource(blob)});
             const sink=new VideoSampleSink(await input.getPrimaryVideoTrack());
             const out=[];
             for(const canvas of document.querySelectorAll('.compare-card canvas')){
               const ms=Number(canvas.dataset.ms);
               // Independently seek the timestamp used by the pose analysis.
               const frame=await sink.getSample(ms/1000+1/96);
               try{
                 const check=document.createElement('canvas');
                 check.width=canvas.width;check.height=canvas.height;
                 const ctx=check.getContext('2d',{alpha:false});
                 frame.draw(ctx,0,0,check.width,check.height);
                 const a=ctx.getImageData(0,0,check.width,check.height).data;
                 const b=canvas.getContext('2d').getImageData(0,0,check.width,check.height).data;
                 const mismatch=a.reduce((n,c,i)=>n+Number(Math.abs(c-b[i])>2),0);
                 out.push([ms,Math.round(frame.timestamp*1000),Number(canvas.dataset.pts),mismatch]);
               }finally{frame.close();}
             }
             input.dispose();return out;
            }""",name
        )
        assert len(frames) == 2
        assert all(pts == shown and pts <= requested+1000/96+2 and requested-pts <= 210 and diff == 0
                   for requested, pts, shown, diff in frames), frames
        print('VP8 pair', phase, frames, flush=True)
    p.evaluate("dialog.close()")
    p.wait_for_function("!document.querySelector('.rep-compare canvas')")


def check():
    site = ROOT / "android/app/build/generated/fitness"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Files, directory=str(site))) as srv:
        Thread(target=srv.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                b = pw.chromium.launch(
                    executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"),
                    args=["--enable-unsafe-swiftshader"],
                )
                def new_page():
                    p = b.new_page(
                        viewport={"width": 402, "height": 874},
                        is_mobile=True,
                        user_agent="Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile",
                    )
                    p.goto(f"http://127.0.0.1:{srv.server_port}/")
                    return p

                p = new_page()
                out = p.evaluate(
                    """async()=>{
         const blob=await(await fetch('/sample.webm')).blob();
         const {Input,WEBM,BlobSource,VideoSampleSink}=await import('/media-decode.mjs');
         const input=new Input({formats:[WEBM],source:new BlobSource(blob)});
         if((await input.getAudioTracks()).length)throw Error('Unexpected audio track');
         const track=await input.getPrimaryVideoTrack(), sink=new VideoSampleSink(track);
         const controller=new AbortController(), from=.066;
         const canvas=new OffscreenCanvas(720,406);
         const reader=trainingSequence({muted:true,videoWidth:720,videoHeight:406},canvas,11,controller.signal,blob,from);
         const compare=new OffscreenCanvas(720,406).getContext('2d',{alpha:false,willReadFrequently:true});
         // After prefetching grid point 30, request both off-grid retries and read 30 again.
         const verified=[];
         for(let k=1;k<=32;k++){
           const t=from+k/8;
           for(const at of (k===30?[t,t-.125+1/24,t-.125+2/24,t]:[t])){
             const img=await reader(at);
             if(!img)throw Error('missing '+at);
             if(k>=29){
               compare.drawImage(img,0,0);
               const p=compare.getImageData(0,0,720,406).data;
               const sample=await sink.getSample(at+1/96);
               sample.draw(compare,0,0,720,406);
               const q=compare.getImageData(0,0,720,406).data;
               // Allow minor YUV conversion rounding, never a different frame.
               const mismatch=p.reduce((n,c,i)=>n+Number(Math.abs(c-q[i])>2),0);
               verified.push([at,sample.timestamp,mismatch]);
               sample.close();
             }
             img.close();
           }
         }
         controller.abort();input.dispose();
         return verified
       }"""
                )
                print(out)
                assert len(out) == 7 and all(v[2] == 0 for v in out)
                review(p, "sample", 66, (4.7, 7.7, 10.7))
                compare_two(p,"sample",3)
                p.close()
                p = new_page()
                review(p, "sample", 66, (4.7, 7.7, 10.7), displaced=True)
                for name, start, expected in (
                    ("held", 120, (5, 7.87)),
                    ("sparse", 115, (5.24, 8.36, 11.36)),
                    ("regular", 107, (4.98, 7.98, 11.1)),
                    ("session", 107, (5, 8, 11)),
                    ("opening", 30, (4.65, 7.65)),
                    ("unfinished", 110, (4.75,)),
                    ("terminal", 120, (4.74, 7.86)),
                    ("one-top", 110, (5.48,)),
                ):
                    p.close()
                    p = new_page()
                    review(p, name, start, expected)
                    if len(expected)>=2:
                        compare_two(p,name,len(expected))
                # The first reliable camera frame depends on warmup. Vary
                # the analysis grid without rewriting the VP8 timestamps.
                # 120 ms was already checked in the standard loop.
                for offset in (30, 60, 90, 105, 135, 150):
                    p.close()
                    p = new_page()
                    review(p, "held", offset, (5, 7.87))
                    compare_two(p,"held",2)
                print("PASS held recording at all seven start offsets")
                # At 3.796s this recording produces an extra, inverted torso
                # over the thigh. Confirm both cycles without resampling it away.
                for offset in (46, 85, 111):
                    p.close()
                    p = new_page()
                    review(p, "thigh", offset, (4.94, 7.94))
                    compare_two(p, "thigh", 2)
                print("PASS single squat lifter at all three overlapping-box offsets")
                # Same recording, different start times on either side of
                # the frame boundary near the first squat's lowest point.
                for offset in (110, 115, 119):
                    p.close()
                    p = new_page()
                    review(p, "turn", offset, (5.61, 8.74, 11.74))
                    compare_two(p, "turn", 3)
                print("PASS all three squat turns at three start offsets")
                p.close()
                review_pushups(new_page())
                b.close()
        finally:
            srv.shutdown()


if __name__ == "__main__":
    check()
