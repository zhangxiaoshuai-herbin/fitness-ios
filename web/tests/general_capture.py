"""Exercise real browser capture, calibration and report replay with a synthetic camera."""
import os
import re
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from report_navigation import StaticFiles


# Only the device is simulated. Calibration, MediaRecorder, IndexedDB and playback
# all run through the production code in an isolated browser context.
CAMERA = """
(() => {
  const mock = window.mockCamera = {mode: 'blank', frames: 0};
  navigator.mediaDevices.getUserMedia = async () => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const ctx = canvas.getContext('2d');
    function paint() {
      if (mock.mode === 'frozen') return;
      mock.frames++;
      ctx.fillStyle = '#161616';
      ctx.fillRect(0, 0, 640, 480);
      ctx.fillStyle = '#efefef';
      if (mock.mode === 'texture' || mock.mode === 'left') {
        // Fixed high-contrast background on both sides of the moving subject.
        for (const side of mock.mode === 'left' ? [0] : [0, 460]) {
          for (let y = 0; y < 480; y += 10) {
            for (let x = (y / 10 % 2) * 10; x < 180; x += 20)
              ctx.fillRect(side + x, y, 10, 10);
          }
        }
      } else if (['machine','shift','pair'].includes(mock.mode)) {
        ctx.save();
        ctx.scale(1.6,1.6);
        ctx.translate(mock.mode==='machine'?0:29,0);
        ctx.lineWidth=6;
        ctx.strokeStyle='#dbdcda';
        ctx.stroke(new Path2D('M88 249V63H304V249 M48 249H340'));
        if(mock.mode==='pair'){
          ctx.translate(-58,0);
          ctx.stroke(new Path2D('M77 158H301L322 145H98Z M77 158V169H301V158 M110 169L103 225 M271 169L287 225 M256 235H309V227H256Z'));
        }
        ctx.restore();
      } else if (['rack','markers','blocked'].includes(mock.mode)) {
        // Keep three isolated markers as a negative control. Full equipment
        // needs two uprights and a crossbar away from the marked corners.
        if(mock.mode !== 'markers') {
          ctx.fillRect(140,101,9,298);
          ctx.fillRect(486,101,9,298);
          ctx.fillRect(140,101,355,9);
          if(mock.mode === 'blocked')ctx.clearRect(460,169,50,158);
        }
        for (const point of FitnessEquipment.templates.find(t => t.id === 'rackSide').anchors) {
          ctx.fillRect(point.x * 640, point.y * 480, 6, 38);
          ctx.fillRect(point.x * 640, point.y * 480, 32, 6);
        }
      }
      // A moving center alone must never count as a stable background.
      ctx.fillStyle = '#eb8042';
      ctx.fillRect(270, 155 + 70 * Math.sin(mock.frames / 5), 100, 145);
    }
    paint();
    const timer = setInterval(paint, 50);
    const stream = canvas.captureStream(20);
    const track = stream.getVideoTracks()[0];
    mock.track = track;
    const stop = track.stop.bind(track);
    track.stop = () => { clearInterval(timer); stop(); };
    return stream;
  };
})();
"""


def open_camera(page, origin, movement, template):
    page.goto(origin + '#train')
    page.evaluate("name => FitnessWorkout.start('自由训练', name)", movement)
    expect(page.locator('#workout-entry [name=exercise]')).to_have_value(movement)
    owner = page.evaluate('FitnessWorkout.id()')
    page.locator('#workout-camera').click()
    expect(page).to_have_url(origin + '#camera')
    expect(page.locator('#camera-equipment')).to_have_value(template)
    expect(page.locator('#view')).to_contain_text(movement)
    page.locator('#camera-start').click()
    page.wait_for_function("document.querySelector('#live').readyState >= 2")
    return owner


def mode(page, value):
    page.evaluate('value => { mockCamera.mode = value; }', value)


