from pathlib import Path
import subprocess
import os
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
server_code = """
import http from 'node:http';
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import app from './dist/server/index.js';
const db=new DatabaseSync(':memory:');db.exec(readFileSync('drizzle/0001_station.sql','utf8'));
const DB={prepare(query){const st=db.prepare(query); return {bind(...values){
const args=values.map(v=>v instanceof ArrayBuffer?new Uint8Array(v):v);
const params=/\\?[1-9]/.test(query)?[Object.fromEntries(args.map((v,i)=>['?'+(i+1),v]))]:args;
return {run:()=>st.run(...params),all:()=>({results:st.all(...params)}),first(k){const r=st.get(...params);return k?r?.[k]:r}}}}}};
const server=http.createServer(async(req,res)=>{
const data=[];for await(const chunk of req)data.push(chunk);
const response=await app.fetch(new Request('http://127.0.0.1:'+server.address().port+req.url,
{headers:req.headers,method:req.method,body:data.length?Buffer.concat(data):undefined}),{DB});
res.writeHead(response.status,Object.fromEntries(response.headers));res.end(Buffer.from(await response.arrayBuffer()));
}).listen(0,'127.0.0.1',()=>console.log(server.address().port));
"""
bootstrap=r"""
(() => {
  let stream, timer;
  window.mockCamera={mode:'edges', dimensions:[640,480], deny:false};
  navigator.mediaDevices.getUserMedia=async () => {
    if(mockCamera.deny) throw new DOMException('Permission denied','NotAllowedError');
    const c=document.createElement('canvas');
    [c.width,c.height]=mockCamera.dimensions;
    const ctx=c.getContext('2d');
    const paint=()=>{
      const w=Math.min(c.width,c.height*4/3), h=w*3/4;
      const ox=(c.width-w)/2, oy=(c.height-h)/2;
      const id=mockCamera.equipment || FitnessEquipment.templates[0].id;
      const pts=FitnessEquipment.templates.find(t=>t.id===id).anchors;
      ctx.fillStyle='#242424';ctx.fillRect(0,0,c.width,c.height);
      if(mockCamera.mode!=='blank') {
        ctx.fillStyle='#ddd';
        for(const a of pts){
          const x=ox+w*(a.x+(mockCamera.mode==='shift'? .10:0)), y=oy+h*a.y;
          ctx.fillRect(x,y,6,38);ctx.fillRect(x,y,32,6);
        }
      }
      ctx.fillStyle='rgb('+((Date.now()>>2)%240)+',10,10)';
      ctx.fillRect(0,0,1,1);
    };
    paint();clearInterval(timer);timer=setInterval(paint,60);
    stream=c.captureStream(20);
    mockCamera.stream=stream;
    return stream;
  };
})();
"""
server = subprocess.Popen(['node','--input-type=module','-e',server_code],cwd=root,stdout=subprocess.PIPE,text=True)
try:
    port=int(server.stdout.readline())
    url=f'http://127.0.0.1:{port}/'
    with sync_playwright() as pw:
        br=pw.chromium.launch(executable_path=os.environ.get('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),args=['--autoplay-policy=no-user-gesture-required','--disable-background-timer-throttling'])
        def page(who):
            pg=br.new_context(viewport={'width':402,'height':874},extra_http_headers={'oai-authenticated-user-id':who}).new_page()
            pg.set_default_timeout(18000)
            pg.on('pageerror',lambda e: print('Page error:',e,flush=True))
            return pg
        host=page('operator')
        host.add_init_script(bootstrap)
        host.goto(url+'#station')
        pick=host.get_by_label('这台设备拍什么')
        assert pick.input_value()==''
        pick.select_option('legpress')
        host.reload()
        assert pick.input_value()=='legpress'
        host.locator('#station-open').click()
        host.locator('#station-code svg').wait_for()
        link=host.locator('#station-link').get_attribute('href')
        import cv2
        import numpy as np
        image=cv2.imdecode(np.frombuffer(host.locator('#station-code svg').screenshot(),dtype=np.uint8),cv2.IMREAD_GRAYSCALE)
        decoded,_,_=cv2.QRCodeDetector().detectAndDecode(image)
        assert decoded==link, 'The QR image must decode to the exact one-use invitation'
        assert link.endswith('/legpress') and pick.is_disabled()
        a=page('first')
        b=page('second')
        b.goto(decoded.rsplit('/',1)[0]+'/pushup')
        assert b.locator('#camera-equipment').input_value()=='mat'
        assert b.locator('#camera-equipment').is_disabled()
        assert b.get_by_role('heading',name='俯卧撑的动作取景').is_visible()
        a.goto(url+'#train')
        a.evaluate("FitnessWorkout.start('自由训练','腿举')")
        a.locator('#workout-entry').wait_for()
        workout_id=a.evaluate('FitnessWorkout.id()')
        host.evaluate("mockCamera.equipment='legpress'")
        a.goto(decoded.rsplit('/',1)[0]+'/squat')
        assert a.locator('#camera-equipment').input_value()=='rackSide'
        a.goto(decoded)
        assert a.locator('#camera-equipment').input_value()=='legpress'
        assert a.get_by_role('heading',name='腿举的动作取景').is_visible()
        assert a.locator('#camera-equipment').is_disabled()
        assert not a.locator('#camera-attach').is_checked()
        a.locator('#camera-attach').check()
        a.get_by_role('button',name='确认连接工位').click()
        a.wait_for_function("document.querySelector('#live').videoWidth>0")
        faults=[]
        def break_first_heartbeat(route):
            if not faults:
                faults.append(route.request.url)
                route.fulfill(status=503,json={'message':'test'})
            else:
                route.continue_()
        a.route('**/api/station/viewer',break_first_heartbeat)
        b.goto(link)
        b.get_by_role('button',name='确认连接工位').click()
        b.wait_for_function("document.querySelector('#camera-status').textContent.includes('新二维码')")
        assert a.locator('#camera-record').is_disabled()
        a.locator('#camera-viewport').scroll_into_view_if_needed()
        box=a.locator('#camera-viewport').bounding_box()
        for point in a.evaluate("FitnessEquipment.templates.find(t=>t.id==='legpress').anchors"):
            a.mouse.click(box['x']+point['x']*box['width'],box['y']+point['y']*box['height'])
        a.locator('#camera-record').click()
        a.wait_for_timeout(2300)
        assert faults and a.locator('#camera-stop').is_visible()
        host.route('**/api/station/eject',lambda route:route.fulfill(status=503,json={}),times=1)
        host.locator('#station-end').click()
        host.wait_for_function("mockCamera.stream.getVideoTracks()[0].readyState==='ended'")
        a.wait_for_function("document.querySelector('#camera-status').textContent.includes('已保存')")
        assert '工位连接已结束' in a.locator('#camera-status').inner_text()
        assert a.get_by_role('button',name='请重新扫码').is_disabled()
        assert a.locator('#camera-download').evaluate("async a=>(await (await fetch(a.href)).blob()).size>0")
        a.locator('#camera-back').click()
        a.get_by_role('button',name='仅用录像完成').click()
        a.locator('.result-page').wait_for()
        assert a.evaluate('(id)=>data.logs.some(log=>log.id===id && log.sets===0 && log.capturedClips===1)',workout_id)
        a.reload()
        a.get_by_role('button',name='回看',exact=True).click()
        a.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
        a.locator('dialog').get_by_role('button',name='关闭').click()
        assert host.locator('#station-open').inner_text()=='关闭工位'
        host.wait_for_function("(old)=>!document.querySelector('#station-link').hidden && document.querySelector('#station-link').href!==old",arg=link)
        fresh=host.locator('#station-link').get_attribute('href')
        assert fresh.rsplit('/',2)[0]==link.rsplit('/',2)[0] and fresh.endswith('/legpress')
        # A transient camera failure only ends that participant's turn.
        host.evaluate("mockCamera.deny=true")
        b.goto(fresh)
        b.get_by_role('button',name='确认连接工位').click()
        b.get_by_role('button',name='请重新扫码').wait_for()
        host.wait_for_function("(old)=>!document.querySelector('#station-link').hidden && document.querySelector('#station-link').href!==old",arg=fresh)
        assert host.locator('#station-open').inner_text()=='关闭工位'
        host.evaluate("mockCamera.deny=false")
        b.goto(url+'#train')
        b.evaluate("FitnessWorkout.start('自由训练','腿举')")
        b.locator('#workout-entry').wait_for()
        second_id=b.evaluate('FitnessWorkout.id()')
        assert second_id!=workout_id
        b.goto(host.locator('#station-link').get_attribute('href'))
        assert b.locator('#camera-equipment').is_disabled()
        assert b.locator('#camera-equipment').input_value()=='legpress'
        b.locator('#camera-attach').check()
        b.get_by_role('button',name='确认连接工位').click()
        b.wait_for_function("document.querySelector('#live').videoWidth>0")
        assert b.locator('#camera-download').is_hidden()
        viewport=b.locator('#camera-viewport')
        viewport.scroll_into_view_if_needed()
        rect=viewport.bounding_box()
        for point in b.evaluate("FitnessEquipment.templates.find(t=>t.id==='legpress').anchors"):
            b.mouse.click(rect['x']+point['x']*rect['width'],rect['y']+point['y']*rect['height'])
        b.locator('#camera-record').click()
        b.wait_for_timeout(1500)
        b.evaluate("""Object.defineProperty(document,'hidden',{configurable:true,get:()=>true});
                    document.dispatchEvent(new Event('visibilitychange'));""")
        b.wait_for_function("!document.querySelector('#live').srcObject")
        host.wait_for_function("mockCamera.stream.getVideoTracks()[0].readyState==='ended'")
        b.wait_for_function("document.querySelector('#camera-status').textContent.includes('已保存')")
        assert b.locator('#camera-download').is_visible()
        host.wait_for_function("!document.querySelector('#station-link').hidden")
        # Rescanning in the same open tab and the same workout starts a clean capture preview.
        b.evaluate("url=>{delete document.hidden; location.hash=new URL(url).hash;}",host.locator('#station-link').get_attribute('href'))
        b.get_by_role('button',name='确认连接工位').wait_for()
        b.locator('#camera-attach').check()
        assert b.locator('#camera-download').is_hidden()
        b.locator('#camera-back').click()
        b.get_by_role('button',name='仅用录像完成').click()
        b.locator('.result-page').wait_for()
        for pg,own,other in ((a,workout_id,second_id),(b,second_id,workout_id)):
            pg.reload()
            assert pg.evaluate('([own,other])=>data.logs.some(l=>l.id===own && l.capturedClips===1) && !data.logs.some(l=>l.id===other)',[own,other])
            assert pg.evaluate('async ([own,other])=>[await FitnessClips.count(own),await FitnessClips.count(other)]',[own,other])==[1,0]
            pg.get_by_role('button',name='回看',exact=True).click()
            pg.wait_for_function("document.querySelector('dialog video')?.readyState>=2")
            pg.locator('dialog').get_by_role('button',name='关闭').click()
        # A video-only report can later acquire one verified set. The other
        # trainee's report is kept separate, even on the same station.
        b.get_by_role('button',name='回看',exact=True).click()
        b.locator('dialog [name=movement]').select_option('腿举')
        b.locator('dialog [name=reps]').fill('9')
        b.get_by_role('button',name='保存并计入训练',exact=True).click()
        b.locator('.clip-linked').wait_for()
        assert b.evaluate('(id)=>data.logs.some(l=>l.id===id && l.sets===1 && l.total===9 && l.capturedClips===1)',second_id)
        assert a.evaluate('(id)=>data.logs.some(l=>l.id===id && l.sets===0 && l.capturedClips===1)',workout_id)
        host.locator('#station-open').click()
        for preset,expected in (('squat','rackSide'),('bench','bench'),('pulldown','pulldown'),('pushup','mat'),('','rack')):
            pick.select_option(preset)
            host.locator('#station-open').click()
            host.locator('#station-code svg').wait_for()
            invitation=host.locator('#station-link').get_attribute('href')
            b.goto(invitation)
            assert b.locator('#camera-equipment').input_value()==expected
            assert b.locator('#camera-equipment').is_disabled()==bool(preset)
            host.locator('#station-open').click()
        for pg,expected in ((a,1),(b,1),(host,0)):
            pg.goto(url+'#profile')
            pg.wait_for_timeout(350)
            assert pg.get_by_role('button',name='回看',exact=True).count()==expected
        print('PASS QR handoff, retained recording, camera failure recovery, next trainee and local library isolation',flush=True)
        br.close()
finally:
    server.terminate()
    server.wait()
