"""Safety regression for an olive-on-olive outfit with intermittent identity loss.
The complete clip is still recorded. This is not an accuracy or recall test.
"""
from photo_to_report import start_locked, Files, model_files, ROOT, partial, ThreadingHTTPServer, Thread, sync_playwright, expect, os


def run(browser,origin):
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
    assert any(ok for _,ok in cues), 'No confirmed camera frames at all'
    assert any(not ok for _,ok in cues), 'Fixture did not exercise identity loss'
    if not cues[-1][1]:
        expect(q('#coach-control small')).to_contain_text('已暂停')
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
                run(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