def wait_past_hold(page):
    # The actual alignment gate requires 1.1 seconds of fresh frames. Stay in
    # each negative case longer than this to catch accidental early unlocks.
    page.wait_for_function('start => mockCamera.frames >= start + 30', arg=page.evaluate('mockCamera.frames'))


def check_free(page, origin):
    movement = '哑铃交替弯举'
    owner = open_camera(page, origin, movement, 'free')
    confirm = page.locator('#camera-confirm')
    record = page.locator('#camera-record')
    stop = page.locator('#camera-stop')
    expect(confirm).to_be_visible()
    expect(confirm).to_have_accessible_name(re.compile('确认.*(入镜|画面内)'))
    for scene in ('blank', 'left'):
        mode(page, scene)
        wait_past_hold(page)
        expect(page.locator('#camera-status')).to_contain_text('两侧缺少参照' if scene == 'blank' else '右侧缺少参照')
        expect(confirm).to_be_disabled()
        expect(record).to_be_disabled()
        expect(stop).not_to_be_visible()

    def steady():
        mode(page, 'texture')
        expect(confirm).to_be_enabled(timeout=10000)
        expect(confirm).not_to_be_checked()
        expect(record).to_be_disabled()
        expect(page.locator('#capture-progress')).to_have_js_property('value', 1)

    steady()
    # Exercise the handler as well as the disabled button. No programmatic
    # click should start recording while the user has not confirmed framing.
    record.dispatch_event('click')
    expect(stop).not_to_be_visible()
    confirm.check()
    expect(record).to_be_enabled()
    page.locator('#live').evaluate('video => video.pause()')
    expect(record).to_be_disabled()
    expect(confirm).not_to_be_checked()
    page.locator('#live').evaluate('video => video.play()')
    steady()
    confirm.check()
    expect(record).to_be_enabled()
    # Also lose the lock on a stalled but still "playing" camera stream.
    mode(page, 'frozen')
    expect(record).to_be_disabled()
    expect(confirm).not_to_be_checked()
    steady()
    confirm.check()
    expect(record).to_be_enabled()
    mode(page, 'left')
    expect(record).to_be_disabled()
    expect(confirm).not_to_be_checked()
    steady()
    confirm.check()
    expect(record).to_be_enabled()
    assert page.locator('#view').evaluate('el => el.scrollWidth <= el.clientWidth + 1')
    if folder := os.getenv('FITNESS_CAMERA_SCREENSHOTS'):
        width = page.viewport_size['width']
        page.screenshot(path=str(Path(folder) / f'free-camera-{width}.png'))
    record.click()
    expect(stop).to_be_visible()
    expect(page.locator('#camera-equipment')).to_be_disabled()
    wait_past_hold(page)
    stop.click()
    expect(page.locator('#camera-saved')).to_contain_text('已保存到本次训练', timeout=10000)
    page.wait_for_function('async id => (await FitnessClips.count(id)) === 1', arg=owner)
    mode(page, 'left')
    expect(page.locator('#camera-status')).to_contain_text('右侧缺少参照')
    expect(page.locator('#camera-saved')).to_contain_text('已保存到本次训练')
    expect(record).to_be_disabled()
    steady()
    expect(page.locator('#camera-status')).to_contain_text('试做一次')
    expect(page.locator('#camera-saved')).to_be_visible()
    expect(stop).not_to_be_visible()
    confirm.check()
    expect(record).to_be_enabled()
    confirm.uncheck()
    expect(record).to_be_disabled()

    page.locator('#camera-back').click()
    expect(page.locator('#workout-entry [name=exercise]')).to_have_value(movement)
    page.wait_for_function("mockCamera.track.readyState === 'ended'")
    title = page.locator('#workout-clip strong')
    expect(title).to_contain_text(movement)
    page.locator('#workout-video-only').click()
    expect(page.locator('.result-page')).to_be_visible()
    expect(title).to_contain_text(movement)
    page.reload()
    expect(title).to_contain_text(movement)
    assert page.evaluate("""id => data.logs.some(log => log.id === id &&
        log.capturedClips === 1 && log.sets === 0)""", owner)
    page.locator('#workout-clip').get_by_role('button', name='回看', exact=True).click()
    page.wait_for_function("document.querySelector('dialog video')?.readyState >= 2")
    expect(page.locator('dialog [name=movement]')).to_have_value(movement)
    expect(page.locator('dialog [name=reps]')).to_have_value('')
    page.locator('dialog').get_by_role('button', name='关闭', exact=True).click()


