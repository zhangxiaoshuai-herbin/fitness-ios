"""Safety regression for an olive-on-olive outfit with intermittent identity loss.
The complete clip is still recorded. This is not an accuracy or recall test.
"""
import sys
from photo_to_report import start_locked, Files, model_files, ROOT, partial, ThreadingHTTPServer, Thread, sync_playwright, expect, os


def run(browser,origin,slow=False):
    page,errors=start_locked(browser,origin)
    q=page.locator
    expect(q('#coach-mode')).to_have_value('off')
    q('#coach-mode').select_option('live')
    page.evaluate("""()=>{
      const fn=CoachVoice.feedback;
      window.cues=[];
      CoachVoice.feedback=(event,locked)=>{
        cues.push([event,locked]);fn(event,locked);
      };
    }""")
    if slow:
        # Delay delivery, not capture, and use the original model result.
        # No keypoints, photos or clothing data leave the real worker.
        page.evaluate("""()=>{
          const post=Worker.prototype.postMessage;
          let next=1.25;
          window.stalls=[];
          Worker.prototype.postMessage=function(m,...rest){
            if(m?.coach && m.image){
              const at=performance.now(), row=stalls.at(-1);
              if(row && !row.gap){
                row.gap=Math.round((m.clock-row.clock)*1000);
                row.sent=Math.round(at-row.start);
              }
              if(fixture.currentTime>=next && fixture.currentTime<next+.5 && stalls.length<3){
                next+=3;
                const receive=this.onmessage;
                const sample={start:at,clock:m.clock};
                stalls.push(sample);
                this.onmessage=e=>{
                  sample.ready=Math.round(performance.now()-at);
                  setTimeout(()=>{
                    sample.reply=Math.round(performance.now()-at);
                    receive.call(this,e);
                  },Math.max(0,250-(performance.now()-at)));
                };
              }
            }
            return post.call(this,m,...rest);
          };
        }""")
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    expect(q('#coach-control small')).to_contain_text('脚掌踩稳')
    page.wait_for_timeout(600)
    page.evaluate('fixture.play()')
    page.wait_for_function('fixture.ended',timeout=18000)
    page.wait_for_timeout(550)
    cues=page.evaluate('cues')
    completed=[v for v,ok in cues if ok and v and v['complete']]
    print(len(cues),'samples,',sum(ok for v,ok in cues),'locked,',completed)
    if slow:
        stalls=page.evaluate('stalls')
        print('delayed replies (ms)',stalls)
        assert stalls, 'No controlled delay during live coaching'
        for row in stalls:
            assert row['ready']<240 and 240<=row['reply']<320, row
            assert row['sent']>=row['reply'] and 0<row['gap']<=210, row
        # Ambiguity may stop coaching during this public clip. A shortened
        # session is not evidence of surviving all three slowdowns.
        assert len(stalls)==3, stalls
    assert any(ok for _,ok in cues), 'No confirmed camera frames at all'
    # Always present a genuine ambiguous frame, even if the single-person
    # clip passed without interruption. The same camera keeps recording.
    page.evaluate('''async()=>{
      await new Promise((ok,no)=>{
        fixture.onloadeddata=ok;fixture.onerror=no;
        fixture.src='/samples/squat-two-lanes.mp4';
      });
    }''')
    page.wait_for_function("cues.length>="+str(len(cues)+4)+" && !cues.at(-1)[1]",timeout=7000)
    expect(q('#coach-control small')).to_contain_text('已暂停')
    later=page.evaluate("cues.slice(-3)")
    assert all(not ok and not event for event,ok in later),later
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    assert not page.evaluate('CoachVoice.query()')
    assert not errors,errors
    assert len(completed)<=3 and all(not v['issue'] for v in completed)
    print('PASS camera cue, no spurious correction on loss, recording preserved')


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                run(browser,f'http://127.0.0.1:{server.server_port}/',slow='--slow' in sys.argv)
                browser.close()
        finally:
            server.shutdown()
