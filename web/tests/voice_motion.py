"""Measure the live worker at three 8 Hz phases with local, public-domain videos.
Check a single rep after a fresh setup and an uninterrupted three-rep set.
A worker observation is not evidence of an audible cue or full-session recall.
"""
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
import os
from playwright.sync_api import sync_playwright
from training_photo_motion import Samples, model_files, ROOT

CHECK = """
async () => {
  const worker = new Worker('./photo-worker.js');
  const canvas = document.createElement('canvas');
  canvas.width = 720;
  canvas.height = 406;
  const ctx=canvas.getContext('2d',{alpha:false});
  function infer(data, image) {
    return new Promise((resolve, reject) => {
      const timer=setTimeout(()=>reject(new Error('no reply')),25000);
      worker.onmessage=({data})=>{
        clearTimeout(timer);
        if(data.failed)reject(new Error('inference failed'));
        else resolve(data);
      };
      worker.onerror=reject;
      worker.postMessage({...data,image},image?[image]:[]);
    });
  }
  const results={};
  try {
    await infer({});
    for(const [name,start,end] of [['observed',165,239],['crossing',84,155],['two-lanes',0,168],['set',0,239]]){
      const file=name==='set'?'observed':name;
      const movie=document.createElement('video');
      movie.muted=true;
      const url=URL.createObjectURL(await (await fetch('/samples/squat-'+file+'.mp4')).blob());
      movie.src=url;
      async function frame(i){
        await new Promise((ok,fail)=>{movie.onseeked=ok;movie.onerror=fail;movie.currentTime=(i+.25)/24;});
        ctx.drawImage(movie,0,0,720,406);
        return createImageBitmap(canvas);
      }
      try{
        await new Promise((ok,fail)=>{movie.onloadeddata=ok;movie.onerror=fail;});
        if(!window.cue || name==='set'){
          const shot=await infer({},await frame(start));
          if(shot.options.length!==1 || !shot.options[0].cue)throw new Error('unusable reference');
          window.cue=shot.options[0].cue;
        }
        const phases=results[name]=[];
        for(let phase=0;phase<3;phase++){
          const token=start*10000+end*10+phase;
          const result={lost:null,completed:[]};
          let refresh=false;
          for(let i=start+phase;i<end;){
            const row=await infer({check:window.cue,allowRetry:!refresh,canRefresh:!refresh,refresh,clock:i/24,
              coach:{token,kind:'squat'}},await frame(i));
            if(row.refresh){
              if(refresh || row.match || row.count!==2 || row.coach)throw new Error('unsafe refresh');
            }else if(!row.match || row.count!==1)result.lost??=i;
            if(row.coach)result.completed.push([i,row.coach.issue]);
            refresh=!!row.refresh;
            i+=refresh?2:3;
          }
          phases.push(result);
        }
      }finally{URL.revokeObjectURL(url);}
    }
    return results;
  }finally{worker.terminate();delete window.cue;}
}
"""

if __name__=='__main__':
    Samples.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Samples,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--enable-unsafe-swiftshader'])
                page=browser.new_page()
                page.goto(f'http://127.0.0.1:{server.server_port}/#camera')
                results=page.evaluate(CHECK)
                browser.close()
        finally:
            server.shutdown()
    print(results)
    clean=results['observed']
    assert all(r['completed'] and r['lost'] is None for r in clean)
    for phase in results['set']:
        assert phase['lost'] is None and len(phase['completed'])==3,phase
        for (frame,issue),target in zip(phase['completed'],[75,147,221]):
            assert abs(frame-target)<=6 and issue is None,phase
    assert all(len(r['completed'])<=1 and all(i>=210 and issue is None for i,issue in r['completed']) for r in clean)
    for name in ['crossing','two-lanes']:
        assert all(r['lost'] is not None and not r['completed'] for r in results[name])