def check_auto_tripod(page, origin):
    def in_frame(control):
        expect(control).to_be_visible()
        assert control.evaluate("""button => {
            const view = document.querySelector('#camera-viewport').getBoundingClientRect();
            const action = button.getBoundingClientRect();
            return view.top >= 0 && action.bottom <= innerHeight &&
                action.left >= 0 && action.right <= innerWidth;
        }"""), 'The viewfinder and main action should fit without scrolling'

    page.goto(origin + '#camera')
    equipment = page.locator('#camera-equipment')
    expect(equipment).to_have_value('auto')
    in_frame(page.locator('#camera-start'))
    expect(page.locator('#camera-record')).to_be_hidden()
    page.locator('#camera-start').click()
    page.wait_for_function("document.querySelector('#live').readyState >= 2")
    viewport = page.locator('#camera-viewport')
    record = page.locator('#camera-record')
    status = page.locator('#camera-status')
    mode(page, 'pair')
    expect(status).to_contain_text('多种器械')
    expect(viewport).to_have_attribute('data-guide', 'auto')
    expect(record).to_be_disabled()
    mode(page, 'shift')
    expect(status).to_contain_text('向右')
    expect(viewport).to_have_attribute('data-guide', 'rackSide')
    expect(record).to_be_disabled()
    mode(page, 'machine')
    expect(record).to_be_enabled(timeout=10000)
    expect(equipment).to_have_value('auto')
    expect(page.locator('.ref-marker,#point-layer,#camera-reset,#camera-undo')).to_have_count(0)
    in_frame(record)
    expect(page.locator('#guide-title')).to_contain_text('深蹲架')
    expect(page.locator('#guide-text')).to_be_hidden()
    page.locator('#guide-title').click()
    expect(page.locator('#guide-text')).to_be_visible()
    page.locator('#guide-title').click()
    page.locator('#view').evaluate('el => el.scrollTop = 0')
    record.click()
    duration = page.locator('#camera-duration')
    expect(duration).to_be_visible()
    expect(page.locator('#capture-label')).to_have_text('录像中')
    in_frame(page.locator('#camera-stop'))
    wait_past_hold(page)
    page.wait_for_function("Number(document.querySelector('#camera-duration').dataset.elapsed) >= 1")
    expect(duration.locator('time')).not_to_have_text('00:00')
    page.locator('#camera-stop').click()
    expect(duration).to_be_hidden()
    expect(page.locator('#camera-saved')).to_contain_text('已保存', timeout=10000)
    expect(status).to_contain_text('已沿用上组取景')
    expect(record).to_be_enabled()
    expect(record).to_have_text('录下一组')
    in_frame(record)
    wait_past_hold(page)
    expect(status).to_contain_text('已沿用上组取景')
    mode(page, 'shift')
    expect(record).to_be_disabled()
    expect(status).to_contain_text('向右')
    mode(page, 'machine')
    expect(record).to_be_enabled(timeout=10000)
    expect(status).not_to_contain_text('沿用')
    assert page.locator('#view').evaluate('el => el.scrollWidth <= el.clientWidth + 1')


