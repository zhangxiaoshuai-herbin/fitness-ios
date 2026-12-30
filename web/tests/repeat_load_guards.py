"""Browser accounting only. Simulate verified openings, then change a prerequisite."""
from pathlib import Path
from live_set import (Files, ROOT, ThreadingHTTPServer, partial, Thread, sync_playwright,
                      expect, os, DRAFT, model_files)


SETUP = """async name=>{
    window.movie=await (await fetch('/samples/squat-observed.mp4')).blob();
    window.Worker=class {
      terminate(){}
      postMessage({type,image,prepared}){
        image?.close();prepared?.close?.();
        const box={x:.2,y:.2,width:.5,height:.5};
        const data=type==='preview'?{options:[{box,selectable:true}]}:
          type==='finish'?{marks:[3000,6500],cycles:[
            {start:1200,bottom:2100,end:3000,angle:80},
            {start:4100,bottom:5100,end:6500,angle:78}]}:{ok:true};
        queueMicrotask(()=>this.onmessage?.({data}));
      }
    };
    FitnessWorkout.start('自由训练',name);
    const owner=FitnessWorkout.id();
    window.lock=Symbol();
    TrainingPhoto.lockFor=()=>lock;
    window.take=async (mode='normal')=>{
      const hint={owner,subjectHintMs:100,subjectHint:{x:.2,y:.2,width:.5,height:.5}};
      const movement=mode==='switch'?'高位下拉':name;
      const id=await FitnessClips.save(movie,owner,movement,'mp4',false,hint);
      const source={owner,id,verified:mode!=='manual'};
      const prior=mode==='skip'?null:window.prior;
      await FitnessWorkout.reviewTake(source,()=>true,(amount,kg,label,direct)=>{
        window.prior=direct && kg>0 ? {id,owner,name:label,lock}:null;
      },prior);
    };
}"""


def check(browser, origin, scenario, movement='杠铃背蹲'):
    p=browser.new_page(viewport={'width':320,'height':730},is_mobile=True)
    p.set_default_timeout(13000)
    errors=[]
    p.on('pageerror',lambda e:errors.append(str(e)))
    p.goto(origin+'#train')
    p.evaluate(SETUP,movement)
    q=p.locator
    q('#workout-camera').click()
    q('#camera-start').wait_for()
    p.evaluate("take()")
    expect(q('#count-save')).to_have_text('保存这组 · 2 次')
    q('#count-apply').click()
    if scenario!='empty':
        q('dialog [name=kg]').fill('42.5')
    q('.clip-verification [type=submit]').click()
    expect(q('dialog[open]')).to_have_count(0)
    if scenario=='different':
        p.evaluate('window.lock=Symbol()')
    p.evaluate('mode=>take(mode)',scenario)
    if scenario=='manual':
        q('#count-confirm').click()
    if scenario in ('switch','empty','different','skip','manual','bodyweight'):
        expect(q('#count-save')).to_have_text('保存这组 · 2 次')
        q('#count-apply').click()
        expect(q('dialog [name=kg]')).to_have_value('')
    else:
        expect(q('#count-save')).to_have_text('沿用上组 42.5 kg，记 2 次')
        assert p.evaluate("document.querySelector('#count-save').getBoundingClientRect().right<=innerWidth")
        assert len(p.evaluate(DRAFT+'.entries'))==1
        if scenario in ('stale','unlock','missing'):
            if scenario=='stale':
                p.evaluate("""()=>{let k='fitness-workout-draft-v1',d=JSON.parse(localStorage.getItem(k));
                                d.entries[0].kg='25';localStorage.setItem(k,JSON.stringify(d));}""")
            elif scenario=='missing':
                p.evaluate("""()=>{const f=FitnessClips.belongsTo;
                    FitnessClips.belongsTo=(id,owner)=>id===prior.id?Promise.resolve(false):f(id,owner);}""")
            else:
                p.evaluate('window.lock=Symbol()')
            q('#count-save').click()
            expect(q('dialog')).to_contain_text('上组记录已变化')
            assert len(p.evaluate(DRAFT+'.entries'))==1
            if scenario=='stale':
                assert p.evaluate(DRAFT+'.entries[0].kg')=='25'
        else:
            q('#count-apply').click()
            load=q('dialog [name=kg]')
            expect(load).to_have_value('42.5')
            load.fill('' if scenario=='clear' else '50')
            q('.clip-verification [type=submit]').click()
            expect(q('dialog[open]')).to_have_count(0)
            assert p.evaluate(DRAFT+'.entries.map(e=>e.kg)')==['42.5','' if scenario=='clear' else '50']
    assert not errors, errors
    print('PASS',scenario,movement,flush=True)
    p.close()


if __name__=='__main__':
    Files.models=model_files()
    root=Path(os.environ.get('FITNESS_DIST',ROOT/'dist'))
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                for case in ['stale','unlock','missing','clear','switch','different','skip','manual','empty']:
                    check(browser,f'http://127.0.0.1:{server.server_port}/',case)
                check(browser,f'http://127.0.0.1:{server.server_port}/','edit','高位下拉')
                check(browser,f'http://127.0.0.1:{server.server_port}/','bodyweight','徒手深蹲')
                browser.close()
        finally:
            server.shutdown()
