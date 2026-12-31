/* Camera landmarks are expressed in the unmirrored, center-cropped 4:3 preview. */
window.FitnessAlignment = (() => {
  'use strict';

  const width = 192;
  const height = 144;
  const holdMs = 1100;
  const maxGapMs = 850;
  const positionTolerance = height * 0.055;
  const radius = 6;

  function result(code, message, progress = 0) {
    return { code, message, progress, ready: code === 'ready' };
  }

  function isPoint(p) {
    return p && Number.isFinite(p.x) && p.x >= 0 && p.x <= 1 &&
      Number.isFinite(p.y) && p.y >= 0 && p.y <= 1;
  }

  function readFrame(context, video) {
    const scale = Math.max(width / video.videoWidth, height / video.videoHeight);
    const sw = width / scale;
    const sh = height / scale;
    // An alpha-bearing camera track must never keep a previous edge
    // when a later frame has a hole or an uncovered area.
    context.globalCompositeOperation='copy';
    context.drawImage(video, (video.videoWidth - sw) / 2, (video.videoHeight - sh) / 2,
      sw, sh, 0, 0, width, height);
    const rgba = context.getImageData(0, 0, width, height).data;
    const gray = new Uint8Array(width * height);
    for (let i = 0; i < gray.length; i++) {
      const k = i * 4;
      gray[i] = (rgba[k] * 77 + rgba[k + 1] * 150 + rgba[k + 2] * 29) >> 8;
    }
    return gray;
  }

  // Require multiple high-contrast pixels near each corner. A blank or severely
  // blurred view cannot pass just by matching the guide.
  function hasEdge(frame, center) {
    let edgePixels = 0;
    let nearCorner = false;
    let min = 255;
    let max = 0;
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        const k = center + dy * width + dx;
        const intensity = frame[k];
        min = Math.min(min, intensity);
        max = Math.max(max, intensity);
        const horizontal = Math.abs(frame[k + 1] - frame[k - 1]);
        const vertical = Math.abs(frame[k + width] - frame[k - width]);
        if (Math.max(horizontal, vertical) >= 20) {
          edgePixels++;
          if (dx * dx + dy * dy <= 16) nearCorner = true;
        }
      }
    }
    return nearCorner && edgePixels >= 7 && max - min >= 32;
  }

  // Compare texture around a fixed machine part, tolerating one thumbnail pixel
  // of jitter and uniform changes in exposure. Movement elsewhere is irrelevant.
  function correlation(reference, current, center, shift) {
    let aSum = 0, bSum = 0, aa = 0, bb = 0, ab = 0;
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        const k = center + dy * width + dx;
        const a = reference[k], b = current[k + shift];
        aSum += a; bSum += b; aa += a * a; bb += b * b; ab += a * b;
      }
    }
    const count = (2 * radius + 1) ** 2;
    const denom = Math.sqrt((aa - aSum * aSum / count) * (bb - bSum * bSum / count));
    return denom > 0 ? (ab - aSum * bSum / count) / denom : 0;
  }

  const shifts = [-width - 1, -width, -width + 1, -1, 0, 1, width - 1, width, width + 1];
  function stillMatches(reference, current, center) {
    return shifts.some(shift => correlation(reference, current, center, shift) >= 0.76);
  }

  // A straight edge can slide along itself without changing the patch. Prefer
  // sharp corners with variation in both directions, away from the middle.
  function cornerScore(frame, center) {
    let low = 255, high = 0, peak = 0, edges = 0;
    let xx = 0, yy = 0, xy = 0;
    for (let y = -radius; y <= radius; y++) {
      for (let x = -radius; x <= radius; x++) {
        const k = center + y * width + x, value = frame[k];
        low = Math.min(low, value);
        high = Math.max(high, value);
        const dx = frame[k + 1] - value, dy = frame[k + width] - value;
        const gradient = Math.max(Math.abs(dx), Math.abs(dy));
        peak = Math.max(peak, gradient);
        if (gradient >= 20) edges++;
        xx += dx * dx;
        yy += dy * dy;
        xy += dx * dy;
      }
    }
    const contrast = high - low;
    if (high < 55 || low > 220 || contrast < 40 || edges < 7 || peak < contrast * 0.28) return 0;
    const score = (xx * yy - xy * xy) / (xx + yy);
    return score >= 1600 ? score : 0;
  }

  function backgroundPoints(frame) {
    const points = [];
    for (const right of [false, true]) {
      const candidates = [];
      for (let y = radius + 2; y < height - radius - 2; y += 5) {
        for (let x = radius + 2; x <= width / 4 - radius; x += 5) {
          const center = y * width + (right ? width - 1 - x : x);
          const score = cornerScore(frame, center);
          if (score) candidates.push({center, score, x, y});
        }
      }
      candidates.sort((a, b) => b.score - a.score);
      // Do not commit to the two strongest corners. An arm or a moving plate
      // can briefly cover either one while the tripod is still perfectly fixed.
      const side = [];
      for (const patch of candidates) {
        if (side.some(p => Math.hypot(p.x-patch.x, p.y-patch.y) < 2*radius+1)) continue;
        side.push(patch);
        if (side.length === 14) break;
      }
      points.push(separated(side) ? side : []);
    }
    return points;
  }

  function separated(patches) {
    if (patches.length < 2) return false;
    const ys = patches.map(p => p.y);
    return Math.max(...ys) - Math.min(...ys) >= height * 0.2;
  }

  // Both sides must agree on the same camera jitter. Never replace the
  // reference with the last frame, or slow drift could accumulate unnoticed.
  function sameBackground(reference, frame, points) {
    const votes = points.map(side => side.flatMap(p => {
      if (!cornerScore(frame, p.center)) return [];
      const scores = shifts.map(shift => correlation(reference, frame, p.center, shift));
      const best = Math.max(...scores);
      if (best < 0.88) return [];
      return [{y:p.y, scores, best}];
    }));
    if (!votes.every(separated)) return false;
    // A strong edge can correlate even at the wrong displacement. Count it
    // only at (or very close to) its best match, not at every possible shift.
    return shifts.some((_, index) =>
      votes.every((side, i) => {
        const matches = side.filter(p => p.scores[index] >= Math.max(0.88, p.best - 0.025));
        return matches.length * 3 >= points[i].length && separated(matches);
      })
    );
  }

  // Some live streams advance the media clock even while no new frame arrives.
  // Where available, check the presented frame count as well as currentTime.
  function presentedFrames(video) {
    let frames = video.webkitDecodedFrameCount;
    try {
      const quality = video.getVideoPlaybackQuality?.();
      if (quality?.totalVideoFrames > 0) frames = quality.totalVideoFrames - (quality.droppedVideoFrames || 0);
    } catch { /* Use the legacy counter or the media clock. */ }
    return Number.isFinite(frames) && frames > 0 ? frames : null;
  }

  // Fit the displacement of the anchors as a group. A single misplaced
  // corner must never tell the lifter to move an otherwise aligned tripod.
  function correction(anchors,observed){
    if(!Array.isArray(anchors)||!Array.isArray(observed)||anchors.length!==observed.length||
       anchors.length<2||!anchors.every(isPoint)||!observed.every(isPoint))return '';
    const pixels=pts=>pts.map(p=>({x:p.x*width,y:p.y*height}));
    const center=pts=>pts.reduce((c,p)=>({x:c.x+p.x/pts.length,y:c.y+p.y/pts.length}),{x:0,y:0});
    const a=pixels(anchors),b=pixels(observed),u=center(a),v=center(b);
    if(a.filter((p,i)=>Math.hypot(p.x-b[i].x,p.y-b[i].y)>positionTolerance*.45).length<2)return '';
    const spread=a.reduce((s,p)=>s+(p.x-u.x)**2+(p.y-u.y)**2,0);
    if(spread<100)return '';
    const k=a.reduce((s,p,i)=>s+(p.x-u.x)*(b[i].x-v.x)+(p.y-u.y)*(b[i].y-v.y),0)/spread;
    const error=a.map((p,i)=>Math.hypot(b[i].x-v.x-k*(p.x-u.x),b[i].y-v.y-k*(p.y-u.y)));
    if(k<.4||k>1.8||Math.max(...error)>4)return '';
    if(Math.abs(k-1)>.105)return k>1?'器械在画面里偏大，把三脚架往后移一点。':'器械在画面里偏小，把三脚架往前移一点。';
    const dx=v.x-u.x,dy=v.y-u.y;
    if(Math.max(Math.abs(dx),Math.abs(dy))<positionTolerance*.7)return '';
    if(Math.abs(dx)>=Math.abs(dy))return dx>0?'实物偏右，镜头向右转一点。':'实物偏左，镜头向左转一点。';
    return dy>0?'实物偏下，降低三脚架高度，保持手机竖直。':'实物偏上，升高三脚架，保持手机竖直。';
  }

  // Search the camera pixels, never the overlay DOM. A complete match needs
  // continuous rails AND distinct features away from those long edges.
  const project = (x,y) => [x*width/400,y*height/300];
  function transform(dx,dy,scale,angle) {
    const c=Math.cos(angle)*scale, s=Math.sin(angle)*scale;
    return (x,y)=>{
      const a=(x-200)*width/400, b=(y-150)*height/300;
      return [width/2+dx+c*a-s*b,height/2+dy+s*a+c*b];
    };
  }
  function inspect(frame,guide,map=project,discovering=false) {
    const missing=guide.rails.findIndex(line=>!followsRail(frame,map,line));
    if(missing>=0)return {rail:missing};
    // Search covers many offsets. Use a distinguishing feature as well as
    // the common rails, so e.g. a squat rack cannot supply a pulldown seat.
    if(discovering && guide.discoveryEdges){
      const edge=guide.discoveryEdges.findIndex(line=>!followsRail(frame,map,line));
      if(edge>=0)return {rail:guide.rails.length+edge};
    }
    const centers=[];
    let corners=0;
    for(const p of guide.anchors){
      const [x,y]=map(p.x*400,p.y*300);
      if(x<radius+2 || y<radius+2 || x>width-radius-3 || y>height-radius-3)return {};
      const center=Math.round(y)*width+Math.round(x);
      if(!hasEdge(frame,center))return {};
      if(cornerScore(frame,center))corners++;
      centers.push(center);
    }
    return corners>=2 ? {guide,centers} : {};
  }

  // A displaced match is useful for directions only. Never use it to
  // unlock the record button or to move the target to an incorrect angle.
  function search(frame,guide,discovering=false) {
    const offsets=[9,14,20,26];
    for(const step of offsets){
      for(const sign of [-1,1]){
        const n=sign*step;
        const candidates=[
          [n,0,1,0],[0,n,1,0],[0,0,1+n/70,0],
          [0,0,1,n/110]
        ];
        for(const [x,y,scale,angle] of candidates){
          const map=transform(x,y,scale,angle);
          if(!inspect(frame,guide,map,discovering).guide)continue;
          if(angle)return (angle>0?'右':'左')+'侧偏低，把手机调平。';
          const found=guide.anchors.map(p=>{
            const [u,v]=map(400*p.x,300*p.y);
            return {x:u/width,y:v/height};
          });
          const direction=correction(guide.anchors,found);
          if(direction)return direction;
        }
      }
    }
    // A partially covered post can otherwise line up with a smaller
    // background rectangle. If all expected corners remain in place, keep
    // the missing-edge hint instead of asking for a new camera position.
    if(guide.anchors.every(p=>{
      const k=Math.round(p.y*height)*width+Math.round(p.x*width);
      return hasEdge(frame,k) && cornerScore(frame,k)>0;
    }))return '';
    // A tripod can be off-centre on two axes at once. Look for a coherent
    // displacement at several distances. Reject blank patches cheaply before
    // checking all rails. This second pass can only suggest an adjustment.
    const steps=[0,-6,6,-12,12,-18,18,-24,24];
    for(const scale of [1,.88,1.12,.76]){
      for(const dx of steps)for(const dy of steps){
        if(scale===1 && (!dx || !dy))continue;
        const map=transform(dx,dy,scale,0);
        const [x,y]=map(guide.anchors[0].x*400,guide.anchors[0].y*300);
        if(x<8 || y<8 || x>width-9 || y>height-9)continue;
        const k=Math.round(y)*width+Math.round(x);
        let lo=255,hi=0;
        for(let i=-4;i<=4;i+=2)for(let j=-4;j<=4;j+=2){
          const v=frame[k+i*width+j];lo=Math.min(lo,v);hi=Math.max(hi,v);
        }
        if(hi-lo<30 || !inspect(frame,guide,map,discovering).guide)continue;
        const found=guide.anchors.map(p=>{
          const [u,v]=map(400*p.x,300*p.y);
          return {x:u/width,y:v/height};
        });
        const direction=correction(guide.anchors,found);
        if(direction)return direction;
      }
    }
    return '';
  }

  function recognize(frame,expected,previous) {
    const matches=[];
    const preferred=expected && previous?.id===expected.id ? previous : expected;
    let miss;
    for(const guide of FitnessEquipment.views){
      const hit=inspect(frame,guide,project,guide.id!==expected?.id || !!guide.otherSide);
      if(hit.guide)matches.push(hit);
      else if(guide===preferred)miss=hit;
    }
    const ambiguous=()=>result('ambiguous','画面里有多种器械轮廓，只对准正在使用的这台。');
    if(matches.length>1)return ambiguous();
    if(matches.length){
      const hit=matches[0];
      if(expected && expected.id!==hit.guide.id)
        return result('other','画面更像'+hit.guide.name+'，请对准'+expected.name+'。');
      return hit;
    }
    let suggestion=null;
    for(const guide of FitnessEquipment.views){
      if(expected && guide.id!==expected.id)continue;
      const direction=search(frame,guide,!expected || !!guide.otherSide);
      if(!direction)continue;
      if(suggestion)return ambiguous();
      const hint=expected?direction:guide.name+' · '+direction;
      suggestion={...result('position',hint),reverse:!!guide.reverse};
      if(!expected)suggestion.suggestion=guide.id;
    }
    if(suggestion)return suggestion;
    if(preferred){
      const reverse=!!preferred.reverse;
      if(miss?.rail!=null){
        return {...result('outline',[...preferred.rails,...(preferred.discoveryEdges||[])][miss.rail][0]+'没对上。移开遮挡，让实物贴着橙色虚线。'),rail:miss.rail,reverse};
      }
      return {...result('edges','让'+preferred.name+'的边角都入镜，避开遮挡和逆光。'),reverse};
    }
    return result('search','把整台器械放进画面，或选器械查看取景虚线。');
  }

  // Seek a coherent light-to-dark (or dark-to-light) boundary, not merely
  // three corners. Ignore the ends near corners. A few holes in a rack
  // are normal, but a large gap or a brief crossing cannot stand in for it.
  function followsRail(frame,project,[,x,y,u,v]){
    const [ax,ay]=project(x,y),[bx,by]=project(u,v);
    const dx=bx-ax,dy=by-ay,len=Math.hypot(dx,dy);
    if(!(len>=15))return false;
    const nx=-dy/len,ny=dx/len;
    for(let offset=-3;offset<=3;offset++){
      let pos=0,neg=0,posZones=0,negZones=0;
      for(let j=0;j<18;j++){
        const t=.06+.88*j/17;
        const xx=ax+t*dx+offset*nx,yy=ay+t*dy+offset*ny;
        if(xx<2||yy<2||xx>width-3||yy>height-3)continue;
        const i=Math.round(yy-ny*1.45)*width+Math.round(xx-nx*1.45);
        const k=Math.round(yy+ny*1.45)*width+Math.round(xx+nx*1.45);
        const diff=frame[k]-frame[i],zone=1<<Math.floor(j/6);
        if(diff>=19){pos++;posZones|=zone;}
        if(diff<=-19){neg++;negZones|=zone;}
      }
      // A lifter may briefly cover the middle. Both ends and at least
      // two thirds of the samples must still support the same edge.
      if((pos>=12 && (posZones&5)===5)||(neg>=12 && (negZones&5)===5))return true;
    }
    return false;
  }

  function create() {
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext('2d', {willReadFrequently: true});
    let key, source, dimensions, reference, start, count, lastSample, lastAdvance, lastTime;
    let locked, invalidated, verdict;
    let freePoints, freeTrack, lastPresented;
    let priorHint=null, carried=false, positionKey, lastView;

    function clearHold() {
      previewDeadline=null;
      positionKey=Symbol();
      priorHint=null;
      carried=false;
      reference = null;
      count = 0;
      start = 0;
    }
    function reset() {
      repeat=false;matched=lastView=null;
      key = '';
      source = null;
      dimensions = '';
      lastSample = lastAdvance = lastTime = -Infinity;
      locked = invalidated = false;
      freePoints = freeTrack = lastPresented = null;
      clearHold();
      verdict = result('frame', '请先开启摄像头。');
    }
    let repeat=false,matched=null,previewDeadline=null;
    // Keep only a short-lived reference in this open camera. The first
    // post-recording preview must be new, from the same source and pose.
    function resume(afterReview=null, now=performance.now()) {
      if(!locked || !reference || invalidated){ reset();return false; }
      if(afterReview){
        // Analysis can throttle an obscured preview. Never reopen the gate on
        // the image behind the dialog. Wait for a new frame on this track.
        const time=afterReview.currentTime, shown=presentedFrames(afterReview);
        if(!Number.isFinite(now) || now<lastSample || now-lastSample>185000 ||
           !Number.isFinite(time) || time<lastTime ||
           (lastPresented!==null && (shown===null || shown<lastPresented))){
          reset();return false;
        }
        lastAdvance=now;lastTime=time;lastPresented=shown;
      }
      // A decoder can pause briefly after stop. Keep only the reference,
      // never shutter permission, until both the media clock and displayed
      // frame count advance. A clock alone cannot justify the longer wait.
      previewDeadline=afterReview && key.startsWith('machine:') && lastPresented!==null
        ? now+1500 : null;
      repeat=true;
      verdict=result('checking','正在核对机位…');
      return true;
    }
    function sampleMachine(video, expected, now=performance.now()){
      const track=video?.srcObject?.getVideoTracks?.()[0];
      const input=video?.srcObject || video?.currentSrc || video?.src || video;
      const mode='machine:'+(expected?.id || 'auto');
      if(!context || !video || !(video.readyState>=2) || video.paused || video.ended ||
          !(video.videoWidth>0 && video.videoHeight>0) || !Number.isFinite(now) ||
          !Number.isFinite(video.currentTime) || (video.srcObject?.getVideoTracks && !track) ||
          track?.muted || track?.enabled===false || track?.readyState==='ended'){
        reset();
        return result('frame','等待实时摄像画面。');
      }
      const size=video.videoWidth+'x'+video.videoHeight, presented=presentedFrames(video);
      const gap=now-lastSample;
      if(key!==mode || source!==input || dimensions!==size || track!==freeTrack ||
          gap<0 || gap>(repeat?185000:maxGapMs) || video.currentTime<lastTime ||
          (lastPresented!==null && (presented===null || presented<lastPresented))){
        reset();
        key=mode;source=input;dimensions=size;freeTrack=track;
      }
      lastSample=now;
      if(previewDeadline!==null && now>previewDeadline){
        clearHold();locked=repeat=false;
      }
      if(video.currentTime===lastTime || (presented!==null && presented===lastPresented)){
        if(previewDeadline===null && now-lastAdvance>450){
          clearHold();locked=repeat=false;
          verdict=result('frame','画面停顿了，正在等待新画面。');
        }
        return verdict;
      }
      previewDeadline=null;
      lastTime=video.currentTime;lastAdvance=now;lastPresented=presented;
      let frame;
      try{ frame=readFrame(context,video); }
      catch{ reset(); return result('frame','暂时无法读取摄像画面。'); }
      const hit=recognize(frame,expected,lastView);
      if(!hit.guide){
        const stable=hit.suggestion && hit.suggestion===priorHint?.suggestion &&
          hit.reverse===priorHint.reverse && hit.message===priorHint.message && now>priorHint.at && now-priorHint.at<=650;
        clearHold();locked=repeat=false;matched=null;
        if(hit.suggestion){
          priorHint={suggestion:hit.suggestion,reverse:hit.reverse,message:hit.message,at:now};
          if(!stable)return verdict=result('search','正在确认器械位置…');
        }
        return verdict=hit;
      }
      priorHint=null;
      const {guide,centers}=hit;
      // Only remember which side to highlight during an obstruction.
      // Reuse still requires a fresh recognized view and the original pixels.
      lastView=guide;
      if(reference && (matched!==guide || !centers.every(c=>stillMatches(reference,frame,c)))){
        clearHold();locked=repeat=false;
      }
      if(!reference){reference=frame;matched=guide;start=now;}
      count++;
      const progress=Math.min(1,(now-start)/holdMs,count/5);
      if(progress>=1)locked=true;
      const reused=repeat && locked;
      repeat=false;
      if(reused)carried=true;
      const status=locked ? result('ready',carried?'机位没变，已沿用上组取景。':guide.name+'已对齐，可以开拍。',1)
        :result('holding','已找到'+guide.name+'，保持手机不动。',progress);
      return verdict={...status,equipment:guide.id,reverse:!!guide.reverse,reused};
    }
    function freeFailure(code, message) {
      clearHold();
      if (locked) invalidated = true;
      verdict = invalidated ? result('retap', message + '请重新确认取景。') : result(code, message);
      return verdict;
    }

    function sampleFree(video, now = performance.now()) {
      if (invalidated) return freeFailure('frame', '机位或画面已变化。');
      const stream = video?.srcObject;
      const track = stream?.getVideoTracks?.()[0];
      if (!context || !video || !(video.readyState >= 2) || video.paused || video.ended ||
          !(video.videoWidth > 0 && video.videoHeight > 0) || !Number.isFinite(now) ||
          !Number.isFinite(video.currentTime) || (stream?.getVideoTracks && !track) ||
          track?.muted || track?.enabled === false || track?.readyState === 'ended') {
        return freeFailure('frame', '等待实时摄像画面。');
      }
      const size = video.videoWidth + 'x' + video.videoHeight;
      const input = stream || video.currentSrc || video.src || video;
      const presented = presentedFrames(video);
      if (key !== 'free' || source !== input || dimensions !== size || freeTrack !== track ||
          now < lastSample || video.currentTime < lastTime ||
          (lastPresented !== null && (presented === null || presented < lastPresented))) {
        if (locked) return freeFailure('frame', '取景或画面来源已变化。');
        reset();
        key = 'free';
        source = input;
        dimensions = size;
        freeTrack = track;
      }
      if (now - lastSample > (repeat ? 185000 : maxGapMs)) {
        if (locked) return freeFailure('frame', '摄像画面中断。');
        clearHold();
      }
      lastSample = now;
      if (video.currentTime === lastTime || (lastPresented !== null && presented === lastPresented)) {
        if (now - lastAdvance > 450) return freeFailure('frame', '摄像画面已停顿。');
        return verdict;
      }
      lastAdvance = now;
      lastTime = video.currentTime;
      lastPresented = presented;
      let frame;
      try {
        frame = readFrame(context, video);
      } catch {
        return freeFailure('frame', '暂时无法读取画面。');
      }
      repeat=false;
      // Keep the initial reference: a succession of tiny tripod movements
      // must not silently move the reference with the camera.
      if (reference && !sameBackground(reference, frame, freePoints)) {
        return freeFailure('holding', '画面两侧发生变化，请固定手机并保持背景清晰。');
      }
      if (!reference) {
        freePoints = backgroundPoints(frame);
        if (!freePoints[0].length || !freePoints[1].length) {
          const where = !freePoints[0].length ? (!freePoints[1].length ? '两侧' : '左侧') : '右侧';
          return freeFailure('edges', '画面' + where + '缺少参照。调一下机位，露出清晰的墙角或固定物。');
        }
        reference = frame;
        start = now;
      }
      count++;
      const progress = Math.min(1, (now - start) / holdMs, count / 5);
      if (progress >= 1) locked = true;
      verdict = locked ? result('ready', '画面两侧稳定，请自己确认动作全程都能拍到。', 1)
        : result('holding', '固定手机，保持画面两侧的背景不动。', progress);
      return verdict;
    }

    reset();
    // Expose an opaque continuity check, never the reference pixels.
    return {reset, resume, sampleMachine, sampleFree,
      positionKey:()=>verdict.ready && locked && !invalidated && reference ? positionKey : null};
  }
  return {create,correction};
})();
