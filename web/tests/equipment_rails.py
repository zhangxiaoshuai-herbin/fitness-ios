"""Exercise the actual 4:3 crop and machine gate in a browser with no camera."""
import base64
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
# Independent solid objects in the reference view, without overlay markers.
SCENES = {
    "rack": ["M92 243V64H258V243", "M92 64L137 43H303V225", "M258 64L303 43"],
    "rackSide": ["M88 249V63H304V249", "M48 249H340"],
    "bench": ["M77 158H301L322 145H98Z", "M77 158V169H301V158", "M110 169L103 225", "M271 169L287 225", "M256 235H309V227H256Z"],
    "pulldown": ["M86 245V54H275V64", "M136 245V66", "M222 184H287V194H222Z"],
    "legpress": ["M63 242H331V234H63Z", "M126 234L303 61L311 69"],
    "mat": ["M49 226L82 177H327L350 226Z"],
}

SIMULATE = """scenes=>{
  const cases=[];
  for(const guide of FitnessEquipment.templates){
    const {id,anchors:a,rails}=guide;
    const c=document.createElement('canvas'),g=c.getContext('2d');
    c.width=c.videoWidth=960;c.height=c.videoHeight=540;c.readyState=4;
    let reverse=false;
    function draw(kind,dx=0,dy=0,angle=0,scale=1){
      g.resetTransform();g.fillStyle='#292927';g.fillRect(0,0,960,540);
      g.translate(120,0);g.scale(1.8,1.8);
      g.translate(200+dx,150+dy);g.rotate(angle);g.scale(scale,scale);g.translate(-200,-150);
      if(reverse){g.translate(400,0);g.scale(-1,1);}
      g.lineWidth=6;g.strokeStyle='#dbdcda';g.fillStyle='#dbdcda';
      if(kind!=='corners'){
        for(const path of scenes[id])g.stroke(new Path2D(path));
      }
      if(kind==='corners')for(const p of a)g.fillRect(400*p.x-3,300*p.y-3,7,7);
      if(typeof kind==='number'){
        const [,x,y,u,v]=rails[kind],len=Math.hypot(u-x,v-y);
        g.translate(x,y);g.rotate(Math.atan2(v-y,u-x));
        g.fillStyle='#292927';g.fillRect(.14*len,-16,.72*len,32);
      }
    }
    let gate,now;
    const start=()=>{gate=FitnessAlignment.create();now=0};
    const read=(target=guide)=>{now+=180;c.currentTime=now/1000;return gate.sampleMachine(c,target,now)};
    const hold=()=>Array.from({length:9},()=>read());
    const check=(ok,reason,v)=>{if(!ok)throw Error([id,reason,JSON.stringify(v)].join(' '))};
    start();draw('corners');const dots=hold();
    check(dots.every(v=>!v.ready)&&dots.at(-1).code==='outline','isolated points',dots.at(-1));
    start();draw('aligned');const valid=hold();
    check(valid.at(-1).ready&&valid.slice(0,6).every(v=>!v.ready),'stable hold',valid.at(-1));
    for(let i=0;i<rails.length;i++){
      start();draw('aligned');hold();draw(i);
      const lost=read();
      check(!lost.ready && lost.rail===i,'missing '+rails[i][0],lost);
      draw('aligned');check(hold().at(-1).ready,'automatic recovery');
    }
    start();draw('aligned',29);
    const candidate=read(null);
    check(!candidate.ready&&!candidate.suggestion,'one frame cannot suggest a guide',candidate);
    const frozen=gate.sampleMachine(c,null,now+60);
    check(!frozen.suggestion,'duplicate pixels cannot confirm a direction',frozen);
    const hint=read(null);
    check(hint.suggestion===id && !hint.ready && hint.message.includes('向右'),'stable auto direction',hint);
    draw('aligned',-29);
    const changed=read(null);
    check(!changed.suggestion&&!changed.ready,'drop the old direction immediately',changed);
    const opposite=read(null);
    check(opposite.suggestion===id && opposite.message.includes('向左'),'new direction',opposite);
    c.srcObject={};
    const replaced=read(null);
    check(!replaced.suggestion,'different stream loses suggestion',replaced);
    now+=600;
    check(!read(null).suggestion,'late sample does not confirm the old direction');
    for(const edge of guide.discoveryEdges||[]){
      start();draw('aligned');
      const [,x,y,u,v]=edge;
      g.translate(x,y);g.rotate(Math.atan2(v-y,u-x));
      // Remove the full padded seat, not just the upper seam.
      const thickness=id==='pulldown'||id==='bench'?18:7;
      g.fillStyle='#292927';g.fillRect(-2,-thickness,Math.hypot(u-x,v-y)+4,2*thickness);
      const missing=Array.from({length:9},()=>read(null));
      check(missing.every(v=>!v.ready),'missing distinguishing edge',missing);
    }
    if(id==='rack'){
      start();draw('aligned',29);
      g.translate(-58,0);
      for(const path of scenes.bench)g.stroke(new Path2D(path));
      const crowd=[read(null),read(null),read(null)];
      check(crowd.every(v=>!v.ready&&!v.suggestion&&v.code==='ambiguous'),'two displaced machines',crowd);
    }
    start();draw('aligned');
    const auto=Array.from({length:9},()=>read(null)).at(-1);
    check(auto.ready&&auto.equipment===id,'automatic selection',auto);
    // No manual choice even after the report dialog covered the camera.
    check(gate.resume(),'resume auto');
    now+=30000;
    const second=read(null);
    check(second.ready && second.reused && second.equipment===id,'same automatic guide',second);
    check(gate.resume(c,now),'resume after review');
    const stale=gate.sampleMachine(c,null,now+80);
    check(!stale.ready,'must wait for a fresh frame after review',stale);
    const fresh=read(null);
    check(fresh.ready && fresh.reused && fresh.equipment===id,'keep unchanged camera',fresh);
    check(fresh.message.includes('沿用') && read(null).message.includes('沿用'),'stable reuse feedback',fresh);
    gate.resume();now+=30000;draw('aligned',34);
    const moved=read(null);
    check(!moved.ready && !moved.reused,'auto tripod moved',moved);
    draw('aligned');
    check(!read(null).ready,'do not reuse old auto match');
    const recovered=Array.from({length:9},()=>read(null)).at(-1);
    check(recovered.ready && recovered.equipment===id && !recovered.message.includes('沿用'),'auto recovery',recovered);
    const wrong=read(FitnessEquipment.templates.find(t=>t!==guide));
    check(!wrong.ready && wrong.code==='other','wrong movement',wrong);
    for(const sign of [-1,1]){
      start();draw('aligned',0,0,sign*.108);
      const tilt=read();
      check(!tilt.ready && tilt.message.includes(sign>0?'右侧偏低':'左侧偏低'),'tilt',tilt);
      start();draw('aligned',sign*29);
      const move=read();
      check(!move.ready && move.message.includes(sign>0?'向右':'向左'),'direction',move);
    }
    start();draw('aligned',25,-25,0,.88);
    const shifted=read();
    check(!shifted.ready && shifted.code==='position','combined displacement',shifted);
    start();draw('aligned');hold();
    gate.resume();now+=30000;
    const repeat=read();check(repeat.ready && repeat.reused,'unchanged tripod',repeat);
    gate.resume();now+=30000;draw('aligned',34);
    check(!read().ready,'moved tripod');
    draw('aligned');check(!read().ready,'recheck after movement');
    check(hold().at(-1).ready,'recover after movement');
    gate.resume();now+=20000;c.srcObject={};
    check(!read().ready,'new source');
    if(guide.otherSide){
      reverse=true;
      start();draw('aligned');const backward=hold();
      check(backward.at(-1).ready && backward.every(v=>v.reverse && v.equipment===id),'other side',backward.at(-1));
      for(let i=0;i<rails.length;i++){
        draw(i);
        for(let frame=0;frame<3;frame++){
          const lost=read();
          check(!lost.ready && lost.reverse && lost.rail===i,'other side obstruction',lost);
        }
        draw('aligned');check(hold().at(-1).ready,'recover with same guide');
      }
      for(const sign of [-1,1]){
        start();draw('aligned',sign*29);
        const hint=read();
        check(!hint.ready && hint.reverse && hint.message.includes(sign>0?'向右':'向左'),'reverse direction',hint);
        read(null);const autoHint=read(null);
        check(autoHint.reverse && autoHint.suggestion===id && autoHint.message.includes(sign>0?'向右':'向左'),'reverse auto direction',autoHint);
        start();draw('aligned',0,0,sign*.108);
        const tilt=read();
        check(!tilt.ready && tilt.reverse && tilt.message.includes(sign>0?'右侧偏低':'左侧偏低'),'reverse tilt',tilt);
      }
      start();draw('aligned');
      const auto=Array.from({length:9},()=>read(null)).at(-1);
      check(auto.ready && auto.reverse && auto.equipment===id,'auto opposite side',auto);
      const position=gate.positionKey();
      check(gate.resume(),'resume other side');
      now+=30000;
      const again=read(null);
      check(again.ready && again.reused && again.reverse && position===gate.positionKey(),'keep reversed',again);
      check(gate.resume(),'before flip');
      reverse=false;draw('aligned');
      const first=read(null);
      check(!first.ready && !first.reverse && !first.reused && position!==gate.positionKey(),'new side invalidates immediately',first);
      const recovered=Array.from({length:9},()=>read(null)).at(-1);
      check(recovered.ready && !recovered.reverse && !recovered.reused,'opposite requires a stable hold',recovered);
      cases.push([id+'-opposite',rails.length]);
    }
    // Some WebViews need several polls to restart the preview after encoding.
    // Simulate a moving video clock but no new displayed frame. The previous
    // tripod position must not authorize a shutter while the preview is stale.
    const restarts=['same','pausedClock','shift','covered','stream','timeout','lateFirst','noCounter'];
    if(guide.otherSide)restarts.push('swapSide');
    for(const change of restarts){
      start();draw('aligned');
      const counted=change!=='noCounter';
      if(counted)c.webkitDecodedFrameCount=22;
      const next=()=>{if(counted)c.webkitDecodedFrameCount++;return read(null)};
      check(Array.from({length:9},next).at(-1).ready,'lock before delay');
      const key=gate.positionKey();
      check(gate.resume(c,now),'waiting for camera restart');
      if(change==='lateFirst')now+=1440;
      else for(let i=0;i<(change==='timeout'?9:4);i++){
        now+=180;
        if(change==='pausedClock')c.webkitDecodedFrameCount++;
        else if(counted)c.currentTime=now/1000;
        const waiting=gate.sampleMachine(c,null,now);
        check(!waiting.ready && !gate.positionKey(),'no shutter on unchanged frame',waiting);
      }
      if(change==='swapSide'){reverse=true;draw('aligned');}
      if(change==='shift')draw('aligned',34);
      if(change==='covered')draw(0);
      if(change==='stream')c.srcObject={};
      const first=next();
      if(change==='same'||change==='pausedClock'){
        check(first.ready && first.reused && gate.positionKey()===key,'keep original position after decoder pause',first);
        now+=540;
        check(!gate.sampleMachine(c,null,now).ready && !gate.positionKey(),'normal preview freeze blocks again');
        check(!next().ready,'new hold after normal freeze');
      }else{
        check(!first.ready && !first.reused && !gate.positionKey(),'drop old position on '+change,first);
      }
      reverse=false;draw('aligned');
      const aligned=Array.from({length:9},next).at(-1);
      check(aligned.ready && gate.positionKey()!==key && !aligned.message.includes('沿用'),'fresh hold after '+change,aligned);
      delete c.webkitDecodedFrameCount;
    }
    start();c.webkitDecodedFrameCount=1;draw('aligned');
    check(!hold().some(r=>r.ready),'frozen preview');
    cases.push([id,rails.length]);
  }
  return cases;
}"""

