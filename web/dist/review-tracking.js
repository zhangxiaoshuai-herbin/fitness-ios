'use strict';

// Geometry uses display pixels, so the same limits work in portrait and landscape.
// The index is only meaningful in the frame in which a person was selected.
globalThis.ReviewTracking = (() => {
  const length = (a,b) => Math.hypot(a.x-b.x,a.y-b.y);
  const dot = (a,b) => (a.dx*b.dx+a.dy*b.dy)/(a.span*b.span);
  const close = (a,b) => length(a,b) < Math.max(a.span,b.span)*.78;
  const visible = p => p && [p.x,p.y,p.visibility,p.presence ?? 1].every(n=>n>=0 && n<=1 && Number.isFinite(n))
    && p.visibility>=.4 && (p.presence ?? 1)>=.4;
  const changed = (a,b) => {
    if (!a || !b) return false;
    const delta=a.map((v,i)=>v-b[i]);
    const light=(delta[0]+delta[1]+delta[2])/3;
    return Math.abs(light)>72 || delta.some(d=>Math.abs(d-light)>38);
  };

  // A shadow may darken all channels. Require a strong change in both
  // chroma and its direction before rejecting an otherwise plausible match.
  function differentHue(a,b) {
    if (!a || !b) return false;
    const light=c=>(c[0]+2*c[1]+c[2])/4, scale=c=>Math.max(36,Math.max(...c)-Math.min(...c));
    const la=light(a),lb=light(b),sa=scale(a),sb=scale(b);
    return la>=18 && la<=230 && lb>=18 && lb<=230 &&
      a.some((v,i)=>Math.abs(v-la-b[i]+lb)>38) &&
      Math.hypot(...a.map((v,i)=>(v-la)/sa-(b[i]-lb)/sb))>.60;
  }
  function body(points,person,w,h) {
    const sides=[0,1].filter(i=>visible(points?.[11+i]) && visible(points?.[23+i]));
    if (!sides.length || !person?.box?.width || !person.box.height) return null;
    const mean = (base,key) => sides.reduce((sum,i)=>sum+points[base+i][key],0)/sides.length;
    const x0=w*mean(11,'x'), y0=h*mean(11,'y'), dx=w*mean(23,'x')-x0, dy=h*mean(23,'y')-y0;
    const span=Math.hypot(dx,dy);
    if (!(span>=Math.max(12,Math.min(w,h)*.055))) return null;
    return {x:x0+dx/2,y:y0+dy/2,dx,dy,span,box:person.box,shirt:person.shirt,legColor:person.legColor,profileLeg:person.profileLeg};
  }
  function overlap(a,b) {
    const x=Math.max(0,Math.min(a.x+a.width,b.x+b.width)-Math.max(a.x,b.x));
    const y=Math.max(0,Math.min(a.y+a.height,b.y+b.height)-Math.max(a.y,b.y));
    return x*y/Math.min(a.width*a.height,b.width*b.height);
  }
  function selectable(bodies,i) {
    const b=bodies[i];
    return !!b && bodies.every((p,j)=>p && (i===j || (!close(p,b) && overlap(p.box,b.box)<.35)));
  }

  function create(bodies,index,time) {
    if (!selectable(bodies,index)) throw new RangeError('请从人物分开的画面开始。');
    // Keep only the selected opening's reference. Never learn a replacement
    // from a later observation or use trouser colour to pick a person.
    const {shirt,legColor,profileLeg}=bodies[index];
    const conflicts=p=>{
      if (differentHue(legColor,p.legColor)) return true;
      // In side view the far leg is often hidden. A change must be on the
      // same side and clearly different from both shirts, even during a bend.
      const leg=p.profileLeg;
      return profileLeg && leg && profileLeg.side===leg.side &&
        differentHue(profileLeg.color,leg.color) && differentHue(shirt,leg.color) &&
        differentHue(p.shirt,leg.color);
    };
    let last=bodies[index], others=bodies.filter(p=>p!==last), previous=[], earlier=[], previousTime=time, earlierTime=time, stopped=false;
    const stop=reason=>{stopped=true;return {stop:reason};};
    function next(frame,now) {
      const elapsed=now-time;
      if (stopped || !(elapsed>0 && elapsed<=.211)) return stop('画面不连续，跟随已停止。');
      if (!frame.length || frame.some(p=>!p)) return stop('没看清肩膀和髋部，跟随已停止。');
      const near=frame.filter(p=>close(p,last));
      if (!near.length) return stop('没跟上刚才选的人。');
      if (near.some(conflicts)) return stop('裤子颜色明显变化，无法确认还是同一个人。请回看中断处。');
      const guard=others.concat(previous);
      if (near.some(p=>guard.some(q=>close(q,p)))) return stop('旁人靠得太近，无法分清。');
      if (near.length>1) {
        // A detector may return two skeletons at one location. Do not trust
        // either of them. Inspect a neighbouring image without advancing time,
        // position, colours or the counter, only in an otherwise solo scene.
        const a=near[0],b=near[1];
        if (near.length===2 && frame.length===2 && !guard.length &&
            overlap(a.box,b.box)>.45 && dot(a,b)>.65 &&
            length(a,b)<Math.max(a.span,b.span)*.52 &&
            !changed(a.shirt,b.shirt) && !near.some(p=>changed(shirt,p.shirt))) return {retry:true};
        return stop('识别框重叠，没能确认是同一个人。请回看中断处。');
      }
      const p=near[0];
      if (!selectable(frame,frame.indexOf(p))) return stop('人物重叠了，已停止跟随。');
      if (dot(p,last)<=0 || p.span<last.span*.55 || p.span>last.span*1.7 ||
          length(p,last)>last.span*Math.min(.78,.28+elapsed*3.2))
        return stop('身体朝向或位置突然变化，跟随已停止。');
      if (changed(shirt,p.shirt) || changed(last.shirt,p.shirt))
        return stop('衣服颜色变化较大，无法确认还是同一个人。');
      earlier=previous;earlierTime=previousTime;previousTime=time;
      previous=others;others=frame.filter(v=>v!==p);
      last=p;time=now;
      return {index:frame.indexOf(p)};
    }
    function missed(frame,now) {
      if(stopped || now<=time || now-time>.211)return false;
      if(others.length || previous.length) {
        // A duplicate detection or one missing torso can occur in a wide shot.
        // Only resample when the same distant neighbour was already present
        // for two observations. This never commits a pose or advances time.
        if(others.length!==1 || previous.length!==1 || !shirt || !last.shirt ||
            (frame.length!==1 && frame.length!==3) || !frame.every(Boolean))return false;
        const other=others[0], prior=previous[0];
        const remote=p=>Math.abs(last.x-p.x)>2.8*Math.max(last.span,p.span) &&
          overlap(last.box,p.box)===0;
        if(!remote(other) || !remote(prior) || !close(other,prior))return false;
        const far=frame.filter(remote), near=frame.filter(p=>close(p,last));
        if(far.length!==1 || !close(far[0],other) || changed(far[0].shirt,other.shirt))return false;
        if(frame.length===1)return true;
        if(near.length!==2 || near.some(conflicts))return false;
        const [a,b]=near;
        return !!a.shirt && !!b.shirt && overlap(a.box,b.box)>.45 && dot(a,b)>.65 &&
          length(a,b)<Math.max(a.span,b.span)*.52 && !changed(a.shirt,b.shirt) &&
          !near.some(p=>changed(shirt,p.shirt));
      }
      if(!frame.length)return true;
      // A far-off detection is never a replacement for the selected person.
      // Do not skip an overlapping candidate or a partially visible body.
      return frame.length===1 && !!frame[0] && !close(frame[0],last) &&
        overlap(frame[0].box,last.box)===0;
    }
    // Re-examine only an empty lane. No crop is allowed to replace an
    // ambiguous, partly visible or overlapping full-frame detection.
    function lane(frame,now,w) {
      if(stopped || !(now>time && now-time<=.211) || !shirt || !last.shirt ||
          !frame.length || !(w>0))return null;
      let recent=others, prior=previous;
      // One bystander miss is acceptable only with two recent sightings
      // of the same isolated neighbour. Still require a current detection.
      if(!others.length || !previous.length){
        if(now-earlierTime>.4 || frame.length!==1 || earlier.length!==1 ||
            others.length+previous.length!==1)return null;
        recent=others.length?others:previous;prior=earlier;
        if(changed(prior[0].shirt,recent[0].shirt) || changed(recent[0].shirt,frame[0]?.shirt))return null;
      }
      const far=p=>p && Math.abs(p.x-last.x)>2.5*Math.max(last.span,p.span) &&
        overlap(last.box,p.box)===0;
      const guard=recent.concat(prior);
      if(!guard.every(far) || !frame.every(far) ||
          !frame.every(p=>recent.some(q=>close(p,q))) ||
          !recent.every(q=>prior.some(r=>close(q,r))) ||
          !recent.every(q=>frame.some(p=>close(p,q))))return null;
      const radius=Math.min(1.85*last.span,...frame.map(p=>Math.abs(p.x-last.x)*.5));
      const left=Math.max(0,Math.round(last.x-radius));
      const right=Math.min(w,Math.round(last.x+radius));
      if(right-left<2.1*last.span || frame.some(p=>p.box.x*w<right && (p.box.x+p.box.width)*w>left))return null;
      return {left,width:right-left};
    }
    function corroborated(a,b) {
      const consistent=p=>p && p.shirt && !conflicts(p) && !changed(shirt,p.shirt) && !changed(last.shirt,p.shirt) &&
        length(last,p)<.52*last.span && dot(p,last)>.7 && p.span>last.span*.68 && p.span<last.span*1.4;
      return !stopped && !!consistent(a) && !!consistent(b) && !changed(a.shirt,b.shirt) &&
        length(a,b)<.18*last.span && dot(a,b)>.89;
    }
    // The same displayed image is not another sighting and cannot age
    // out a bystander. Preserve geometry and require a solo continuation.
    function hold(now){
      if(stopped || !(now>time && now-time<=.211) || !shirt || !last.shirt ||
          others.length || previous.length || earlier.length)return false;
      time=now;
      return true;
    }
    return {next,missed,lane,corroborated,hold};
  }
  // Two estimates of the same torso can occur after browser transcoding.
  // Require a unique independent observation at a second image scale,
  // and corroboration from both upper and lower joints of BOTH estimates.
  function agrees(poses,solo,w,h,anchor,observed){
    if(!anchor || !observed || !anchor.shirt || !observed.shirt ||
        changed(anchor.shirt,observed.shirt) || dot(anchor,observed)<.84 ||
        length(anchor,observed)>.23*anchor.span || poses.length!==2)return false;
    function same(p,q) {
      return visible(p) && visible(q) && Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<.33*anchor.span;
    }
    return poses.every(pose=>[11,12].some(i=>same(pose[i],solo[i])) &&
      [23,24].every(i=>same(pose[i],solo[i])) &&
      [25,26,27,28].filter(i=>same(pose[i],solo[i])).length>=3);
  }
  function sameSide(a,b,w,h,span){
    return [0,1].some(side=>[11,23,25,27].every(base=>{
      const p=a[base+side],q=b[base+side];
      return visible(p) && visible(q) && Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<.28*span;
    }));
  }
  // At the bottom of a side-on squat the far leg can disappear. Require
  // the same planted foot and complete near side in every view. A second
  // visible leg may not contradict that match, even in just one pair.
  function sameSquat(views,w,h) {
    if (views.length<2 || views.some(v=>!v?.body?.shirt || v.pose?.length!==33)) return false;
    const strong=p=>visible(p) && p.visibility>=.6 && (p.presence??1)>=.6;
    if (![0,1].some(side=>{
      // Restrict recovery to a bent leg in a side view with an uncertain
      // far leg. Two fully observed skeletons remain ambiguous.
      if (!views.slice(0,2).some(v=>!visible(v.pose[26-side]) || !visible(v.pose[28-side])))return false;
      return views.every(({pose,body})=>{
        if (![11,23,25,27].every(i=>strong(pose[i+side])))return false;
        const hip=pose[23+side], knee=pose[25+side], ankle=pose[27+side];
        return pose[11+side].y<hip.y && Math.abs(hip.y-knee.y)*h<.65*body.span &&
          Math.abs(hip.x-knee.x)*w>.25*body.span && ankle.y>Math.max(hip.y,knee.y);
      });
    }))return false;
    if (!views.every(v=>[11,12,23,24].every(i=>visible(v.pose[i]))))return false;
    for (let i=0;i<views.length;i++) for (let j=0;j<i;j++) {
      const a=views[i].body, b=views[j].body, span=Math.max(a.span,b.span);
      if (!(Math.min(a.span,b.span)>=.75*span && dot(a,b)>.9 &&
            length(a,b)<.22*span && overlap(a.box,b.box)>.83) || changed(a.shirt,b.shirt))return false;
      for (const k of [11,12,23,24,25,26,27,28]) {
        const p=views[i].pose[k], q=views[j].pose[k];
        if (!visible(p) || !visible(q))continue;
        const limit=k<=12 ? .42 : k<=24 ? .23 : k<=26 ? .36 : .19;
        if (Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)>limit*span)return false;
      }
    }
    return true;
  }
  // On some side views the detector puts a short second torso inside
  // the lifter's waist. Never follow that extra torso. Require the same
  // two feet, a stationary stance and a single matching full-size pose
  // in each reflected image, in addition to the normal colour checks.
  function waistPair(views,w,h){
    if(views.length!==4 ||
        views.some(v=>!v.body?.shirt || v.pose?.length!==33))return null;
    const pair=(a,b)=>a.body.span>b.body.span?[a,b]:[b,a];
    const [a,small]=pair(views[0],views[1]), [b,other]=pair(views[2],views[3]);
    if(!sameSquat([a,b],w,h) || small.body.y<=a.body.y || other.body.y<=b.body.y ||
       changed(a.body.shirt,small.body.shirt) || changed(b.body.shirt,other.body.shirt))return null;
    return [a,small,b,other];
  }
  function nestedSquat(views,history,w,h,mirrors){
    const sorted=waistPair(views,w,h);
    if(!sorted || history.length!==3)return null;
    const [a,small,b,other]=sorted;
    if(mirrors){
      // Both full-size estimates must agree with both independent mirrors.
      // Validate each short torso against EACH mirror, regardless of order.
      // Never use this to resolve independent legs or an unseen stance.
      if(mirrors.length!==2 || !sameSquat([a,b,...mirrors],w,h))return null;
      for(const i of [27,28]){
        const feet=[a,b].map(v=>v.pose[i]).filter(visible);
        if(!feet.length || history.filter(p=>visible(p[i])).length<2)return null;
        for(const m of mirrors){
          const foot=m.pose[i];
          if(!visible(foot) || foot.visibility<.6 || (foot.presence??1)<.6)return null;
          if(!feet.every(p=>Math.hypot((p.x-foot.x)*w,(p.y-foot.y)*h)<.15*m.body.span))return null;
        }
      }
      for(const [full,inner] of [[a,small],[b,other]]){
        for(const i of [27,28]){
          const p=full.pose[i],q=inner.pose[i];
          if(!visible(q) || (visible(p) && Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)>=.27*full.body.span))return null;
        }
      }
      for(const m of mirrors){
        if(!sharedStance(m,small,m,other,history,w,h))return null;
      }
      return [a,b];
    }
    return sharedStance(a,small,b,other,history,w,h)?[a,b]:null;
  }
  // At depth the two ordinary views can both hide one ankle. Do not
  // infer it from a reflection. Require the full pair to repeat at a
  // third scale and both stationary feet to reappear on the main body.
  function repeatedWaist(views,history,w,h,mirrors,readPair){
    const sorted=waistPair(views,w,h);
    if(!sorted || history?.length!==3 || mirrors?.length!==2)return null;
    const [a,x,b,y]=sorted;
    const hidden=[27,28].filter(i=>!visible(a.pose[i]) && !visible(b.pose[i]));
    if(hidden.length!==1 || !sameSquat([a,b,...mirrors],w,h))return null;
    for(const i of [27,28]){
      if(history.filter(p=>visible(p[i])).length<2 ||
          !mirrors.every(m=>visible(m.pose[i]) && m.pose[i].visibility>=.85 &&
            (m.pose[i].presence??1)>=.85))return null;
    }
    if(!mirrors.every(m=>sharedStance(m,x,m,y,history,w,h)))return null;
    const extra=readPair();
    if(extra?.length!==2)return null;
    const third=waistPair([a,x,...extra],w,h);
    if(!third)return null;
    const [,,c,z]=third;
    if(!sameSquat([a,b,c,...mirrors],w,h))return null;
    // A new body, a different short torso or an independent leg vetoes
    // this check. No landmarks are copied into the counting skeleton.
    const near=(p,q,r)=>visible(p) && visible(q) &&
      Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<r*a.body.span;
    const nearKnee=hidden[0]===28?25:26;
    for(const v of [x,y]){
      if(changed(v.body.shirt,z.body.shirt) ||
         ![11,12,23,24,27,28,nearKnee].every(i=>near(v.pose[i],z.pose[i],.2)))return null;
      const knee=hidden[0]-2;
      if(visible(v.pose[knee]) && visible(z.pose[knee]) && !near(v.pose[knee],z.pose[knee],.2))return null;
    }
    for(const i of [27,28]){
      if(!mirrors.every(m=>near(m.pose[i],c.pose[i],.15)) ||
         !history.every(p=>!visible(p[i]) || near(p[i],c.pose[i],.15)))return null;
      for(const v of [a,b])if(visible(v.pose[i]) && !near(v.pose[i],c.pose[i],.15))return null;
    }
    return [a,b,c];
  }
  function sharedStance(a,small,b,other,history,w,h){
    const near=(p,q,r)=>visible(p) && visible(q) &&
      Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<r;
    const pairs=[[a,small],[b,other]];
    for(const [full,inner] of pairs){
      const x=full.body,y=inner.body;
      if(y.span<.45*x.span || y.span>.70*x.span || dot(x,y)<.65 ||
          overlap(x.box,y.box)<.9 || y.box.width*y.box.height>.48*x.box.width*x.box.height ||
          y.y-x.y<.15*x.span || changed(x.shirt,y.shirt))return null;
      // Distinct feet, even with the same outfit, rule out this recovery.
      if(![27,28].every(i=>near(full.pose[i],inner.pose[i],.27*x.span)))return null;
    }
    // Rescaling can move a knee by a few pixels. Require the same
    // confident knee in both pairs and cap both mean and peak error.
    if(![25,26].some(i=>{
      const error=pairs.map(([full,inner])=>{
        const p=full.pose[i],q=inner.pose[i];
        if(!visible(p) || !visible(q) || Math.min(p.visibility,q.visibility)<.6)return Infinity;
        return Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)/full.body.span;
      });
      return Math.max(...error)<.22 && (error[0]+error[1])/2<.18;
    }))return null;
    if(changed(small.body.shirt,other.body.shirt) ||
        ![11,12,23,24,27,28].every(i=>near(small.pose[i],other.pose[i],.17*a.body.span)))return null;
    // Both feet must be distinct and match their own previously tracked
    // positions. A foot concealed in the entire history is not evidence.
    if(near(a.pose[27],a.pose[28],.34*a.body.span))return null;
    for(const i of [27,28]){
      const seen=history.map(p=>p[i]).filter(visible);
      if(!seen.length || !seen.every(p=>near(a.pose[i],p,.26*a.body.span)))return null;
    }
    return true;
  }
  // A stalled VP8 camera can produce an extra short waist skeleton at
  // depth. Compare a transient grid of colour means in the PREVIOUS
  // subject's fixed coordinates. Never centre it on a new candidate.
  function stanceGrid(image,anchor) {
    if(!image)return null;
    const {width:w,height:h,data}=image;
    if(!anchor || !data || data.length!==w*h*4 || !(anchor.span>=50))return null;
    const step=anchor.span/9, left=anchor.x-10*step, top=anchor.y-8*step;
    if(!(left>=0 && top>=0 && left+20*step<=w && top+24*step<=h))return null;
    const grid=new Uint8Array(20*24*3);
    let low=255,high=0;
    for(let j=0;j<24;j++)for(let i=0;i<20;i++){
      const x0=Math.round(left+i*step),x1=Math.round(left+(i+1)*step);
      const y0=Math.round(top+j*step),y1=Math.round(top+(j+1)*step);
      let r=0,g=0,b=0;
      for(let y=y0;y<y1;y++)for(let x=x0;x<x1;x++){
        const k=(y*w+x)*4;
        if(data[k+3]!==255)return null;
        r+=data[k];g+=data[k+1];b+=data[k+2];
      }
      const n=(x1-x0)*(y1-y0),idx=(j*20+i)*3;
      grid[idx]=r/n;grid[idx+1]=g/n;grid[idx+2]=b/n;
      const light=(r+g+b)/(3*n);
      low=Math.min(low,light);high=Math.max(high,light);
    }
    return high-low>=70?grid:null;
  }
  function stillSquat(views,history,w,h,mirrors,prior,pixels){
    if(!prior?.grid || history?.length!==3 || mirrors?.length!==2 ||
       prior.pose!==history[2] || pixels?.width!==w || pixels?.height!==h)return null;
    const sorted=waistPair(views,w,h);
    if(!sorted)return null;
    const [a,x,b,y]=sorted, strong=[a,b,...mirrors];
    if(!sameSquat(strong,w,h) || !prior.body?.shirt ||
       changed(prior.body.shirt,a.body.shirt) || changed(x.body.shirt,y.body.shirt))return null;
    const unit=prior.body.span;
    const near=(p,q,r)=>visible(p) && visible(q) && Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<unit*r;
    // Both feet were seen separately before this frame and remain in
    // exactly those positions in both independent, single-person mirrors.
    if(near(prior.pose[27],prior.pose[28],.35))return null;
    for(const i of [27,28]){
      if(!history.every(p=>near(p[i],prior.pose[i],.15)))return null;
      if(!mirrors.every(m=>m.pose[i]?.visibility>=.85 && near(m.pose[i],prior.pose[i],.13)))return null;
      if(strong.some(v=>visible(v.pose[i]) && !near(v.pose[i],prior.pose[i],.15)))return null;
    }
    for(const v of strong)if(![11,12,23,24].every(i=>near(v.pose[i],prior.pose[i],.22)))return null;
    // Allow exactly one unobserved far ankle in the two short boxes;
    // a visible conflicting ankle or a distinct knee rules this out.
    if(![0,1].some(side=>{
      const leg=25+side,foot=27+side,far=28-side;
      return [a,b].every(v=>near(v.pose[leg],prior.pose[leg],.16)) &&
        mirrors.every(v=>near(v.pose[leg],prior.pose[leg],.27)) &&
        [[x,a],[y,b]].every(([v,parent])=>v.pose[foot]?.visibility>=.85 &&
          near(v.pose[foot],prior.pose[foot],.27) && v.pose[leg]?.visibility>=.85 &&
          near(v.pose[leg],parent.pose[leg],.27) && mirrors.some(m=>near(v.pose[leg],m.pose[leg],.24))) &&
        [x,y].filter(v=>!visible(v.pose[far]) && !visible(v.pose[far-2])).length===1 &&
        [x,y].some(v=>v.pose[far]?.visibility>=.85 && near(v.pose[far],prior.pose[far],.19));
    }))return null;
    for(const [full,inner] of [[a,x],[b,y]]){
      const p=full.body,q=inner.body;
      if(q.span<.45*p.span || q.span>.70*p.span || dot(p,q)<.65 || overlap(p.box,q.box)<.9 ||
         q.box.width*q.box.height>.48*p.box.width*p.box.height || q.y-p.y<.15*p.span)return null;
    }
    if(![11,12,23,24].every(i=>near(x.pose[i],y.pose[i],.18)))return null;
    return unchangedGrid(prior,pixels)?[a,b]:null;
  }
  function unchangedGrid(prior,pixels){
    const grid=stanceGrid(pixels,prior.body);
    if(!grid || grid.length!==prior.grid.length)return false;
    let total=0,unequal=0;
    for(let i=0;i<grid.length;i+=3){
      const delta=(Math.abs(grid[i]-prior.grid[i])+Math.abs(grid[i+1]-prior.grid[i+1])+Math.abs(grid[i+2]-prior.grid[i+2]))/3;
      if(delta>55)return false;
      if(delta>20)unequal++;
      total+=delta;
    }
    return total<=4*480 && unequal<=16;
  }
  // A side-on thigh can be labelled as a second, upside-down torso.
  // This only nominates a pose for full-frame rechecks. A short person,
  // an upright torso, or even one new foot position cannot pass by size.
  function thighCandidate(raw,history,prior){
    const {bodies,poses,w,h,pixels}=raw;
    if(!prior?.grid || !prior.body?.shirt || history?.length!==3 ||
       history[2]!==prior.pose || bodies.length!==2 || !bodies.every(b=>b?.shirt))return null;
    const i=bodies[0].span>bodies[1].span?0:1;
    const main=bodies[i],inner=bodies[1-i],pose=poses[i],extra=poses[1-i],unit=main.span;
    if(main.dy<.75*unit || inner.span<.4*unit || inner.span>.65*unit ||
       inner.dy>-.18*inner.span || dot(inner,main)>-.2 ||
       inner.y<main.y+.42*unit || inner.y>main.y+.78*unit ||
       inner.box.width*inner.box.height>.4*main.box.width*main.box.height ||
       overlap(main.box,inner.box)<.45 || changed(main.shirt,inner.shirt) ||
       changed(main.shirt,prior.body.shirt))return null;
    const near=(p,q,r)=>visible(p) && visible(q) && Math.hypot((p.x-q.x)*w,(p.y-q.y)*h)<r*unit;
    const strong=p=>visible(p) && p.visibility>=.65 && (p.presence??1)>=.65;
    // An occluded ankle in the oldest observation needs BOTH the heel
    // and toe at the same locations. The last two ankles must be visible.
    const planted=k=>history.every((p,j)=>near(p[k],pose[k],.16) ||
      (j===0 && !visible(p[k]) && near(p[k+2],pose[k+2],.12) && near(p[k+4],pose[k+4],.16)));
    if(![11,12,23,24,25,26,27,28].every(k=>strong(extra[k])) ||
       ![27,28].every(planted) ||
       near(pose[27],pose[28],.35))return null;
    // The two false legs split above and below the thigh, both well
    // above the lifter's planted feet. Reject any plausible standing pair.
    if(![0,1].some(side=>extra[27+side].y<extra[23+side].y-.25*unit/h &&
        extra[28-side].y>extra[24-side].y+.25*unit/h) ||
       Math.max(extra[27].y,extra[28].y)>=Math.min(pose[27].y,pose[28].y)-.06*unit/h)return null;
    const aligned=[0,1].some(side=>{
      const hip=pose[23+side],knee=pose[25+side];
      if(![11,23,25,27].every(k=>strong(pose[k+side])) ||
         Math.abs(hip.y-knee.y)*h>.35*unit || Math.abs(hip.x-knee.x)*w<.5*unit)return false;
      const axis=(knee.x-hip.x)*w*inner.dx+(knee.y-hip.y)*h*inner.dy;
      return axis>.72*inner.span*Math.hypot((knee.x-hip.x)*w,(knee.y-hip.y)*h) &&
        [11,12].every(k=>near(extra[k],hip,.44)) && [23,24].every(k=>near(extra[k],knee,.34));
    });
    if(!aligned || !unchangedGrid(prior,pixels))return null;
    return {body:main,pose};
  }
  // Normalize a left-facing squat during flexion only. Both orientations
  // use the entire frame, including any other people in the background.
  function facingLeft(pose,w,h) {
    return [0,1].some(side=>{
      const [hip,knee,ankle]=[23,25,27].map(i=>pose?.[i+side]);
      if(![hip,knee,ankle].every(p=>visible(p) && p.visibility>=.65 && (p.presence??1)>=.65))return false;
      const dx=(hip.x-knee.x)*w,dy=(hip.y-knee.y)*h;
      return hip.y<ankle.y && dx>.55*Math.hypot(dx,dy);
    });
  }
  function unflip(points){
    // Mirror back into camera coordinates before using a previous ankle
    // or the left and right repetition histories. Do not retain face data.
    return points.map((_,i)=>{
      if(i<11)return null;
      const p=points[i%2?i+1:i-1];
      return {...p,x:1-p.x};
    });
  }
  return {facingLeft,unflip,body,selectable,create,agrees,sameSide,sameSquat,waistPair,nestedSquat,repeatedWaist,stanceGrid,stillSquat,thighCandidate};
})();
