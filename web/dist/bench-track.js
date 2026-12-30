'use strict';
// Track the visible bar in camera pixels. No elbow angles, identity or
// physical distances can be inferred from its projected height.
globalThis.BenchTrack=(()=>{
  function find(g,w,h,last){
    const step=Math.max(1,Math.round(w/240)), r=Math.max(2,Math.round(w*.006));
    const n=w*h, edge=new Uint8Array(n);
    for(let i=2*r*w;i<n-r*w;i++){
      const low=Math.min(g[i],g[i-w]);
      const d=g[i+r*w]-low, top=g[i-2*r*w]-low;
      if(d>14)edge[i]=Math.min(48,d)+Math.min(34,Math.max(0,top));
    }
    // Horizontal ridges can cross hands, plates and bench uprights.
    // Penalize unsupported gaps, so distant edges cannot form one bar.
    const lines=[];
    const x0=last?Math.max(2,last.x0-w*.035):2,x1=last?Math.min(w-2,last.x1+w*.035):w-2;
    const lo=last?last.y-h*.071:.12*h,hi=last?last.y+h*.071:.63*h;
    for(let tilt=-.21;tilt<.211;tilt+=.01){
      if(last && Math.abs(tilt-last.tilt)>.05)continue;
      for(let y=Math.ceil(lo);y<=hi;y++){
        let sum=0,xs=0,max=0,left=0,right=0;
        for(let x=Math.ceil(x0);x<x1;x+=step){
          const iy=Math.round(y+(x-w/2)*tilt);
          if(iy<1||iy>=h-1)continue;
          const i=iy*w+x;
          const value=Math.max(edge[i],edge[i-w]*.92,edge[i+w]*.92);
          if(sum<=0){xs=x;sum=0;}
          sum+=value-19;
          if(sum>max){max=sum;left=xs;right=x;}
        }
        if(right-left>=(last ? .175 : .28)*w && left<.57*w && right>.43*w)
          lines.push({y,tilt,x0:left,x1:right,score:Math.round(max*step/w*10)/10});
      }
    }
    return lines.sort((a,b)=>b.score-a.score);
  }

  // A moving camera, a second lifter crossing the fixed lane or a cut must
  // stop the review, even if a similar line is still visible afterwards.
  function changed(first,next,w,h,bar){
    let changed=0,total=0,outer=0,unstable=0,edges=0,lost=0;
    const step=Math.max(2,Math.floor(Math.min(w,h)/56));
    for(let y=step;y<h-step;y+=step)for(let x=step;x<w-step;x+=step){
      if(x<bar.x0-w*.1 || x>bar.x1+w*.1)continue;
      const outside=x<bar.x0-w*.04 || x>bar.x1+w*.04 || y<bar.y-h*.13 || y>bar.y+h*.38;
      const different=Math.abs(first[y*w+x]-next[y*w+x])>36;
      total++;if(different)changed++;
      if(outside){
        outer++;if(different)unstable++;
        const k=y*w+x,d=step*w;
        // Check fixed edges outside the expected travel corridor too.
        // A blank wall alone cannot rule out vertical camera motion.
        const contrast=first[k+d]-first[k-d];
        if(Math.abs(contrast)>30){
          edges++;
          if((next[k+d]-next[k-d])*Math.sign(contrast)<12)lost++;
        }
      }
    }
    return edges<12 || lost/edges>.28 || !outer || unstable/outer>.055 || changed/total>.17;
  }
  const uncertain='杠铃被遮挡或机位改变，已停止跟踪。';
  function create(first,w,h,time){
    if(!Number.isFinite(time) || time<0 || w<150 || h<100 || first.length!==w*h)return;
    const lines=find(first,w,h),bar=lines[0];
    if(!bar || bar.score<10 || Math.abs(bar.tilt)>.18 || bar.y<.16*h ||
        bar.x0<w*.025 || bar.x1>w*.975 || bar.x1-bar.x0>.86*w ||
        lines.some(l=>l.x1-l.x0<=.86*w && Math.abs(l.y-bar.y)>.055*h && l.score>bar.score*.86))return;
    if(changed(first,first,w,h,bar))return;
    const width=bar.x1-bar.x0;
    const yAt=x=>(bar.y+(x-w/2)*bar.tilt)/h;
    // A candidate is always shown to the user before processing.
    const guide=[bar.x0/w,yAt(bar.x0),bar.x1/w,yAt(bar.x1)];
    const depth=Math.max(h*.078,width*.095);
    const cycles=[];
    let still=0,previous=first,weak=false;
    let top=Math.round(time*1000),stable=1,last=bar,down=null,ended='',pts=null;
    const stop=reason=>({stop:ended=reason});
    function sample(g,t,stamp){
      if(ended)return {stop:ended};
      if(!(t>time && t-time<=.21) || (stamp && (!Number.isFinite(stamp.pts) ||
         stamp.pts<0 || stamp.pts>t+.013 || t-stamp.pts>.18 ||
         (pts!=null && (stamp.pts<=pts || stamp.pts-pts>.21)))))
        return stop('录像时间不连续，已停止计次。');
      time=t;pts=stamp?.pts;
      if(g.length!==w*h || changed(first,g,w,h,bar))return stop(uncertain);
      // Some decoders present the last frame repeatedly across a gap.
      let fresh=false;
      for(let i=0;i<g.length;i+=17)if(g[i]!==previous[i]){fresh=true;break;}
      previous=g;still=fresh?0:still+1;
      if(still>=3)return stop('画面停顿，已停止计次。');
      const lines=find(g,w,h,last);
      const hit=lines[0];
      if(!hit || hit.score<3 || (hit.score<5 && hit.x1-hit.x0<.48*width) || Math.abs(hit.tilt-bar.tilt)>.11 ||
          hit.x0>bar.x0+.38*width || hit.x1<bar.x1-.38*width ||
          hit.x1-hit.x0<.42*width || hit.y<bar.y-.06*h ||
          lines.some(l=>Math.abs(l.y-hit.y)>.043*h && l.score>hit.score*.9))return stop(uncertain);
      const now=Math.round(t*1000),dy=hit.y-bar.y;
      last={...bar,y:hit.y,tilt:hit.tilt};
      // A single low-contrast shaft between two clearer pictures may
      // keep the search window moving. Never use it to establish a low
      // point, a top or the second sample supporting a repetition.
      if(hit.score<5){
        if(weak || dy<=depth*.30)return stop(uncertain);
        weak=true;return {ok:true};
      }
      weak=false;
      if(dy<=depth*.30){
        if(down){
          if(down.samples<2 || down.max<depth || now-top<500 ||
             down.bottom-top<200 || now-down.bottom<200 || stable<2 ||
             hit.x1-hit.x0<.7*width)return stop('没看清完整的下放和推起，请回看这一段。');
          cycles.push({start:top,bottom:down.bottom,end:now,source:'bar'});
          down=null;stable=0;
        }
        stable++;
        top=now;
      }else{
        if(!down)down={max:0,samples:0};
        if(dy>down.max){down.max=dy;down.bottom=now;}
        if(dy>=depth*.8)down.samples++;
      }
      return {ok:true};
    }
    function finish(){
      const pending=weak || !!down || stable<2,partial=!!ended || pending || !cycles.length;
      const reason=ended || (pending?'片尾未确认推起回位。':!cycles.length?'没有找到完整的杠铃往返。':'');
      return {cycles,marks:cycles.map(c=>c.end),partial,reason};
    }
    return {guide,sample,finish};
  }
  function session(){
    let canvas,context,tracker,selected=false;
    function gray(image){
      const w=image.width,h=image.height;
      if(!canvas){
        canvas=new OffscreenCanvas(w,h);
        context=canvas.getContext('2d',{alpha:false,willReadFrequently:true});
      }
      if(w!==canvas.width || h!==canvas.height)throw Error('录像尺寸改变');
      context.drawImage(image,0,0);
      const {data}=context.getImageData(0,0,w,h);
      const out=new Uint8Array(w*h);
      for(let j=0,i=0;j<out.length;j++,i+=4)out[j]=(77*data[i]+150*data[i+1]+29*data[i+2]+128)>>8;
      return out;
    }
    return ({type,image,time,index,stamp})=>{
      if(type==='preview' && !selected){
        tracker=create(gray(image),image.width,image.height,time);
        return {options:tracker?[{guide:tracker.guide,selectable:true}]:[]};
      }
      if(type==='select' && tracker && !selected && index===0){
        selected=true;return {ok:true};
      }
      if(type==='sample' && selected)return tracker.sample(gray(image),time,stamp);
      if(type==='finish' && selected)return tracker.finish();
      throw Error('请先确认杠铃');
    };
  }
  return {create,session};
})();
