// Synthetic cues, test APK only. The source athlete was not evaluated.
(async()=>{
  const id='focus-test', name='杠铃背蹲', entries=[];
  for(let i=1;i<=4;i++){
    const videoClipID=await FitnessClips.save(movie,id,name,'mp4',true);
    const cycles=[{start:900,bottom:2050,end:3200,angle:80},{start:3990,bottom:5100,end:6500,angle:81}];
    if(i===1)Object.assign(cycles[0],{issue:'hipsFirst',at:2500});
    if(i===3)Object.assign(cycles[1],{issue:'hipsFirst',at:5500});
    entries.push({name,unit:'次',amount:2,sets:1,kg:25,videoClipID,
      returnMarksMs:[3200,6500],reviewRangeMs:null,motionReview:{movement:name,range:null,cycles,from:0}});
    await new Promise(resolve=>setTimeout(resolve,10));
  }
  const log={id,date:todayKey,finishedAt:Date.now(),name:'杠铃背蹲练习',entries,exercise:name,
    capturedClips:4,sets:4,total:8,seconds:0,minutes:0};
  if(!persist({...data,logs:[log,...data.logs]}))throw Error('Cannot save test fixture');
  FitnessWorkout.showResult(data.logs[0]);
})().catch(error=>window.testError=error.message);
