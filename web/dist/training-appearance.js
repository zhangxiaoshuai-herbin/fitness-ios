'use strict';

// A temporary outfit cue, never an identity check. Only the two RGB triples
// survive reference selection. No photo, face, pose or coordinates are retained.
globalThis.OutfitMatcher = (() => {
  const light = rgb => (rgb[0] + 2 * rgb[1] + rgb[2]) / 4;
  const saturation = rgb => Math.max(...rgb) - Math.min(...rgb);
  const rgb = c => Array.isArray(c) && c.length === 3 &&
    [0, 1, 2].every(i => Number.isInteger(c[i]) && c[i] >= 0 && c[i] <= 255);

  function chroma(a, b) {
    const shift = light(a) - light(b);
    return Math.max(...a.map((channel, i) => Math.abs(channel - b[i] - shift)));
  }

  function usable(look) {
    if (!rgb(look?.shirt) || !rgb(look.shorts)) return false;
    const {shirt, shorts} = look;
    const a = light(shirt), b = light(shorts), contrast = Math.abs(a - b);
    return Math.max(a, b) >= 45 && Math.min(a, b) <= 225 &&
      (contrast >= 36 || chroma(shirt, shorts) >= 20 ||
        (Math.max(saturation(shirt), saturation(shorts)) >= 22 && contrast >= 15));
  }

  function distance(a, b) {
    const upper = light(a.shirt) - light(b.shirt), lower = light(a.shorts) - light(b.shorts);
    const top = chroma(a.shirt, b.shirt), bottom = chroma(a.shorts, b.shorts);
    return Math.max(Math.abs(upper + lower) / 64, Math.abs(upper - lower) / 36,
      top / 18, bottom / 20, (top + bottom) / 27);
  }

  function median(colors) {
    if (colors.length < 28) return null;
    const mid = colors.length >> 1;
    const color = [0, 1, 2].map(i => colors.map(c => c[i]).sort((a, b) => a - b)[mid]);
    const consistent = colors.filter(c => Math.abs(light(c) - light(color)) <= 52 && chroma(c, color) <= 28);
    return consistent.length * 5 >= colors.length * 3 ? color : null;
  }

  // MediaPipe's origin and ImageData's origin are both at the top left.
  // Sample narrow strips along the body, including a rotated or side-on pose.
  function strip({data, width, height}, a, b, start, end, minimum) {
    const dx = (b.x - a.x) * width, dy = (b.y - a.y) * height;
    if (Math.hypot(dx, dy) * Math.min(1, 720 / Math.max(width, height)) < minimum) return [];
    const colors = [];
    for (let row = 0; row < 7; row++) {
      const t = start + (end - start) * row / 6;
      for (let col = -2; col <= 2; col++) {
        const x = Math.round(a.x * width + dx * t - dy * col * 0.035);
        const y = Math.round(a.y * height + dy * t + dx * col * 0.035);
        if (x < 0 || x >= width || y < 0 || y >= height) continue;
        const i = (y * width + x) * 4;
        if (data[i + 3] >= 240) colors.push([data[i], data[i + 1], data[i + 2]]);
      }
    }
    return colors;
  }

  const inFrame = n => Number.isFinite(n) && n >= 0 && n <= 1;
  function point(p) {
    // Some web builds only supply visibility, without presence.
    return inFrame(p?.x) && inFrame(p.y) && inFrame(p.visibility) && p.visibility >= 0.4 &&
      (p.presence === undefined || (inFrame(p.presence) && p.presence >= 0.4));
  }

  function measure(image, pose) {
    const person = {box: {x: 0, y: 0, width: 0, height: 0}, shirt: null, shorts: null};
    if (!Array.isArray(pose) || pose.length !== 33) return person;
    const torso = [pose[11], pose[12], pose[23], pose[24]].filter(point);
    if (torso.length < 2) return person;
    const xs = torso.map(p => p.x), ys = torso.map(p => p.y);
    const left = Math.min(...xs), right = Math.max(...xs), top = Math.min(...ys), bottom = Math.max(...ys);
    const span = Math.max(right - left, bottom - top);
    if (span <= 0.045) return person;
    const pad = Math.max(0.015, span * 0.15), x = Math.max(0, left - pad), y = Math.max(0, top - pad);
    person.box = {x, y, width: Math.min(1, right + pad) - x, height: Math.min(1, bottom + pad) - y};
    if (!image) return person;
    const shoulders = [], hips = [], legs = [];
    for (const side of [0, 1]) {
      const shoulder = pose[11 + side], hip = pose[23 + side], knee = pose[25 + side];
      if (!point(hip)) continue;
      if (point(shoulder)) { shoulders.push(shoulder); hips.push(hip); }
      if (point(knee)) legs.push(...strip(image, hip, knee, 0.14, 0.41, 12));
    }
    if (!shoulders.length) return person;
    const center = ([a, b = a]) => ({x: (a.x + b.x) / 2, y: (a.y + b.y) / 2});
    person.shirt = median(strip(image, center(shoulders), center(hips), 0.20, 0.66, 18));
    person.shorts = median(legs);
    return person;
  }

  // Require two complete, uniform samples. With one near leg visible,
  // use separate bands along it, and keep these apart from two-leg checks.
  function checkFabric(image, pose, person) {
    person.legColor=null;
    if (!person.shirt) return;
    const thighs=[];
    for (const side of [0,1]) {
      const hip=pose[23+side], knee=pose[25+side];
      if (![hip,knee].every(p=>inFrame(p?.x) && inFrame(p.y) &&
          inFrame(p.visibility) && inFrame(p.presence??1))) return;
      const confidence=Math.min(hip.visibility,knee.visibility,hip.presence??1,knee.presence??1);
      if (confidence<=0) return;
      const dx=(knee.x-hip.x)*image.width, dy=(knee.y-hip.y)*image.height;
      if (!dx && !dy) return;
      thighs.push({hip,knee,side,confidence,x:hip.x*image.width+.375*dx,
                   y:hip.y*image.height+.375*dy,radius:.145*Math.hypot(dx,dy)});
    }
    const [a,b]=thighs;
    const separate=Math.hypot(a.x-b.x,a.y-b.y)>a.radius+b.radius;
    const near=a.confidence>b.confidence?a:b;
    const both=separate && Math.min(a.confidence,b.confidence)>=.65;
    if (!both && (near.confidence<.85 || Math.abs(a.confidence-b.confidence)<.15)) return;
    const patches=both ? thighs.map(t=>strip(image,t.hip,t.knee,.25,.50,18)) :
      [[.21,.33],[.38,.50]].map(([lo,hi])=>strip(image,near.hip,near.knee,lo,hi,40));
    if (patches.some(p=>p.length!==35)) return;
    const shorts=median(patches[0].concat(patches[1])), shirt=person.shirt;
    if (!shorts || !patches.every(p=>p.filter(c=>chroma(c,shorts)<=16 &&
        Math.abs(light(c)-light(shorts))<=32).length>=(both?28:32))) return;
    if (!both) person.profileLeg={side:near.side,color:shorts};
    else if (usable({shirt,shorts}) && (chroma(shirt,shorts)>26 ||
             Math.abs(light(shirt)-light(shorts))>50)) person.legColor=shorts;
  }

  function people(image, poses, {review=false}={}) {
    if (!Array.isArray(poses)) return [];
    const valid = Number.isSafeInteger(image?.width) && image.width > 0 &&
      Number.isSafeInteger(image.height) && image.height > 0 && image.data?.length === image.width * image.height * 4;
    // Keep every candidate, including partial detections, in the detector's original order.
    return Array.from(poses, pose => {
      const person = measure(valid ? image : null, pose);
      if (review) checkFabric(image, pose, person);
      return person;
    });
  }

  function overlap(a, b) {
    const gap = Math.max(0.01, 0.15 * Math.min(a.width, a.height), 0.15 * Math.min(b.width, b.height));
    return a.x < b.x + b.width + gap && b.x < a.x + a.width + gap &&
      a.y < b.y + b.height + gap && b.y < a.y + a.height + gap;
  }

  function match(ref, candidates) {
    if (!usable(ref) || !Array.isArray(candidates)) return null;
    let found = null;
    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i], box = candidate?.box;
      if (!usable(candidate) || !box || ![box.x, box.y, box.width, box.height].every(inFrame) ||
          !box.width || !box.height || box.x + box.width > 1 || box.y + box.height > 1) return null;
      for (let j = 0; j < i; j++) if (overlap(box, candidates[j].box)) return null;
      const delta = distance(ref, candidate);
      if (delta > 1.45) continue;
      // Reject a near miss as well as a second match, even if the closest is exact.
      if (delta > 1 || found !== null) return null;
      found = i;
    }
    return found;
  }

  function reference(candidates, index) {
    if (!Number.isInteger(index) || index < 0 || !Array.isArray(candidates) || index >= candidates.length) return null;
    const chosen = candidates[index];
    if (match(chosen, candidates) !== index) return null;
    return {shirt: chosen.shirt.slice(), shorts: chosen.shorts.slice()};
  }

  // Additional evidence for a single uncertain observation during an
  // already-confirmed movement. This never authorizes a selection or match.
  function reconsider(ref, candidates, poses, aspect){
    if(!usable(ref) || !Array.isArray(candidates) || !Array.isArray(poses) ||
       poses.length!==candidates.length || poses.some(p=>!Array.isArray(p) || p.length!==33) ||
       !Number.isFinite(aspect) || aspect<=0)return null;
    const [a,b]=candidates;
    const delta=p=>rgb(p?.shirt) && rgb(p.shorts) ? distance(ref,p) : Infinity;
    if(candidates.length===1){
      if(![11,12,23,24].every(i=>point(poses[0][i])))return null;
      if(!usable(a) && delta(a)<=.55)return {box:a.box};
      return delta(a)<=1.12 ? {box:a.box,flip:true} : null;
    }
    if(candidates.length!==2 || Math.max(delta(a),delta(b))>1.25 ||
       Math.min(delta(a),delta(b))>1)return null;
    // Reject separated people, even if the second pose is partially hidden.
    const u=a.box,v=b.box,scale=Math.max(u.height,v.height);
    if(!(scale>.1) || Math.min(u.height,v.height)/scale<.75)return null;
    const w=Math.min(u.x+u.width,v.x+v.width)-Math.max(u.x,v.x);
    const h=Math.min(u.y+u.height,v.y+v.height)-Math.max(u.y,v.y);
    if(w<=0 || h<=0 || w*h<.8*Math.min(u.width*u.height,v.width*v.height))return null;
    function same(i){
      const p=poses[0][i],q=poses[1][i];
      return point(p) && point(q) && Math.hypot((p.x-q.x)*aspect,p.y-q.y)<.2*scale;
    }
    if([11,12,13,14,15,16].filter(same).length<3 ||
       [23,24,25,26,27,28].filter(same).length<4)return null;
    return {box:u.height>=v.height?u:v,flip:true};
  }
  function verifyFlip(ref, others, box){
    if(!Array.isArray(others) || !box || others.length!==1 || match(ref,others)!==0 || distance(ref,others[0])>.7)return false;
    const b=others[0].box;
    return Math.abs(1-b.x-b.width/2-box.x-box.width/2)<.045 &&
      Math.abs(b.y+b.height/2-box.y-box.height/2)<.06 &&
      Math.min(b.height,box.height)>.72*Math.max(b.height,box.height);
  }
  return {people, reference, match, reconsider, verifyFlip};
})();
