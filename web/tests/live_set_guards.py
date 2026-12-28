"""Draft association, edits and stale writes without starting a pose worker."""
from video_sets import os, partial, ThreadingHTTPServer, Path, Thread, expect, sync_playwright, StaticFiles

DRAFT = "JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))"


def test(browser, origin):
    p = browser.new_page(viewport={'width': 390, 'height': 844}, is_mobile=True)
    p.set_default_timeout(5500)
    errors = []
    p.on('pageerror', lambda e: errors.append(str(e)))
    p.goto(origin+'#train')
    p.evaluate("FitnessWorkout.start('自由训练','徒手深蹲')")
    q = p.locator
    q('#batch-set summary').click()
    q('[name=sets]').fill('3')
    q('[name=amount]').fill('10')
    q('[name=kg]').fill('12')
    q('[name=nextAmount]').fill('6')
    q('[name=nextKg]').fill('20')
    q('#workout-camera').click()
    q('#camera-start').wait_for()
    # Provide the movie record and skip pose analysis. The full recording
    # path with a real worker, count, and second set is covered by live_set.
    p.evaluate("""async()=>{
      ClipCount.startReview=()=>{};
      const owner=FitnessWorkout.id();
      window.newTake=async()=>{
        const id=await FitnessClips.save(new Blob(['sample']),owner,'徒手深蹲','webm');
        return {id,owner};
      };
      window.showTake=clip=>FitnessWorkout.reviewTake(clip,()=>true,()=>{});
      window.first=await newTake();
      await showTake(first);
    }""")
    target=q('dialog [name=target]')
    submit=q('.clip-verification [type=submit]')
    reps=q('dialog [name=reps]')
    weight=q('dialog [name=kg]')
    expect(target).to_have_value('')
    target.select_option('0/1')
    expect(reps).to_have_value('10')
    expect(weight).to_have_value('12')
    reps.fill('9')
    p.evaluate("""()=>{
      const put=Storage.prototype.setItem;
      Storage.prototype.setItem=function(key,...args){
        if(key==='fitness-workout-draft-v1')throw Error('full');
        return put.call(this,key,...args);
      };
      window.restore=()=>Storage.prototype.setItem=put;
    }""")
    submit.click()
    expect(q('.clip-verification [role=status]')).to_contain_text('未记组')
    assert len(p.evaluate(DRAFT+'.entries'))==1
    p.evaluate('void restore()')
    submit.click()
    expect(q('dialog[open]')).to_have_count(0)
    entries=p.evaluate(DRAFT+'.entries')
    assert [e['amount'] for e in entries]==['10','9','10']
    assert entries[1]['videoClipID']==p.evaluate('first.id')
    assert [i for i,e in enumerate(entries) if 'pendingSet' in e]==[2]
    p.evaluate('showTake(first)')
    expect(q('dialog[open]')).to_have_count(0)
    p.evaluate("async()=>{window.second=await newTake();await showTake(second)}")
    target.select_option('new')
    expect(reps).to_have_value('6')
    expect(weight).to_have_value('20')
    submit.click()
    expect(q('dialog[open]')).to_have_count(0)
    entries=p.evaluate(DRAFT+'.entries')
    assert len(entries)==4 and all('pendingSet' not in e for e in entries)
    assert entries[-1]['kg']=='20' and entries[-1]['amount']=='6'
    p.evaluate("async()=>{await showTake(await newTake())}")
    target.select_option('new')
    reps.fill('5')
    p.evaluate("""()=>{
      const key='fitness-workout-draft-v1',d=JSON.parse(localStorage.getItem(key));
      d.entries[0].amount='7';
      localStorage.setItem(key,JSON.stringify(d));
    }""")
    submit.click()
    expect(q('.clip-verification [role=status]')).to_contain_text('训练或机位已变化')
    assert p.evaluate(DRAFT+'.entries[0].amount')=='7'
    assert len(p.evaluate(DRAFT+'.entries'))==4
    assert not errors,errors
    p.close()
    print('PASS manual association, retry, split, pending, duplicate, stale draft')


if __name__=='__main__':
    root=Path(__file__).resolve().parents[1]/'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                test(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