def check_rack(page, origin):
    open_camera(page, origin, '杠铃背蹲', 'rackSide')
    equipment = page.locator('#camera-equipment')
    record = page.locator('#camera-record')
    confirm = page.locator('#camera-confirm')
    mode(page, 'markers')
    wait_past_hold(page)
    expect(equipment.locator('option[value=free]')).to_have_count(0)
    expect(equipment.locator('option')).to_have_count(1)
    expect(equipment).to_be_disabled()
    expect(equipment).to_have_value('rackSide')
    expect(confirm).not_to_be_visible()
    expect(record).to_be_disabled()
    viewport = page.locator('#camera-viewport')
    viewport.scroll_into_view_if_needed()
    expect(page.locator('.ref-marker,#point-layer,#camera-reset,#camera-undo')).to_have_count(0)
    expect(page.locator('#camera-status')).to_contain_text('左立柱')
    expect(page.locator('.machine-outline .miss')).to_have_count(1)
    mode(page, 'rack')
    expect(record).to_be_enabled(timeout=10000)
    mode(page, 'blocked')
    expect(record).to_be_disabled()
    expect(page.locator('#camera-status')).to_contain_text('右立柱')
    mode(page, 'rack')
    expect(record).to_be_enabled(timeout=10000)


def check_personal_movement(page, origin):
    # The shorter curl name is a custom entry, distinct from the bundled variants.
    page.goto(origin + '#train')
    page.evaluate("""() => {
        const item = {name:'哑铃弯举', area:'手臂', gear:'哑铃', unit:'次', cue:'', aliases:''};
        localStorage.setItem(personalMovementPrefix + movementNameKey(item.name), JSON.stringify(item));
    }""")
    page.reload()
    open_camera(page, origin, '哑铃弯举', 'free')
    equipment = page.locator('#camera-equipment')
    record = page.locator('#camera-record')
    confirm = page.locator('#camera-confirm')
    mode(page, 'texture')
    expect(confirm).to_be_enabled(timeout=10000)
    confirm.check()
    expect(record).to_be_enabled()
    equipment.select_option('rackSide')
    mode(page, 'rack')
    expect(record).to_be_enabled(timeout=10000)
    expect(page.locator('#point-layer .marked')).to_have_count(0)
    equipment.select_option('free')
    mode(page, 'texture')
    expect(confirm).to_be_enabled(timeout=10000)
    expect(confirm).not_to_be_checked()
    expect(record).to_be_disabled()
    expect(page.locator('#view')).to_contain_text('哑铃弯举')


def check_android_encoder(page, origin):
    owner = open_camera(page, origin, '徒手深蹲', 'free')
    mode(page, 'texture')
    page.evaluate("""() => {
        Object.defineProperty(navigator, 'userAgent', {value:'Android WebView'});
        const Recorder=window.MediaRecorder;
        window.codecs=[];
        window.MediaRecorder=class extends Recorder {
            constructor(stream,opts){
                codecs.push(opts?.mimeType);
                if(codecs.length===3)throw Error('VP8 setup rejected');
                super(stream,opts);
            }
            start(ms){
                if(codecs.length!==2)return super.start(ms);
                // A device can advertise support then produce no data.
                setTimeout(()=>{this.onerror?.(new Event('error'));this.onstop();},100);
            }
        };
    }""")
    q=page.locator
    for attempt in range(3):
        expect(q('#camera-confirm')).to_be_enabled(timeout=10000)
        q('#camera-confirm').check()
        q('#camera-record').click()
        if attempt==1:
            expect(q('#camera-saved')).to_contain_text('没有录到视频')
            wait_past_hold(page)
            expect(q('#camera-saved')).to_contain_text('没有录到视频')
            expect(q('#camera-download')).to_be_hidden()
            assert page.evaluate('id=>FitnessClips.count(id)',owner)==1
        else:
            expect(q('#camera-stop')).to_be_visible()
            wait_past_hold(page)
            q('#camera-stop').click()
            expect(q('#camera-saved')).to_contain_text('已保存到本次训练')
            expect(q('#camera-download')).to_be_visible()
    assert page.evaluate('id=>FitnessClips.count(id)',owner)==2
    assert page.evaluate('codecs')==['video/webm;codecs=vp8']*3+['video/webm;codecs=vp9']


