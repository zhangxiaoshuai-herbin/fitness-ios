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
  for(const {id,anchors:a,rails} of FitnessEquipment.templates){
    const c=document.createElement('canvas'),g=c.getContext('2d');
    c.width=c.videoWidth=960;c.height=c.videoHeight=540;c.readyState=4;
    function draw(kind){
      g.resetTransform();g.fillStyle='#292927';g.fillRect(0,0,960,540);
      g.translate(120,0);g.scale(1.8,1.8);
      g.lineWidth=6;g.strokeStyle='#dbdcda';g.fillStyle='#dbdcda';
      if(kind!=='corners'){
        for(const path of scenes[id])g.stroke(new Path2D(path));
      }
      for(const p of a)g.fillRect(400*p.x-3,300*p.y-3,7,7);
      if(typeof kind==='number'){
        const [,x,y,u,v]=rails[kind],len=Math.hypot(u-x,v-y);
        g.translate(x,y);g.rotate(Math.atan2(v-y,u-x));
        g.fillStyle='#292927';g.fillRect(.14*len,-16,.72*len,32);
      }
    }
    let gate,now;
    const start=()=>{gate=FitnessAlignment.create();now=0};
    const read=(taps=a)=>{now+=180;c.currentTime=now/1000;return gate.sample(c,a,taps,now,rails)};
    const hold=()=>Array.from({length:9},()=>read());
    const check=(ok,reason,v)=>{if(!ok)throw Error([id,reason,JSON.stringify(v)].join(' '))};
    start();draw('corners');const dots=hold();
    check(dots.every(v=>!v.ready)&&dots.at(-1).code==='outline','isolated points',dots.at(-1));
    start();draw('aligned');const valid=hold();
    check(valid.at(-1).ready&&valid.slice(0,6).every(v=>!v.ready),'stable hold',valid.at(-1));
    for(let i=0;i<rails.length;i++){
      start();draw('aligned');hold();draw(i);
      const lost=read();
      check(lost.code==='retap' && lost.rail===i,'missing '+rails[i][0],lost);
      draw('aligned');check(hold().every(v=>!v.ready),'must retap');
    }
    for(const sign of [-1,1]){
      start();const angle=sign*.108;
      const taps=a.map(p=>{
        const x=400*(p.x-.5),y=300*(p.y-.5);
        return {x:.5+(Math.cos(angle)*x-Math.sin(angle)*y)/400,
                y:.5+(Math.sin(angle)*x+Math.cos(angle)*y)/300};
      });
      const tilt=read(taps);
      check(!tilt.ready && tilt.message.includes(sign>0?'右侧偏低':'左侧偏低'),'tilt',tilt);
    }
    cases.push([id,rails.length]);
  }
  return cases;
}"""

REAL = """async ([src,id])=>{
 const v=document.createElement('video');
 await new Promise((ok,no)=>{v.onloadeddata=ok;v.onerror=no;v.src=src;});
 const c=document.createElement('canvas'),ctx=c.getContext('2d');
 c.width=c.videoWidth=v.videoWidth;c.height=c.videoHeight=v.videoHeight;c.readyState=4;
 const {anchors,rails}=FitnessEquipment.templates.find(t=>t.id===id);
 const gate=FitnessAlignment.create();
 const replies=[];
 // The equipment is cropped or at the wrong angle in these source clips.
 // Even tapping the exact target locations must not enable recording.
 for(let k=0;k<12;k++){
   c.currentTime=.08+k*.18;
   await new Promise((ok,no)=>{v.onseeked=ok;v.onerror=no;v.currentTime=c.currentTime;});
   ctx.drawImage(v,0,0);
   const result=gate.sample(c,anchors,anchors,k*180,rails);
   replies.push(result.code);
 }
 return replies;
}"""


def check(page, dist):
    for script in ["equipment", "alignment"]:
        page.add_script_tag(content=(dist / f"{script}.js").read_text(encoding="utf8"))
    cases = page.evaluate(SIMULATE, SCENES)
    assert set(dict(cases)) == set(SCENES)
    print("Tested aligned, blocked, reset, tilt and isolated marks", cases)
    for clip, template in [
        ("bench-front-view","bench"), ("bench-occluded","bench"),
        ("legpress-oblique","legpress"), ("legpress-observed","legpress"),
        ("pulldown-observed","pulldown"), ("squat-observed","rackSide")
    ]:
        movie = (ROOT / "Tests/Fixtures" / (clip + ".mp4")).read_bytes()
        url = "data:video/mp4;base64," + base64.b64encode(movie).decode()
        results = page.evaluate(REAL, [url, template])
        print(clip, sorted(set(results)))
        assert "ready" not in results and len(results) == 12, (clip, results)


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        check(browser.new_page(offline=True), ROOT / "web/dist")
        browser.close()
