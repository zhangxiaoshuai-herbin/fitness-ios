"""Safety regression for an olive-on-olive outfit with intermittent identity loss.
The complete clip is still recorded. This is not an accuracy or recall test.
"""
import argparse
from pathlib import Path
from photo_to_report import start_locked, Files, model_files, ROOT, partial, ThreadingHTTPServer, Thread, sync_playwright, expect, os


def enable_live(page):
    q=page.locator
    # Desktop runs of APK assets have the Android bridge but no OS audio endpoint.
    native=page.evaluate("!!window.trainingHeadset")
    if native:
        page.evaluate("""()=>{
          window.spoken=[];
          const channel=new MessageChannel();
          channel.port1.onmessage=e=>{
            spoken.push(e.data);
            if(e.data==='on')channel.port1.postMessage('ready');
          };
          window.dispatchEvent(new MessageEvent('message',{data:'training-headset',ports:[channel.port2]}));
        }""")
    q('#coach-mode').select_option('live')
    if native:
        page.wait_for_function("spoken.includes('preview')")
    return native


def check_corrected(browser,origin):
    """Inject decisions only. This checks playback, not recognition accuracy."""
    page,errors=start_locked(browser,origin)
    q=page.locator
    native=enable_live(page)
    q('#coach-mode').select_option('rest')
    q('#camera-confirm').check()
    q('#camera-record').click()
    q('#camera-stop').wait_for()
    page.wait_for_timeout(900)
    expect(q('#training-photo')).to_have_attribute('data-matched','yes')
    page.evaluate("""()=>{
      const {token}=CoachVoice.query();
      CoachVoice.feedback({token,complete:true,issue:'hipsFirst'},true);
      CoachVoice.feedback({token,complete:true,issue:null},true);
    }""")
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
    expect(q('#coach-control small')).to_contain_text('完整分析')
    expect(q('#training-photo')).to_have_attribute('data-matched','yes')
    q('#coach-mode').select_option('live')
    q('#camera-record').click()
    expect(q('#coach-control small')).to_contain_text('脚掌踩稳')
    if native:
        page.wait_for_function("spoken.includes('squat')")
        assert page.evaluate("!spoken.includes('hipsFirst') && !spoken.includes('last_hipsFirst')")
    q('#camera-stop').click()
    expect(q('#camera-saved')).to_contain_text('本次已存 2 段')
    assert not errors,errors
    page.close()
    print("PASS corrected return, no stale end or next cue",flush=True)


def run(browser,origin,slow=False,delay=600):
    page,errors=start_locked(browser,origin)
    q=page.locator
    expect(q('#coach-mode')).to_have_value('off')
    native=enable_live(page)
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
    page.wait_for_timeout(delay)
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
    if native:
        assert page.evaluate("spoken.includes('squat') && !spoken.includes('hipsFirst')")
    print('PASS camera cue, no spurious correction on loss, recording preserved',flush=True)
    page.close()
    return len(completed)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--slow',action='store_true')
    parser.add_argument('--assets',type=Path,help='extracted Android APK assets folder')
    parser.add_argument('--rounds',type=int,default=1)
    parser.add_argument('--corrected',action='store_true',help='also check clearing a simulated previous issue')
    args=parser.parse_args()
    if args.rounds<1:
        parser.error('at least one recording required')
    if args.assets and not (args.assets/'android.js').is_file():
        parser.error('Android bridge missing from the specified assets')
    Files.models={} if args.assets else model_files()
    directory=args.assets or ROOT/'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(directory))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                origin=f'http://127.0.0.1:{server.server_port}/'
                if args.corrected:
                    check_corrected(browser,origin)
                counts=[run(browser,origin,args.slow,600 if args.rounds==1 else 550+33*i)
                        for i in range(args.rounds)]
                print('Observed returns for the same three-squat recording:',counts)
                browser.close()
        finally:
            server.shutdown()
