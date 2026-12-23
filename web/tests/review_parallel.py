"""Compare ordered reports with a real second model and injected helper failures.

Use python android/prepare_assets.py first. The test uses only loopback assets.
"""
import os

from playwright.sync_api import sync_playwright
from android_replay import ROOT, review, review_pushups
from review_wait import serve

PROBE = """mode=>{
  const stats=window.stats={created:0,released:0,inferred:0,used:0,bad:false,
                            samples:[],results:[],held:0};
  Object.defineProperties(navigator,{
    deviceMemory:{value:mode==='small'?2:4},
    hardwareConcurrency:{value:mode==='serial'?2:4}
  });
  window.Worker=class extends Worker{
    constructor(url,...args){
      super(url,...args);
      this.review=String(url).includes('review-worker');
      if(!this.review)return;
      this.number=++stats.created;
      this.addEventListener('message',({data})=>{
        if(data.held)stats.held++;
        if(data.marks)stats.results.push(data);
      });
    }
    terminate(){
      if(this.review)stats.released++;
      super.terminate();
    }
    postMessage(data,...args){
      if(data.type==='infer'){
        stats.inferred++;
        if(mode==='timeout')return;
        if(mode==='throw')throw new DOMException('Clone failed','DataCloneError');
        if(mode==='cancel' && stats.inferred===1){
          queueMicrotask(()=>document.querySelector('#count-cancel').click());
          return;
        }
      }
      if(data.type==='sample'){
        stats.samples.push([data.time,data.stamp?.pts,data.retryLast||false]);
        const p=data.prepared;
        if(p){
          stats.used++;
          if(this.number!==1 || data.time!==p.time || p.w!==data.image.width ||
              p.h!==data.image.height || p.poses.some(a=>a.slice(0,11).some(Boolean)))
            stats.bad=true;
          // A swapped reply or different dimensions must trigger fresh inference.
          if(mode==='stale')data.prepared=stats.used%2 ?
            {...p,time:p.time-0.125,poses:[]} : {...p,w:p.w+1,poses:[]};
        }
      }
      super.postMessage(data,...args);
    }
  };
}"""


def run(browser, origin, mode, clip):
    page=browser.new_page(viewport={'width':402,'height':874}, is_mobile=True,
                          user_agent='Mozilla/5.0 (Linux; Android 15) Chrome/124.0 Mobile')
    errors=[]
    page.on('pageerror',lambda error:errors.append(str(error)))
    page.on('request',lambda r:errors.append(r.method) if r.method!='GET' or
            not r.url.startswith((origin,'blob:','data:')) else None)
    try:
        page.goto(origin)
        page.evaluate(PROBE,mode)
        if mode=='cancel':
            page.evaluate("""async()=>{
              FitnessWorkout.start('自由训练','徒手深蹲');
              const movie=await(await fetch('/sample.webm')).blob();
              await FitnessClips.save(movie,FitnessWorkout.id(),'徒手深蹲','webm',true);
              window.dispatchEvent(new Event('fitness-clip-ready'));
            }""")
            page.locator('#workout-video-only').click()
            page.locator('#workout-clip').get_by_role('button',name='分析动作',exact=True).first.click()
            page.locator('#count-confirm').click(timeout=20000)
            page.wait_for_function("stats.released===2 && document.querySelector('.clip-count').dataset.state==='idle'",
                                   timeout=20000)
            page.wait_for_timeout(1050)
            assert not page.locator('#count-apply,#count-save').count()
            assert page.evaluate('JSON.parse(localStorage.getItem(storageKey)).logs[0].sets')==0
            assert not errors,errors
            print('PASS cancelled both workers during inference')
            return
        if clip=='pushup':
            review_pushups(page)
        elif clip=='held':
            review(page,'held',120,(5,7.87))
        else:
            review(page,'sample',66,(4.7,7.7,10.7))
        s=page.evaluate('stats')
        assert not errors and not s['bad'],(errors,s['bad'])
        assert s['created']==s['released']==(1 if mode in ('small','serial') else 2),s['released']
        if mode in ('timeout','throw'):
            assert s['used']==0 and s['inferred']==1
        elif mode in ('dual','stale'):
            assert s['used']>0
        else:
            assert not s['inferred']
        if clip=='held':
            assert s['held']>0
        assert s['samples'] and s['results']
        print('PROBE',clip,mode,len(s['samples']),s['used'],s['held'],flush=True)
        return s['samples'],s['results']
    finally:
        page.close()


if __name__=='__main__':
    with serve(ROOT/'android/app/build/generated/fitness') as origin, sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                                   args=['--enable-unsafe-swiftshader'])
        for clip in ('sample','held','pushup'):
            reference=run(browser,origin,'serial',clip)
            for mode in (('dual','small','timeout','throw','stale') if clip=='sample' else ('dual',)):
                assert run(browser,origin,mode,clip)==reference,(clip,mode)
        run(browser,origin,'cancel','sample')
        browser.close()
        print('PASS identical timestamps, retries, marks and complete cycle reports')
