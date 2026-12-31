"""Use the real guide on a generated rack. The pose replies are controlled."""
from rack_capture import (ROOT, ASSET, StaticFiles, ThreadingHTTPServer, Thread, partial,
                          sync_playwright, expect, os, Path)
from general_capture import CAMERA

POSE="""()=>{
  const box={x:.41,y:.18,width:.20,height:.33};
  window.starts=window.photos=0;
  const original=MediaRecorder.prototype.start;
  MediaRecorder.prototype.start=function(...a){
    starts++;window.startedAt=performance.now();return original.apply(this,a);
  };
  window.Worker=class {
    terminate(){this.closed=true}
    postMessage({image,check,opening},transfer){
      if(opening){
        window.samples=opening.length;
        opening.forEach(x=>x.close());
        const port=transfer.at(-1);
        const third=window.observation==='swap'?{...box,x:.25}:box;
        setTimeout(()=>port.postMessage({first:box,second:box,third}),1250);
        return;
      }
      if(image && !check)photos++;
      image?.close();
      const phase=window.observation;
      let data=!image?{ready:true}:!check?
        {solo:true,options:[{box,cue:{}}]}:
        {count:1,solo:true,match:box};
      if(image && !check && ['pair','cropped'].includes(phase)){
        data={solo:false,options:[{box,cue:{}},{box:{...box,x:phase==='pair'?.69:1.2},cue:{}}]};
      }
      if(check){
        if(phase==='empty')data={count:0,solo:false};
        if(phase==='different')data.match=null;
        if(phase==='otherLane')data.match={...box,x:.27};
        if(phase==='crowd')data={count:2,solo:false,match:box};
        if(phase==='uncertain')data.retry=box;
        if(phase==='partial')data.crowded=true;
      }
      const slow=['slow','swap','moving','late','overdue'].includes(phase);
      if(slow)data.inferenceMs=phase==='late'?60:phase==='overdue'?980:585;
      setTimeout(()=>{if(!this.closed)this.onmessage({data})},
        phase==='medium'?305:phase==='stale'?480:phase==='overdue'?985:slow?590:20);
    }
  };
}"""


