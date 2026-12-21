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

  // Require multiple high-contrast pixels near each tap. A blank or severely
  // blurred view cannot pass just by tapping the illustrated markers.
  function hasEdge(frame, center) {
    let edgePixels = 0;
    let nearTap = false;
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
          if (dx * dx + dy * dy <= 16) nearTap = true;
        }
      }
    }
    return nearTap && edgePixels >= 7 && max - min >= 32;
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
  // tap must never tell the lifter to move an otherwise aligned tripod.
  function correction(anchors,taps){
    if(!Array.isArray(anchors)||!Array.isArray(taps)||anchors.length!==taps.length||
       anchors.length<2||!anchors.every(isPoint)||!taps.every(isPoint))return '';
    const pixels=pts=>pts.map(p=>({x:p.x*width,y:p.y*height}));
    const center=pts=>pts.reduce((c,p)=>({x:c.x+p.x/pts.length,y:c.y+p.y/pts.length}),{x:0,y:0});
    const a=pixels(anchors),b=pixels(taps),u=center(a),v=center(b);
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

  // Map fixed edges of the template into the current tap triangle. Check
  // camera roll and shear separately: fitting a skewed triangle is easy,
  // but that alone must never certify a usable view.
  function layout(anchors,taps){
    const px=p=>({x:p.x*width,y:p.y*height});
    const [a,b,c]=anchors.map(px),[p,q,r]=taps.map(px);
    const dx=b.x-a.x,dy=b.y-a.y,ex=c.x-a.x,ey=c.y-a.y;
    const det=dx*ey-dy*ex;
    const bad={message:'三个点的形状和虚线不符。检查拍摄方向和标记顺序。'};
    if(Math.abs(det)<100)return bad;
    const ux=((q.x-p.x)*ey-(r.x-p.x)*dy)/det;
    const uy=((q.y-p.y)*ey-(r.y-p.y)*dy)/det;
    const vx=((r.x-p.x)*dx-(q.x-p.x)*ex)/det;
    const vy=((r.y-p.y)*dx-(q.y-p.y)*ex)/det;
    if(!(ux>0 && vy>0 && ux*vy>uy*vx))return bad;
    const roll=Math.atan2(uy-vx,ux+vy)*180/Math.PI;
    const stretch=Math.hypot(ux-vy,uy+vx);
    if(stretch>.16)return bad;
    if(Math.abs(roll)>4.5){
      return {message:(roll>0?'右':'左')+'侧偏低。把手机调平，让器械底边与虚线平行。'};
    }
    return {project(x,y){
      const h=x*width/400-a.x,k=y*height/300-a.y;
      return [p.x+h*ux+k*vx,p.y+h*uy+k*vy];
    }};
  }

  // Seek a coherent light-to-dark (or dark-to-light) boundary, not merely
  // three corners. Ignore the ends near the taps. A few holes in a rack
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

    function clearHold() {
      reference = null;
      count = 0;
      start = 0;
    }
    function reset() {
      key = '';
      source = null;
      dimensions = '';
      lastSample = lastAdvance = lastTime = -Infinity;
      locked = invalidated = false;
      freePoints = freeTrack = lastPresented = null;
      clearHold();
      verdict = result('frame', '请先开启摄像头。');
    }
    function changed() {
      invalidated = true;
      return result('retap', '机位或画面已变化，请重新点选器械参照点。');
    }
    function unavailable(message) {
      clearHold();
      return locked ? changed() : result('frame', message);
    }
    function sample(video, anchors, taps, now = performance.now(), rails) {
      if (invalidated) return changed();
      if (!video || video.readyState < 2 || video.paused || video.ended ||
          !video.videoWidth || !video.videoHeight || !context) {
        return unavailable('等待实时摄像画面。');
      }
      if (!Array.isArray(anchors) || anchors.length < 2 || !Array.isArray(taps) ||
          taps.length !== anchors.length || !anchors.every(isPoint) || !taps.every(isPoint)) {
        reset();
        return result('landmarks', '请依次点选实景中的器械参照点。');
      }
      const machine=anchors.length===3;
      const pointsKey = JSON.stringify([anchors,taps,rails]);
      const track=video.srcObject?.getVideoTracks?.()[0], presented=presentedFrames(video);
      if(!Number.isFinite(now) || track?.muted || track?.enabled===false || track?.readyState==='ended' ||
          (video.srcObject?.getVideoTracks && !track))return unavailable('等待实时摄像画面。');
      const size = video.videoWidth + 'x' + video.videoHeight;
      if (key !== pointsKey || source !== video.srcObject || dimensions !== size || freeTrack!==track ||
          now<lastSample || video.currentTime<lastTime || (lastPresented!==null && (presented===null || presented<lastPresented))) {
        if (locked) return changed();
        reset();
        key = pointsKey;
        source = video.srcObject;
        freeTrack = track;
        dimensions = size;
      }
      const shape=machine ? layout(anchors,taps) : null;
      for (let i = 0; i < anchors.length; i++) {
        const dx = (taps[i].x - anchors[i].x) * width;
        const dy = (taps[i].y - anchors[i].y) * height;
        if (Math.hypot(dx, dy) > positionTolerance) {
          const direction=correction(anchors,taps);
          return result('position', direction ? direction+'调整后点「重新标记」。' : shape?.message ||
            '第 '+(i+1)+' 个点偏离虚线。先核对标记顺序和拍摄角度，再点「重新标记」。');
        }
      }
      if(shape?.message)return result('position',shape.message+'调整后点「重新标记」。');
      if(machine && !(rails?.length>=2))return result('landmarks','缺少器械轮廓，请重新打开取景。');
      const elapsed = now - lastSample;
      if (locked && (elapsed > maxGapMs || video.currentTime < lastTime)) return changed();
      if (elapsed > maxGapMs) clearHold();
      if (elapsed < 70 && video.currentTime === lastTime) return verdict;
      lastSample = now;
      if (!Number.isFinite(video.currentTime) || video.currentTime === lastTime ||
          (presented!==null && presented===lastPresented)) {
        if (now - lastAdvance > 450) {
          verdict = unavailable('摄像画面已停顿，请等待实时画面恢复。');
        }
        return verdict;
      }
      lastAdvance = now;
      lastTime = video.currentTime;
      lastPresented = presented;
      let frame;
      try {
        frame = readFrame(context, video);
      } catch {
        verdict = unavailable('暂时无法读取摄像画面，请重新开启摄像头。');
        return verdict;
      }
      const centers = taps.map(p => {
        const x = Math.max(radius + 2, Math.min(width - radius - 3, Math.round(p.x * (width - 1))));
        const y = Math.max(radius + 2, Math.min(height - radius - 3, Math.round(p.y * (height - 1))));
        return y * width + x;
      });
      const missing = centers.findIndex(center => !hasEdge(frame, center));
      if (missing >= 0) {
        clearHold();
        verdict = locked ? changed() : result('edges', '第 ' + (missing + 1) + ' 个实景点的边缘不清晰，请检查光线或重新点选器械边缘。');
        return verdict;
      }
      if(machine){
        const missingRail=rails.findIndex(rail=>!followsRail(frame,shape.project,rail));
        if(missingRail>=0){
          clearHold();
          const label=rails[missingRail][0];
          const next=locked ? changed() : result('outline','');
          next.message=label+'没对上。移开遮挡，让实物贴着橙色虚线。'+(locked?'请重新标记。':'');
          next.rail=missingRail;
          verdict=next;
          return verdict;
        }
      }
      if (reference && !centers.every(center => stillMatches(reference, frame, center))) {
        if (locked) return changed();
        clearHold();
      }
      if (!reference) {
        reference = frame;
        start = now;
      }
      count++;
      const progress = Math.min(1, (now - start) / holdMs, count / 5);
      if (progress >= 1) locked = true;
      verdict = locked ? result('ready', '参照点和边线已对齐，画面稳定。', 1)
        : result('holding', '请保持机位稳定。', progress);
      return verdict;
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
      if (now - lastSample > maxGapMs) {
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
    return {reset, sample, sampleFree};
  }
  return {create,correction};
})();
