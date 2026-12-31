// Test-only camera. The rack is drawn independently of the guide SVG.
// The triangular markers are not part of the video, only the actual rack.
(() => {
  const canvas=document.createElement('canvas');
  canvas.width=800;canvas.height=600;
  const g=canvas.getContext('2d');
  g.scale(2,2);
  function rect(x,y,w,h,fill){g.fillStyle=fill;g.fillRect(x,y,w,h);}
  let frame=0;
  window.rackState=()=>{
    const el=id=>document.getElementById(id),video=el('live');
    return [frame,video.currentTime,video.readyState,video.paused,video.getVideoPlaybackQuality?.().totalVideoFrames,
      document.querySelectorAll('.ref-marker.marked').length,el('camera-status').textContent,
      document.querySelector('.machine-outline .miss')?.dataset.rail,el('capture-progress').value,el('camera-record').disabled];
  };
  // Only the generated camera's status, media clock and frame counts.
  // A final "ready" snapshot cannot tell reuse from a second alignment.
  window.cameraSteps=[];
  let prior='';
  const display=document.getElementById('camera-viewport');
  if(display)new MutationObserver(()=>{
    const video=document.getElementById('live');
    if(!video)return;
    const state=rackState();
    const status=[state[6],state[9],display.dataset.guide,display.dataset.reverse].join('|');
    if(status===prior)return;
    prior=status;
    const q=video.getVideoPlaybackQuality?.();
    cameraSteps.push([Math.round(performance.now()),Math.round(1000*state[1]),
      frame,q?.totalVideoFrames,q?.droppedVideoFrames,status]);
    if(cameraSteps.length>16)cameraSteps.shift();
  }).observe(display,{attributes:true});
  function paint(){
    const wall=g.createLinearGradient(0,0,380,210);
    wall.addColorStop(0,'#454843');wall.addColorStop(.42,'#77796f');wall.addColorStop(1,'#393f3e');
    if(window.towerSide){
      // Draw the machine in the camera stream. The label stays readable on
      // both sides so a flipped preview cannot masquerade as a flipped guide.
      rect(0,0,400,300,wall);
      rect(0,244,400,56,'#363838');
      g.fillStyle='#e6e6da';g.font='bold 14px sans-serif';g.fillText('PULL  04',164,38);
      g.save();
      if(window.towerSide==='right'){g.translate(400,0);g.scale(-1,1);}
      rect(86,54,189,10,'#151c1c');rect(86,54,189,2,'#fffeec');
      rect(86,54,10,191,'#222927');rect(86,54,2,191,'#fffeec');
      rect(136,66,10,179,'#222927');rect(136,66,2,179,'#fffeec');
      rect(102,140,28,99,'#1b2122');
      for(let i=146;i<237;i+=9)rect(102,i,28,1,'#787e76');
      rect(76,245,204,6,'#0b1312');
      rect(247,194,11,51,'#151919');
      rect(222,184,65,10,'#171c1b');rect(222,184,65,2,'#f0f2ed');
      rect(197,172,10,73,'#1a2223');rect(178,163,43,12,'#171c1b');
      rect(261,64,2,40,'#1a2223');rect(242,104,40,4,'#1a2223');
      g.restore();
      rect(12+(frame++%24)*4,273,12,10,'#fdf7d7');
      return;
    }
    rect(0,0,400,300,wall);
    rect(0,217,400,83,'#2b302e');rect(0,213,400,5,'#151919');
    for(let y=225;y<=300;y+=18)rect(0,y,400,1,'#434843');
    for(let x=18;x<400;x+=67)rect(x,0,1,213,'#ffffff10');
    rect(50,14,123,4,'#fdf7d7');rect(226,14,123,4,'#fdf7d7');
    g.fillStyle='#cfcdc1';g.font='bold 62px sans-serif';g.fillText('03',155,148);
    g.font='bold 10px sans-serif';g.fillText('S Q U A T   R A C K',149,166);
    rect(48,249,292,8,'#101312');rect(48,249,292,2,'#838982');
    rect(88,63,216,9,'#141b1b');rect(89,64,214,2,'#abb4af');
    for(const x of [88,295]){
      rect(x,63,9,186,'#131a18');rect(x+1,63,1,186,'#b5b8ae');
      for(let y=78;y<248;y+=9)rect(x+4,y,2,2,'#969a8f');
      rect(x-5,242,19,7,'#141716');rect(x-4,243,17,1,'#949e94');
    }
    for(const y of [192,198])rect(96,y,199,3,'#2c322c');
    if(window.rackMode==='covered'){
      rect(267,103,69,111,'#3b322c');rect(269,106,65,105,'#be8958');
      rect(269,135,65,3,'#4c4739');rect(269,182,65,3,'#4c4739');
    }
    // Move a marker outside every sampled rail. A 1px change in the
    // bottom corner disappears after chroma subsampling on some WebViews.
    rect(12+(frame++%24)*4,273,12,10,'#fdf7d7');
  }
  window.rackMode='covered';
  navigator.mediaDevices.getUserMedia=async()=>{
    paint();
    const timer=setInterval(paint,65),stream=canvas.captureStream(15);
    const track=stream.getVideoTracks()[0],stop=track.stop.bind(track);
    track.stop=()=>{clearInterval(timer);stop();};
    return stream;
  };
})();
