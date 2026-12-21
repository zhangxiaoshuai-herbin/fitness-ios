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

  function body(points,person,w,h) {
    const sides=[0,1].filter(i=>visible(points?.[11+i]) && visible(points?.[23+i]));
    if (!sides.length || !person?.box?.width || !person.box.height) return null;
    const mean = (base,key) => sides.reduce((sum,i)=>sum+points[base+i][key],0)/sides.length;
    const x0=w*mean(11,'x'), y0=h*mean(11,'y'), dx=w*mean(23,'x')-x0, dy=h*mean(23,'y')-y0;
    const span=Math.hypot(dx,dy);
    if (!(span>=Math.max(12,Math.min(w,h)*.055))) return null;
    return {x:x0+dx/2,y:y0+dy/2,dx,dy,span,box:person.box,shirt:person.shirt};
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
    const shirt=bodies[index].shirt;
    let last=bodies[index], others=bodies.filter(p=>p!==last), previous=[], earlier=[], previousTime=time, earlierTime=time, stopped=false;
    const stop=reason=>{stopped=true;return {stop:reason};};
    function next(frame,now) {
      const elapsed=now-time;
      if (stopped || !(elapsed>0 && elapsed<=.211)) return stop('画面不连续，跟随已停止。');
      if (!frame.length || frame.some(p=>!p)) return stop('没看清肩膀和髋部，跟随已停止。');
      const near=frame.filter(p=>close(p,last));
      if (!near.length) return stop('没跟上刚才选的人。');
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
        if(near.length!==2)return false;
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
      const consistent=p=>p && p.shirt && !changed(shirt,p.shirt) && !changed(last.shirt,p.shirt) &&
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
  return {body,selectable,create,agrees,sameSide,sameSquat,waistPair,nestedSquat};
})();