REAL = """async ([src,id,reverse])=>{
 const v=document.createElement('video');
 await new Promise((ok,no)=>{v.onloadeddata=ok;v.onerror=no;v.src=src;});
 const c=document.createElement('canvas'),ctx=c.getContext('2d');
 c.width=c.videoWidth=v.videoWidth;c.height=c.videoHeight=v.videoHeight;c.readyState=4;
 if(reverse)ctx.setTransform(-1,0,0,1,c.width,0);
 const guide=FitnessEquipment.templates.find(t=>t.id===id);
 const gate=FitnessAlignment.create();
 const replies=[];
 // The equipment is cropped or at the wrong angle in these source clips.
 for(let k=0;k<12;k++){
   c.currentTime=.08+k*.18;
   await new Promise((ok,no)=>{v.onseeked=ok;v.onerror=no;v.currentTime=c.currentTime;});
   ctx.drawImage(v,0,0);
   const result=gate.sampleMachine(c,guide,k*180);
   replies.push(result.code);
 }
 return replies;
}"""


def check(page, dist):
    for script in ["equipment", "alignment"]:
        page.add_script_tag(content=(dist / f"{script}.js").read_text(encoding="utf8"))
    cases = page.evaluate(SIMULATE, SCENES)
    assert set(dict(cases)) == set(SCENES) | {f'{name}-opposite' for name in ('rack','bench','pulldown','legpress')}
    print("Tested aligned, blocked, reset, tilt and isolated marks", cases)
    for clip, template in [
        ("bench-front-view","bench"), ("bench-occluded","bench"),
        ("legpress-oblique","legpress"), ("legpress-observed","legpress"),
        ("pulldown-observed","pulldown"), ("squat-observed","rackSide")
    ]:
        movie = (ROOT / "Tests/Fixtures" / (clip + ".mp4")).read_bytes()
        url = "data:video/mp4;base64," + base64.b64encode(movie).decode()
        for requested in [template, None]:
            for reverse in [False,True]:
                results = page.evaluate(REAL, [url, requested, reverse])
                print(clip, requested or 'auto', reverse, sorted(set(results)))
                assert "ready" not in results and len(results) == 12, (clip, requested, reverse, results)


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        check(browser.new_page(offline=True), ROOT / "web/dist")
        browser.close()
