"""Replay real clips locally. Report sampling coverage, never identity accuracy.

The browser sends no images or colours out of the worker. The second check
changes only a measured colour in memory, holding person and pose constant.
"""
from functools import partial
from http.server import ThreadingHTTPServer
import os
from threading import Thread

from playwright.sync_api import sync_playwright
from training_photo import Files, ROOT, MOVIES, model_files

MOVEMENTS = ("squat", "pushup", "pulldown")


class Samples(Files):
    def translate_path(self, path):
        if path in {f"/samples/{m}-observed.mp4" for m in MOVEMENTS}:
            return str(MOVIES / path.split("/")[-1])
        return super().translate_path(path)


PROBE = """
importScripts('./pose-model.js','./review-tracking.js');
self.onmessage=async ({data:image})=>{
  if(!image){await prepare(.5);postMessage(true);return;}
  try{
    const poses=detector.detect(image).landmarks;
    if(poses.length!==1){postMessage({});return;}
    const {width:w,height:h}=image;
    const ctx=new OffscreenCanvas(w,h).getContext('2d');
    ctx.drawImage(image,0,0);
    const [person]=OutfitMatcher.people(ctx.getImageData(0,0,w,h),poses,{review:true});
    const seed=ReviewTracking.body(poses[0],person,w,h);
    if(!seed){postMessage({});return;}
    const profile=!!seed.profileLeg;
    if(!seed.legColor && !profile){postMessage({solo:true});return;}
    const next=body=>ReviewTracking.create([seed],0,0).next([body],.125);
    if(next(seed).index!==0)throw Error('Rejected the original observation');
    const color=[197,38,60];
    const swap=profile ? {...seed,profileLeg:{...seed.profileLeg,color}} : {...seed,legColor:color};
    postMessage({solo:true,profile,usable:true,rejected:!!next(swap).stop});
  }finally{image.close();}
};
"""

REPLAY = """
async names=>{
  const worker=new Worker('./fabric-probe.js');
  const send=image=>new Promise((resolve,reject)=>{
    worker.onmessage=e=>resolve(e.data);
    worker.onerror=e=>reject(Error(e.message));
    worker.postMessage(image,image?[image]:[]);
  });
  try{
    await send(null);
    const results={};
    for(const name of names){
      const movie=document.createElement('video');
      const url=URL.createObjectURL(await (await fetch('/samples/'+name+'-observed.mp4')).blob());
      try{
        await new Promise((ok,no)=>{movie.onloadeddata=ok;movie.onerror=no;movie.src=url;});
        const counts=results[name]={frames:0,solo:0,usable:0,profile:0,rejected:0,initial:false};
        for(let t=.05;t<movie.duration-.04;t+=.125){
          await new Promise((ok,no)=>{movie.onseeked=ok;movie.onerror=no;movie.currentTime=t;});
          const info=await send(await createImageBitmap(movie));
          counts.frames++;
          for(const key of ['solo','usable','profile','rejected'])if(info[key])counts[key]++;
          if(counts.frames===1)counts.initial=!!info.rejected;
        }
      }finally{URL.revokeObjectURL(url);}
    }
    return results;
  }finally{worker.terminate();}
}
"""

if __name__ == "__main__":
    Samples.models = model_files()
    root = os.getenv("FITNESS_DIST", str(ROOT / "dist"))
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Samples, directory=root)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                page = browser.new_page()
                page.goto(f"http://127.0.0.1:{server.server_port}/")
                page.route("**/fabric-probe.js", lambda route: route.fulfill(content_type="text/javascript", body=PROBE))
                results = page.evaluate(REPLAY, MOVEMENTS)
                browser.close()
        finally:
            server.shutdown()
    for movement, counts in results.items():
        print(movement, counts)
        if movement in ("squat", "pushup"):
            assert counts["initial"] and counts["profile"] > 0 and counts["rejected"] > 0, counts