def run(browser, origin, case):
    p=browser.new_page(viewport={'width':320,'height':667},is_mobile=True)
    errors=[]
    p.on('pageerror',lambda e: errors.append(str(e)))
    p.goto(origin+'#train')
    full=case=='lockFull'
    p.evaluate("name=>FitnessWorkout.start('自由训练',name)",'徒手深蹲' if full else '杠铃背蹲')
    q=p.locator
    q('#workout-camera').click()
    camera=ASSET.read_text(encoding='utf8').replace(
        'function paint(){','function paint(){g.setTransform(2,0,0,2,window.rackShift||0,0);')
    if case in ['slow','swap','moving','stale','late','overdue']:
        # A fixed subject with fresh frames. The original camera animates
        # a bright marker in the corner, which counts as movement too.
        camera=camera.replace('rect(12+(frame++%24)*4,','frame++;rect(12,')
    if case=='moving':
        camera=camera.replace("if(window.rackMode==='covered')",
          "rect(188,178,25,22,frame%4<2?'#fff':'#000');if(window.rackMode==='covered')")
    p.evaluate(CAMERA if full else camera)
    p.evaluate(POSE)
    p.evaluate("mockCamera.mode='texture'" if full else "window.rackMode='ready'")
    q('#camera-start').click()
    confirm=q('#camera-confirm')
    expect(confirm if full else q('#camera-record')).to_be_enabled(timeout=11000)
    if case in ('pair','cropped'):
        p.evaluate('s=>window.observation=s',case)
    q('#photo-action').click()
    timed=q('#photo-timed')
    if case in ('pair','cropped'):
        expect(q('#training-photo')).to_have_attribute('data-mode','confirm',timeout=12000)
        expect(q('button.photo-person')).to_have_count(2 if case=='pair' else 1)
        expect(q('#photo-action')).to_be_disabled()
        expect(timed).to_be_hidden()
        expect(q('.photo-solo')).to_have_count(0)
        q('button.photo-person').last.click()
        expect(q('#photo-action')).to_be_enabled()
        expect(timed).to_be_hidden()
        assert p.evaluate('starts')==0 and not errors,errors
        p.close()
        print('PASS',case,flush=True)
        return
    expect(timed).to_be_visible(timeout=12000)
    expect(timed).to_have_text('是我，已入镜 · 5 秒后录' if full else '是我，5 秒后录')
    expect(q('.photo-solo')).to_be_visible()
    expect(q('#photo-overlay button')).to_have_count(0)
    assert p.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    p.evaluate('s=>window.observation=s',case)
    row=q('#training-photo')
    if case in ('lockOnly','lockFull','cancel','cancelMove','lockCrowd','lockPartial'):
        if case in ('cancel','cancelMove'):
            timed.click()
            expect(row).to_have_attribute('data-mode','waiting')
            q('#photo-secondary').click()
        else:
            expect(q('#photo-action')).to_have_text('只锁定，稍后拍')
            q('#photo-action').click()
        expect(row).to_have_attribute('data-mode','tracking')
        if case in ('cancelMove','lockCrowd','lockPartial'):
            expect(timed).to_be_visible()
            if case=='cancelMove':
                p.evaluate("window.rackShift=96")
                expect(q('#camera-record')).to_be_disabled()
            else:
                p.evaluate('s=>window.observation=s','crowd' if case=='lockCrowd' else 'partial')
            expect(timed).to_be_hidden()
            p.evaluate("window.observation='solo';window.rackShift=0")
            expect(q('#camera-record')).to_be_enabled(timeout=7000)
            # Even restoring the old view cannot revive the first-shot shortcut.
            p.wait_for_timeout(6000)
            expect(timed).to_be_hidden()
            expect(q('#photo-hint')).not_to_contain_text('回到原位后自动核对本人')
            timed.dispatch_event('click')
            expect(row).to_have_attribute('data-mode','tracking')
            assert p.evaluate('[starts,photos]')==[0,1]
            assert not errors,errors
            p.close()
            print('PASS',case,flush=True)
            return
        if full:
            expect(confirm).to_be_visible()
            expect(confirm).not_to_be_checked()
            expect(q('#camera-record')).to_be_disabled()
            timed.dispatch_event('click')
            expect(row).to_have_attribute('data-mode','tracking')
            expect(confirm).not_to_be_checked()
        # Neither confirming a photo nor an abandoned countdown starts a take.
        p.wait_for_timeout(6000)
        assert p.evaluate('[starts,photos]')==[0,1]
        if full:
            confirm.check()
        expect(timed).to_be_visible()
        expect(timed).to_be_enabled()
        expect(timed).to_have_text('延时 5 秒')
        if case=='cancel':
            expect(q('#photo-hint')).to_contain_text('回到原位后自动核对本人')
            expect(q('#photo-verify')).to_be_visible()
            assert p.evaluate('''()=>{
                const bg=id=>getComputedStyle(document.querySelector(id)).backgroundColor;
                return bg('#photo-timed')!==bg('#photo-verify') &&
                  bg('#photo-verify')===bg('#camera-record') &&
                  document.documentElement.scrollWidth<=innerWidth+1;
            }''')
        timed.evaluate("""button=>button.addEventListener('click',()=>{
          window.retryAt=performance.now();
        },{capture:true,once:true})""")
        timed.click()
        expect(row).to_have_attribute('data-mode','waiting')
        expect(q('#camera-analyze')).to_be_visible(timeout=10500)
        assert p.evaluate('startedAt-retryAt')>=5000
        p.wait_for_timeout(1300)
        q('#camera-stop').click()
        p.wait_for_function('!!FitnessCamera.videoFor(FitnessWorkout.id())')
        assert p.evaluate('[starts,photos]')==[1,1]
        assert not errors,errors
        p.close()
        print('PASS',case,flush=True)
        return
    timed.click()
    if case in ('medium','slow','swap'):
        expect(q('#camera-analyze')).to_be_visible(timeout=10500)
        assert p.evaluate('starts')==1
        p.wait_for_function('window.samples===3')
        p.wait_for_timeout(1500)
        q('#camera-stop').click()
        p.wait_for_function('!!FitnessCamera.videoFor(FitnessWorkout.id())')
        assert p.evaluate('FitnessCamera.videoFor(FitnessWorkout.id()).verified')==(case!='swap')
        assert not errors,errors
        p.close()
        print('PASS',case,flush=True)
        return
    if case=='move':
        p.evaluate("window.rackShift=96")
        expect(q('#camera-record')).to_be_disabled()
    elif case=='leave':
        q('#camera-back').click()
        q('#workout-camera').wait_for()
    elif case=='end':
        p.evaluate("localStorage.removeItem('fitness-workout-draft-v1')")
    elif case=='freeze':
        p.evaluate("document.querySelector('#live').pause()")
    if case not in ['end','leave']:
        expect(row).not_to_have_attribute('data-mode','waiting',timeout=10000)
    p.evaluate("window.observation='solo';window.rackShift=0")
    if case in ['move','leave','end','freeze','crowd','partial']:
        p.wait_for_timeout(6000)
    else:
        p.wait_for_timeout(500)
    assert p.evaluate('starts')==0,(case,p.evaluate('starts'))
    if case in ('move','crowd','partial'):
        expect(q('#camera-record')).to_be_enabled(timeout=7000)
        expect(timed).to_be_hidden()
        timed.dispatch_event('click')
        expect(row).not_to_have_attribute('data-mode','waiting')
    if case=='end':
        expect(q('#live')).to_have_js_property('srcObject',None)
    assert not errors,errors
    p.close()
    print('PASS',case,flush=True)


if __name__=='__main__':
    root=Path(os.environ.get('FITNESS_DIST',ROOT/'web/dist'))
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                b=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                for case in os.getenv('CASES','pair cropped cancel lockOnly lockFull cancelMove lockCrowd lockPartial move leave end freeze crowd partial empty different otherLane uncertain stale medium slow swap moving late overdue').split():
                    run(b,f'http://127.0.0.1:{server.server_port}/',case)
                b.close()
        finally:
            server.shutdown()
