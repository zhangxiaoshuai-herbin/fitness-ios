'use strict';

// Templates for healthy adults with access to dumbbells. Days repeat weekly.
const WeekPlanner = (() => {
  const presets=[[],[2],[0,3],[0,2,4],[0,1,3,4],[0,1,3,4,5],[0,1,2,3,4,5],[0,1,2,3,4,5,6]];
  let proposed=null;
  const gap=(a,b)=>Math.min(Math.abs(a-b),7-Math.abs(a-b));
  function spacedDays(days,limit) {
    let best=[],bestSpacing=-1;
    for(let mask=1;mask<(1<<days.length);mask++){
      const group=days.filter((_,i)=>mask & (1<<i));
      if(group.length>limit) continue;
      const distances=group.flatMap((a,i)=>group.slice(i+1).map(b=>gap(a,b)));
      if(distances.some(d=>d<2)) continue;
      const spacing=distances.length?Math.min(...distances):0;
      if(group.length>best.length || (group.length===best.length && spacing>bestSpacing)){
        best=group;bestSpacing=spacing;
      }
    }
    return best;
  }
  function generate(days,experienced) {
    const types=Array(7).fill('休息');
    days.forEach(i=>types[i]='轻松活动');
    const full=spacedDays(days,experienced?3:2);
    full.forEach(i=>types[i]='全身力量');
    // Alternate upper/lower for four strength days if each half has a rest day
    // between exposures, including the Sunday-to-Monday boundary.
    if(experienced && days.length>=4) {
      const pairs=days.flatMap((a,i)=>days.slice(i+1).filter(b=>gap(a,b)>=2).map(b=>[a,b]));
      const splits=pairs.flatMap(upper=>pairs.filter(lower=>lower.every(d=>!upper.includes(d))).map(lower=>({upper,lower})));
      splits.sort((a,b)=>(gap(...b.upper)+gap(...b.lower))-(gap(...a.upper)+gap(...a.lower)));
      if(splits.length){
        days.forEach(i=>types[i]='轻松活动');
        splits[0].upper.forEach(i=>types[i]='上肢训练');
        splits[0].lower.forEach(i=>types[i]='下肢训练');
      }
    }
    if(days.length===2 && full.length===1) {
      types[days[0]]='上肢训练';types[days[1]]='下肢训练';
    }
    const groups={'全身力量':['徒手深蹲','俯卧撑','哑铃划船','臀桥','平板支撑'],'上肢训练':['俯卧撑','哑铃划船'],'下肢训练':['徒手深蹲','臀桥','平板支撑'],'轻松活动':['轻松步行'],'休息':[]};
    return types.map(title=>({title,entries:groups[title].map(name=>({
      name,sets:name==='轻松步行'?1:experienced?3:2,amount:name==='轻松步行'?15:name==='平板支撑'?20:name==='哑铃划船'?10:8
    }))}));
  }
  function details(index) {
    const key=dayKey(dateAt(index));
    const item=Object.hasOwn(data.overrides,key)?data.dateDetails?.[key]:data.weekDetails?.[index];
    return data.mode==='fixed' && item?.title===actualPlan(index)?item:null;
  }
  function dose(entry) {return entry.name==='轻松步行' && Number(entry.sets)===1?entry.amount+' 分钟':entry.sets+' 组 × '+entry.amount+' '+FitnessWorkout.unit(entry.name);}
  function list(entries) {return entries.map(e=>'<div class="dose-row"><span>'+escape(e.name)+'</span><small>'+dose(e)+'</small></div>').join('');}
  function show(revise=false) {
    const saved=revise?proposed:data.plannerPrefs;
    const count=saved?.days?.length||3;
    const checks=weekdays.map((w,i)=>'<label><input type="checkbox" name="weekday" value="'+i+'" '+((saved?.days||presets[count]).includes(i)?'checked':'')+'>周'+w+'</label>').join('');
    openDialog('生成训练计划',form('suggest','<p class="muted">适合健康成人的基础力量计划，使用自重和哑铃。每周活动天数含轻松活动日。</p><label>每周几练<select name="frequency">'+presets.slice(1).map((_,i)=>'<option value="'+(i+1)+'" '+(i+1===count?'selected':'')+'>'+(i+1)+' 天</option>').join('')+'</select></label><fieldset><legend>可训练的星期</legend><div class="planner-days">'+checks+'</div></fieldset><label>训练经验'+select('level',['刚开始或恢复训练','已有规律训练习惯'],saved?.experienced?'已有规律训练习惯':'刚开始或恢复训练')+'</label><p role="status" class="muted" id="day-count"></p>','预览一周安排'));
    const f=dialog.querySelector('form');
    const refresh=()=>{
      const n=f.querySelectorAll('[name=weekday]:checked').length;
      f.querySelector('#day-count').textContent='已选 '+n+' / '+f.elements.frequency.value+' 天';
      f.querySelector('[type=submit]').disabled=n!==Number(f.elements.frequency.value);
    };
    f.onchange=e=>{
      if(e.target.name==='frequency') for(const box of f.querySelectorAll('[name=weekday]')) box.checked=presets[Number(e.target.value)].includes(Number(box.value));
      refresh();
    };
    refresh();
    f.onsubmit=e=>{
      e.preventDefault();e.stopPropagation();
      const days=Array.from(f.querySelectorAll('[name=weekday]:checked'),el=>Number(el.value));
      if(days.length!==Number(f.elements.frequency.value))return;
      const experienced=f.elements.level.selectedIndex===1;
      proposed={days,experienced,week:generate(days,experienced)};
      preview();
    };
  }
  function preview(){
    const {week}=proposed;
    const strength=week.filter(d=>!['休息','轻松活动'].includes(d.title)).length;
    const summary=week.map((d,i)=>'<div class="suggest-day"><b>周'+weekdays[i]+' · '+d.title+'</b>'+list(d.entries)+'</div>').join('');
    openDialog('预览一周安排','<div class="vspace"><p>'+strength+' 天力量 · '+(proposed.days.length-strength)+' 天轻松活动</p><p class="muted">选最后几次需要用力、动作仍稳定的难度，组间休息约 2 分钟，再按恢复情况调整。划船次数按每侧计算。连续训练时分开肌群或穿插步行；只有一天可练时先从全身开始。</p>'+summary+'<small>参考 ACSM 对健康成年人的抗阻训练建议。具体排期和组数为本应用的起始模板。<a href="https://pubmed.ncbi.nlm.nih.gov/41843416/" target="_blank" rel="noopener">查看依据</a></small><p class="muted">采用后将替换当前每周安排及临时顺延。</p><div class="actions">'+button('采用此计划','adopt-week','primary')+button('调整条件','revise-week','quiet')+'</div></div>');
    dialog.scrollTop=0;
  }
  function adopt(){
    if(!proposed)return;
    const {week,days,experienced}=proposed;
    if(persist({...data,mode:'fixed',plan:week.map(d=>d.title),weekDetails:week,dateDetails:{},overrides:{},plannerPrefs:{days,experienced}})){
      proposed=null;dialog.close();render();alertText('已采用，可在每天的安排中修改动作。');
    }
  }
  function editDay(index){
    const title=actualPlan(index);
    let entries=(details(index)?.entries||[]).map(e=>({...e}));
    if(!entries.length)entries.push({name:'徒手深蹲',sets:2,amount:8});
    function draw(){
      const options=FitnessWorkout.names();
      const rows=entries.map((e,i)=>'<fieldset><legend>动作 '+(i+1)+'</legend><label>动作'+select('exercise'+i,options,e.name)+'</label><div class="two"><label>组数<input name="sets'+i+'" required type="number" min="1" max="99" value="'+e.sets+'"></label><label>每组（'+FitnessWorkout.unit(e.name)+'）<input name="amount'+i+'" required type="number" min="1" max="'+FitnessWorkout.maxAmount(e.name)+'" value="'+e.amount+'"></label></div>'+(entries.length>1?button('移除','remove-dose','quiet compact','data-index="'+i+'"'):'')+'</fieldset>').join('');
      openDialog('周'+weekdays[index]+' · '+escape(title),form('dose',rows+button('添加动作','add-dose','quiet'),'保存动作安排'));
      const f=dialog.querySelector('form');
      const sync=()=>entries.forEach((e,i)=>{e.sets=f.elements['sets'+i].value;e.amount=f.elements['amount'+i].value;});
      f.onchange=event=>{
        if(!event.target.name.startsWith('exercise'))return;
        sync();const i=Number(event.target.name.slice(8)),name=event.target.value;
        if(FitnessWorkout.unit(entries[i].name)!==FitnessWorkout.unit(name))entries[i].amount=name==='轻松步行'?15:name==='平板支撑'?20:8;
        entries[i].name=name;draw();
      };
      f.onclick=event=>{
        const b=event.target.closest('[data-action]');if(!b)return;
        sync();
        if(b.dataset.action==='add-dose'){
          openMovementLibrary(name=>{
            const unit=FitnessWorkout.unit(name);
            entries.push({name,sets:1,amount:unit==='分钟'?15:unit==='秒'?20:8});
            draw();
          },draw);
          return;
        }
        else if(b.dataset.action==='remove-dose')entries.splice(Number(b.dataset.index),1);
        else return;
        draw();
      };
      f.onsubmit=event=>{
        event.preventDefault();event.stopPropagation();sync();
        const value={title,entries:entries.map(e=>({...e,sets:Number(e.sets),amount:Number(e.amount)}))};
        const key=dayKey(dateAt(index));
        const changes=Object.hasOwn(data.overrides,key)?{dateDetails:{...data.dateDetails,[key]:value}}:{weekDetails:{...data.weekDetails,[index]:value}};
        if(persist({...data,...changes})){dialog.close();render();alertText('动作安排已保存');}
      };
    }
    draw();
  }
  return {show,preview,adopt,generate,details,editDay,list};
})();