def check_catalog(page, origin):
    page.goto(origin + '#camera')
    page.locator('#camera-equipment').wait_for()
    # Feed all 520 routes to the real view without writing hundreds of entries
    # to the browser's throttled history API. The next tests use real navigation.
    summary = page.evaluate("""() => {
        const presets = new Map(Object.entries({
          '杠铃背蹲':'rackSide', '杠铃卧推':'bench', '高位下拉':'pulldown',
          '腿举':'legpress', '俯卧撑':'mat', '平板支撑':'mat', '单臂哑铃划船':'bench'
        }));
        let route, guided = 0;
        Object.defineProperty(history, 'state', {configurable:true, get:()=>route});
        history.replaceState = next => {route=next;};
        try {
            const box = document.createElement('div');
            for (const item of availableMovements()) {
                const expected = presets.get(item.name) ?? 'free';
                FitnessCamera.enterForWorkout(item.name);
                box.innerHTML = FitnessCamera.view();
                if (route.fitnessCameraExercise !== item.name ||
                    route.fitnessCameraEquipment !== expected ||
                    box.querySelector('#camera-equipment').value !== expected ||
                    Boolean(box.querySelector('#camera-confirm')) !== (expected === 'free') ||
                    !box.textContent.includes(item.name)) throw Error('Wrong camera view for ' + item.name);
                if (expected !== 'free') guided++;
            }
            return {count:availableMovements().length, guided};
        } finally {
            delete history.state;
            delete history.replaceState;
        }
    }""")
    assert summary == {'count': 520, 'guided': 7}, summary


def check_direct_guide(page, origin):
    page.goto(origin + '#train')
    page.locator('[data-action=exercise][data-exercise="0"]').click()
    page.locator('dialog [data-action=guide]').click()
    expect(page.locator('#camera-equipment')).to_have_value('free')
    expect(page.locator('#view')).to_contain_text('徒手深蹲')
    page.reload()
    expect(page.locator('#camera-confirm')).to_be_disabled()
    expect(page.locator('#view')).to_contain_text('徒手深蹲')
    page.locator('#camera-back').click()
    page.locator('[data-action=exercise][data-exercise="1"]').click()
    page.locator('dialog [data-action=guide]').click()
    expect(page.locator('#camera-equipment')).to_have_value('mat')
    expect(page.locator('#camera-confirm')).to_have_count(0)
    expect(page.locator('#view')).to_contain_text('俯卧撑')
    # Even a stale selection in history must resolve to the right equipment.
    page.evaluate("history.replaceState({...history.state,fitnessCameraEquipment:'bench'},'')")
    page.reload()
    expect(page.locator('#camera-equipment')).to_have_value('mat')
    expect(page.locator('#camera-equipment')).to_be_disabled()


def check(browser, origin):
    for scenario, width in [(check_android_encoder, 402), (check_catalog, 402), (check_direct_guide, 402), (check_auto_tripod, 402), (check_auto_tripod, 320), (check_rack, 402), (check_free, 402), (check_free, 320), (check_personal_movement, 402)]:
        context = browser.new_context(viewport={'width': width, 'height': 874 if width == 402 else 640},
                                      timezone_id='Asia/Shanghai')
        try:
            errors = []
            page = context.new_page()
            page.on('pageerror', lambda error: errors.append(str(error)))
            page.set_default_timeout(10000)
            page.add_init_script(CAMERA)
            scenario(page, origin)
            assert not errors, errors
            print('PASS', scenario.__name__, width, flush=True)
        finally:
            context.close()


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(StaticFiles, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required', '--disable-background-timer-throttling'])
                check(browser, f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
