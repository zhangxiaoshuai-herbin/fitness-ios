'use strict';

// One instance per uninterrupted, explicitly selected person. No images,
// landmarks or wall-clock estimates are retained. Angles use display pixels.
globalThis.RepCycles = (() => {
  const unit = n => Number.isFinite(n) && n >= 0 && n <= 1;

  function joint(p, width, height, floor=.6) {
    if (!unit(p?.x) || !unit(p?.y) || !unit(p.visibility) ||
        (p.presence !== undefined && !unit(p.presence))) return null;
    // The browser version of Pose Landmarker may omit presence entirely.
    const score = Math.min(p.visibility, p.presence ?? 1);
    // A weak far-side estimate can stay nearly straight throughout a squat.
    // Only clear observations can establish *or contradict* a return.
    return score >= floor ? {x:p.x*width, y:p.y*height, score} : null;
  }

  function sample(kind, time, points, width, height, side) {
    if (!Array.isArray(points) || points.length !== 33) return null;
    const at = i => joint(points[i + side], width, height);
    const shoulder = at(11), hip = at(23), ankle = at(27);
    const pull = kind === 'pulldown';
    if (!shoulder || (!pull && (!hip || !ankle))) return null;
    const squat = kind === 'squat';
    const a = squat ? hip : shoulder, b = pull ? joint(points[13+side],width,height,.4) : at(squat ? 25 : 13);
    const c = squat ? ankle : joint(points[15+side],width,height,pull ? .35:.6);
    if (!b || !c) return null;
    const span = ankle?.x - shoulder.x, rise = ankle?.y - shoulder.y;
    const size = Math.min(width, height);
    if (pull) {
      // Feet can be out of shot. Only follow an upright torso and a wrist
      // above its elbow. Don't score an arm inferred inside bottom padding.
      if (!hip || hip.y-shoulder.y < Math.max(.06*size,.65*Math.abs(hip.x-shoulder.x)) ||
          c.y>=b.y || c.y>shoulder.y+.12*size) return null;
    } else if (squat) {
      if (rise < Math.max(0.15*size, Math.abs(span)) || shoulder.y >= hip.y ||
          ankle.y <= hip.y || ankle.y <= b.y) return null;
    } else {
      // A horizontal body, hands below the shoulders and a visible supporting
      // foot distinguish a side-on push-up from a standing curl or a bench press.
      if (Math.abs(span) < Math.max(0.18*width, 1.15*Math.abs(rise)) ||
          (hip.x-shoulder.x)/span < 0.12 || (hip.x-shoulder.x)/span > 0.8 ||
          c.y < shoulder.y || Math.abs(c.x-shoulder.x) > 0.5*Math.abs(span)) return null;
    }
    const ax = a.x-b.x, ay = a.y-b.y, cx = c.x-b.x, cy = c.y-b.y;
    const upper = Math.hypot(ax, ay), lower = Math.hypot(cx, cy);
    // The cable may hide the grip in front of the face. A short
    // projection can keep an already established start, never a turn.
    if (pull && upper+lower<.15*size && Math.min(upper,lower)>=.02*size)
      return {short:true,length:upper+lower};
    if (Math.min(upper, lower) < Math.max(4, 0.025*size)) return null;
    const length=upper+lower;
    if (pull && (length<.15*size || Math.min(upper,lower)<.18*length)) return null;
    const cosine = (ax*cx + ay*cy) / (upper*lower);
    const degrees = Math.acos(Math.max(-1, Math.min(1, cosine))) * 180 / Math.PI;
    return {
      s:shoulder,h:hip,a:ankle, time, angle: Math.round(degrees * 100) / 100,
      reach: pull?a.y-c.y:c.y-a.y, length,
      weak:pull && Math.min(b.score,c.score)<.6,
      overhead:!pull || (a.y-c.y>=.6*length && a.y-b.y>=.23*length),
      lowered:!pull || b.y>=a.y-.05*length,
      score: pull ? Math.min(shoulder.score,b.score,c.score) :
        Math.min(shoulder.score, hip.score, ankle.score, b.score, c.score)
    };
  }

  // Independent left/right state. Never join a descent on one side to an
  // extension on the other. A single low point or a lone straight frame is
  // insufficient to establish a complete repetition.
  function limb(anchor=null, pull=false) {
    const extended=pull?155:150;
    let weakSince=null, shortAt=null;
    let prev = anchor, top = anchor, dip = null, peak = null, lowering = false;
    const log = {cycles:[], visible:anchor?1:0, score:anchor?.score??0, missing:[], bends:[], uncertain:false};
    function reset() {
      if (dip || lowering) log.uncertain = true;
      lowering = false;weakSince=shortAt=null;
      prev = top = dip = peak = null;
    }
    function add(time, now) {
      // A briefly uncertain grip can maintain continuity, never confirm
      // a turn. Both endpoints still require two clear observations.
      if(now?.short){
        if(top && !dip && !lowering && shortAt===null && time-top.time<=.45 &&
           now.length<.62*top.length){
          shortAt=time;prev=peak=null;return;
        }
        now=null;
      }
      if(now?.weak){
        weakSince??=time;
        if(time-weakSince<.18){prev=peak=null;return;}
        now=null;
      }else weakSince=null;
      if (!now) {
        log.missing.push(time);
        reset();
        return;
      }
      shortAt=null;
      log.visible++;
      log.score += now.score;
      if (now.lowered && now.angle <= 105) log.bends.push(time);
      if (peak) {
        if (!now.overhead || time-peak.onset > 0.25 || peak.angle >= 165 || now.angle < peak.angle-3) peak = null;
        else if (now.angle > peak.angle+2) {
          log.cycles.at(-1).end = time;
          peak.angle = now.angle;
        }
      }
      if (now.lowered && now.angle <= 105 && top && (!dip || (!dip.supported && time-dip.time > 0.26))) {
        dip = {time, reach:now.reach, supported:prev?.lowered && prev.angle <= 115, angle:now.angle, bottom:time};
      }
      if (dip && now.lowered && now.angle <= 115) {
        dip.reach = Math.min(dip.reach, now.reach);
        if(now.angle<dip.angle){dip.angle=now.angle;dip.bottom=time;}
        if ((!pull || (prev?.lowered && prev.angle<=115)) && time > dip.time && time-dip.time <= 0.26) dip.supported = true;
      }
      if (now.angle < 135 && prev?.angle < 135) lowering = true;
      if (now.overhead && prev?.overhead && now.angle >= extended && prev.angle >= 145) {
        if (dip) {
          // Require a return in both angle and relative height. Reject
          // an isolated kink in an otherwise stationary limb.
          const excursion = Math.min(top.reach, now.reach)-dip.reach;
          // The second frame confirms the return. Mark the first clear
          // extension and avoid drifting into a later rest.
          const onset = prev.angle >= extended ? prev : now;
          const end = onset.angle < 165 && now.angle > onset.angle+2 ? now : onset;
          if (dip.supported && end.time-dip.time >= 0.2 && end.time-top.time >= 0.4 &&
              excursion >= (pull ? .32:.16)*top.length) {
            log.cycles.push({start:top.time, bent:dip.bottom, angle:dip.angle, end:end.time});
            peak = {onset:onset.time, angle:end.angle};
          } else log.uncertain = true;
          dip = null;
        } else if (lowering) log.uncertain = true;
        lowering = false;
        top = now;
      }
      prev = now;
    }
    // An already confirmed return can also be the next starting
    // position. Carry scalar measurements only, never the previous cue.
    function extension(){
      if(!prev)return null;
      if(prev!==top)return false;
      const {time,angle,reach,length,score}=top;
      return {time,angle,reach,length,score,overhead:true};
    }
    return {add, reset, extension, read:() => ({...log, uncertain:log.uncertain || lowering || !!dip,
      pending:dip?.supported ? dip.bottom : null})};
  }

  const overlaps = (a, b) => Math.max(a.start, b.start) < Math.min(a.end, b.end);
  function compatible(main, other, samples) {
    if (main.cycles.length === other.cycles.length) {
      return main.cycles.every((c, i) => overlaps(c, other.cycles[i]));
    }
    const bothClear = Math.min(main.visible, other.visible) >= 0.9*samples;
    // As in the native tracker, a briefly obscured far limb may corroborate
    // a bend without giving enough points to establish its exact return.
    let j = 0;
    for (const cycle of main.cycles) {
      if (other.cycles[j] && overlaps(cycle, other.cycles[j])) { j++; continue; }
      const inside = t => cycle.start <= t && t <= cycle.end;
      // A gap during a different rep does not excuse a clearly still limb.
      if (!other.missing.some(inside) || (bothClear && !other.bends.some(inside))) return false;
    }
    return j === other.cycles.length;
  }

  // Side-view cues are independent of the counter. Use only paired,
  // high-visibility measurements. Keep no landmarks in the saved review.
  function profile(left,right,squat){
    if(!left || !right || Math.min(left.score,right.score)<.8)return null;
    const span=p=>Math.hypot(p.s.x-p.h.x,p.s.y-p.h.y);
    const length=(span(left)+span(right))/2;
    if(length<16 || Math.abs(span(left)-span(right))>.18*length)return null;
    if(['s','h','a'].some(k=>Math.hypot(left[k].x-right[k].x,left[k].y-right[k].y)>.38*length))return null;
    if(squat)return {time:left.time,length,hip:(left.h.y+right.h.y)/2,
      shoulder:(left.s.y+right.s.y)/2,foot:(left.a.y+right.a.y)/2};
    const offset=({s,h,a})=>{
      const dx=a.x-s.x,dy=a.y-s.y;
      return Math.sign(dx)*(dx*(h.y-s.y)-dy*(h.x-s.x))/(dx*dx+dy*dy);
    };
    const l=offset(left),r=offset(right);
    if(Math.abs(l-r)>.03 || Math.sign(l)!==Math.sign(r))return null;
    return {time:left.time,offset:Math.abs(l)<Math.abs(r)?l:r};
  }

  function cue(samples,c,squat){
    const base=samples.get(c.bent);
    if(squat && !base)return;
    let last=null;
    for(const [time,p] of samples){
      if(time<(squat?c.bent:c.start) || time>=c.end)continue;
      let issue;
      if(p && squat){
        const up=base.hip-p.hip, rise=base.shoulder-p.shoulder;
        if(time-c.bent<=.85 && Math.abs(base.foot-p.foot)<.06*base.length &&
          Math.abs(p.length-base.length)<.12*base.length && up>.17*base.length &&
          up-rise>.14*base.length && rise<up*.55)issue='hipsFirst';
      }else if(p){
        if(p.offset>.075)issue='hipsLow';
        if(p.offset<-.075)issue='hipsHigh';
      }
      // Two consecutive, distinct observations. These are conservative
      // review triggers, not biomechanical norms or injury thresholds.
      if(issue && last?.issue===issue && time-last.time<=.21 && time-last.time>=.08)
        return {issue,at:Math.round(time*1000)};
      last=issue?{issue,time}:null;
    }
  }

  function create(kind) {
    if (kind !== 'squat' && kind !== 'pushup' && kind !== 'pulldown') throw new RangeError('不支持这个动作的自动回位识别');
    const pull=kind==='pulldown';
    const sides = [limb(null,pull), limb(null,pull)], samples=new Map();
    let last = null, count = 0, gap = false;
    function add(time, landmarks, width, height) {
      if (!Number.isFinite(time) || time < 0 || !Number.isSafeInteger(Math.round(time*1000)) ||
          (last !== null && time <= last)) {
        gap = true;
        sides.forEach(s => s.reset());
        return;
      }
      // At 8 Hz a missing scheduled frame leaves a 0.25 s jump.
      if (last !== null && time-last > 0.21) {
        gap = true;
        sides.forEach(s => s.reset());
      }
      last = time;
      count++;
      const validSize = Number.isFinite(width) && width > 0 && Number.isFinite(height) && height > 0;
      const observed = sides.map((side, i) => {
        const value = validSize ? sample(kind, time, landmarks, width, height, i) : null;
        side.add(time, value);
        return value;
      });
      if(!pull)samples.set(time,profile(observed[0],observed[1],kind==='squat'));
      if (!observed.some(Boolean)) gap = true;
      return observed.some(Boolean);
    }
    function finish(details=false) {
      // Coverage and confidence decide the preferred observation, never the
      // larger count. Conflicting bilateral evidence must not prefill a set.
      const [main, other] = sides.map(s => s.read()).sort((a,b) => b.visible-a.visible || b.score-a.score);
      const conflict = !compatible(main, other, count);
      const marks = conflict ? [] : main.cycles.map(c => Math.round(c.end*1000));
      let reason = '';
      if (conflict) reason = '左右两侧的回位对不上，请回看核对。';
      else if (!main.visible) reason = pull ? '从侧面拍清肩、肘、手腕和腰部，手臂上放时也要留在画面里。' : kind === 'squat' ? '请拍清肩、髋、膝和脚踝。' : '请从侧面拍到肩、肘、手腕和脚踝。';
      else if (gap || main.missing.length) reason = '有画面或关节缺失，请核对这段录像。';
      else if (main.uncertain) reason = '有一段屈伸不完整，请回看核对。';
      else if (!marks.length) reason = '还没看到完整的屈伸和回位。';
      const result={marks, partial:!!reason, reason};
      // Only an observed bend still open at the end can supply a jump.
      // Never substitute it for a return or mix it with saved cycles.
      if(details && !conflict && !gap && !main.missing.length && main.pending!=null){
        result.pendingBottom=Math.round(main.pending*1000);
        result.reason=pull?'片尾没看到完整上放回位，最后一次未计入。':kind==='squat'?'片尾没看到完整站起，最后一次未计入。':'片尾没看到完整撑起，最后一次未计入。';
      }
      if(details)result.cycles=conflict?[]:main.cycles.map(c=>({
        start:Math.round(c.start*1000), bottom:Math.round(c.bent*1000),
        end:Math.round(c.end*1000), angle:Math.round(c.angle),
        ...(!pull && !reason && cue(samples,c,kind==='squat'))
      }));
      return result;
    }
    // A validated display hold advances the scheduler, not the limb
    // history. It cannot supply the second observation of a dip or return.
    function hold(time){
      if(last===null || !(time>last && time-last<=.21))return false;
      last=time;
      return true;
    }
    function restartAtTop(){
      const anchors=sides.map(s=>s.extension());
      if(anchors.includes(false) || !anchors.some(Boolean))return false;
      for(const [i,anchor] of anchors.entries())sides[i]=limb(anchor,pull);
      samples.clear();count=1;gap=false;
      return true;
    }
    return {add, finish, hold, restartAtTop};
  }
  // Short-lived live analysis. Discard an interrupted cycle entirely.
  // The saved report always runs its own independent full-video analysis.
  function live(){
    let track,token,kind,start,last,returning=false;
    function reset(){track=null;last=null;returning=false;}
    function observe(options,time,points,w,h){
      returning=false;
      if(!options || !Number.isInteger(options.token) || !['pushup','squat'].includes(options.kind) ||
          !points || !Number.isFinite(time) || time<0){reset();return null;}
      if(!track || options.token!==token || options.kind!==kind || time<=last || time-last>.21 || time-start>12){
        token=options.token;kind=options.kind;track=create(kind);start=time;
      }
      last=time;
      if(!track.add(time,points,w,h)){reset();return null;}
      const result=track.finish(true);
      if(!result.cycles.length){
        // Camera scheduling only. The hint cannot create a repetition.
        returning=kind==='squat' && result.pendingBottom!=null &&
          [0,1].some(side=>sample(kind,time,points,w,h,side)?.angle>=118);
        // A long setup must not put the timeout in the middle of a rep.
        // Keep the hard 12 s limit if we cannot confirm a fresh start.
        if(time-start>=5 && track.restartAtTop())start=time;
        return null;
      }
      const cycle=result.cycles[0];
      if(result.partial || time-cycle.end/1000>.32){reset();return null;}
      if(track.restartAtTop())start=time;
      else reset();
      return {token,complete:true,issue:cycle.issue||null};
    }
    return {observe,reset,returning:()=>returning};
  }
  return {create,live};
})();
