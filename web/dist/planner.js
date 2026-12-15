'use strict';

// Starting templates for healthy adults. Availability and spacing repeat weekly.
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
  const goals=['保持健康','增肌增力','体重管理'];
  const levels=['刚开始','有训练经验','长期训练'];
  const gear=['徒手','哑铃','健身房'];
  const automatic='按经验安排', fullBody='每周三次全身', ppl='推拉腿分化';
  function styles(days,experienced,equipment) {
    const result=[automatic];
    if(spacedDays(days,3).length===3)result.push(fullBody);
    if(days.length>=5 && experienced && equipment!=='徒手')result.push(ppl);
    return result;
  }
  function generate(days,experienced,prefs={}) {
    const {equipment='徒手',goal=goals[0],minutes=30}=prefs;
    const split=styles(days,experienced,equipment).includes(prefs.split)?prefs.split:automatic;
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
    if(split!==automatic){
      days.forEach(i=>types[i]='轻松活动');
      if(split===fullBody)spacedDays(days,3).forEach(i=>types[i]='全身力量');
      else {
        const order=days.length===5?['上肢训练','下肢训练','推训练','拉训练','腿部训练']:
          ['推训练','拉训练','腿部训练','推训练','拉训练','腿部训练'];
        days.filter(i=>days.length!==7||i!==3).forEach((i,pos)=>types[i]=order[pos]);
      }
    }
    const gym=equipment==='健身房', seen=new Set();
    const walk=amount=>({name:'轻松步行',sets:1,amount});
    return types.map(title=>{
      if(title==='休息')return {title,entries:[]};
      if(title==='轻松活动')return {title,entries:[walk(Math.min(15,minutes))]};
      const second=seen.has(title)||(split===ppl && days.length===5 && ['推训练','拉训练','腿部训练'].includes(title));
      if(seen.has(title))seen.delete(title);else seen.add(title);
      const [squat,press,row,hinge,shoulder,extra]=gym?
        [second?'哈克深蹲':'腿举',second?(experienced?'杠铃卧推':'哑铃地板卧推'):'器械推胸',
          second?'坐姿绳索划船':'高位下拉',second?'哑铃罗马尼亚硬拉':'坐姿腿弯举','坐姿哑铃推举','器械侧平举']:
        equipment==='哑铃'?
        [second?'反向箭步蹲':'哑铃杯式深蹲',second?'斜面俯卧撑':'哑铃地板卧推',
          second?'哑铃划船':'单臂哑铃划船','哑铃罗马尼亚硬拉','站姿哑铃推举','哑铃侧平举']:
        [second?'原地分腿蹲':'徒手深蹲',experienced?(second?'节奏俯卧撑':'俯卧撑'):(second?'跪姿俯卧撑':'斜面俯卧撑'),
          second?'俯卧W提拉':'俯卧Y提拉','臀桥','上举练习','肩胛俯卧撑'];
      const lower=[squat,hinge,'站姿提踵',hinge==='臀桥'?'侧卧抬腿':'臀桥'];
      const groups={
        '全身力量':[second?hinge:squat,press,row,second?squat:hinge],
        '上肢训练':[press,row,shoulder,extra], '下肢训练':lower, '腿部训练':lower,
        '推训练':[press,shoulder,extra,gym?'绳索下压':'哑铃过顶臂屈伸'],
        '拉训练':[row,gym?(second?'高位下拉':'器械划船'):'俯身反向飞鸟',
          gym?'绳索弯举':'哑铃交替弯举',gym?'直臂下压':'锤式弯举']
      };
      const short=minutes<=20;
      const entries=groups[title].slice(0,short?3:4).map((name,index)=>({
        name,sets:short||!experienced?2:3,amount:experienced&&goal==='增肌增力'&&index===0?6:8
      }));
      if(goal==='体重管理' && minutes>=40)entries.push(walk(Math.min(15,minutes-30)));
      return {title,entries};
    });
  }
  function details(index) {
    const key=dayKey(dateAt(index));
    const item=Object.hasOwn(data.overrides,key)?data.dateDetails?.[key]:data.weekDetails?.[index];
    return data.mode==='fixed' && item?.title===actualPlan(index)?item:null;
  }
  function dose(entry) {return entry.name==='轻松步行' && Number(entry.sets)===1?entry.amount+' 分钟':entry.sets+' 组 × '+entry.amount+' '+FitnessWorkout.unit(entry.name);}
  function list(entries) {return entries.map(e=>'<div class="dose-row"><span>'+escape(e.name)+'</span><small>'+dose(e)+'</small></div>').join('');}
  function summary(week){
    const strength=week.filter(d=>d.entries.some(e=>FitnessWorkout.unit(e.name)==='次')).length;
    const easy=week.filter(d=>d.entries.length && d.entries.every(e=>e.name==='轻松步行')).length;
    const rest=week.filter(d=>!d.entries.length).length;
    const other=7-strength-easy-rest;
    return ['力量 '+strength+' 天',easy?'轻松活动 '+easy+' 天':'',other?'其他 '+other+' 天':'','休息 '+rest+' 天'].filter(Boolean).join(' · ');
  }
  const scheduleKey=state=>JSON.stringify([state.mode,state.plan,state.weekDetails,state.dateDetails,state.overrides,state.bodyProfile,state.dietPrefs?.carbDays]);
  function show(revise=false) {
    const saved=(revise?proposed:data.plannerPrefs)||{};
    const previous=revise?saved.base:scheduleKey(data);
    const days=saved.days?.length?saved.days:presets[3];
    const checks=weekdays.map((w,i)=>'<label><input type="checkbox" name="weekday" value="'+i+'" '+
      (days.includes(i)?'checked':'')+' aria-label="周'+w+'"><span>'+w+'</span></label>').join('');
    const times=Array.from({length:16},(_,i)=>15+5*i+' 分钟');
    const pair=(a,b)=>'<div class="plan-pair">'+a+b+'</div>';
    openDialog('生成训练计划',form('suggest',
      pair('<label>每周可练<select name="frequency">'+presets.slice(1).map((_,i)=>'<option value="'+(i+1)+'" '+
        (i+1===days.length?'selected':'')+'>'+(i+1)+' 天</option>').join('')+'</select></label>',
        '<label>单次时间'+select('minutes',times,(saved.minutes||30)+' 分钟')+'</label>')+
      '<fieldset class="week-choice"><legend>选择可练的星期</legend><div class="planner-days">'+checks+'</div></fieldset>'+
      pair('<label>训练经验'+select('level',levels,saved.level||(saved.experienced?levels[1]:levels[0]))+'</label>',
        '<label>可用器械'+select('equipment',gear,saved.equipment||gear[0])+'</label>')+
      pair('<label>训练目标'+select('goal',goals,saved.goal||goals[0])+'</label>',
        '<label>训练分化<select name="split"></select></label>')+
      '<div class="plan-summary" role="status"><strong id="day-count"></strong><small id="plan-hint"></small></div>'+
      profileFields(revise?saved.bodyProfile:data.bodyProfile,revise?saved.carbDays:data.dietPrefs?.carbDays)+
      (revise?'<small>更改训练条件会重新排课，替换预览中手动调整的动作。</small>':''),
      '预览一周安排'));
    const f=dialog.querySelector('form'),fields=f.elements;
    const read=()=>({
      days:Array.from(f.querySelectorAll('[name=weekday]:checked'),el=>Number(el.value)),
      level:fields.level.value,experienced:fields.level.selectedIndex>0,minutes:parseInt(fields.minutes.value,10),
      goal:fields.goal.value,equipment:fields.equipment.value,split:fields.split.value
    });
    const refresh=()=>{
      const prefs=read();
      const options=styles(prefs.days,prefs.experienced,prefs.equipment);
      const choice=prefs.split||saved.split;
      fields.split.replaceChildren(...options.map(name=>new Option(name,name)));
      fields.split.value=options.includes(choice)?choice:automatic;
      fields.split.disabled=options.length===1;
      fields.frequency.value=String(prefs.days.length);
      prefs.split=fields.split.value;
      f.querySelector('#day-count').textContent=prefs.days.length?summary(generate(prefs.days,prefs.experienced,prefs)):'至少选一天';
      f.querySelector('#plan-hint').textContent=prefs.split===ppl?
        (prefs.days.length===5?'上肢、下肢各一天，另三天分别练推、拉、腿。':'推、拉、腿各两次。'):
        prefs.days.length>=5?'有训练经验且使用哑铃或健身房器械，可选推拉腿分化。':'轻松活动也占用可练日，可点星期调整。';
      f.querySelector('[type=submit]').disabled=!prefs.days.length;
    };
    f.onchange=e=>{
      if(e.target.name==='frequency')for(const box of f.querySelectorAll('[name=weekday]')){
        box.checked=presets[Number(e.target.value)].includes(Number(box.value));
      }
      refresh();
    };
    refresh();dialog.scrollTop=0;
    f.onsubmit=e=>{
      e.preventDefault();e.stopPropagation();
      const prefs=read();
      if(!prefs.days.length)return;
      const same=revise && proposed && Object.keys(prefs).every(k=>JSON.stringify(prefs[k])===JSON.stringify(proposed[k]));
      proposed={...prefs,...readProfile(new FormData(f)),week:same?proposed.week:generate(prefs.days,prefs.experienced,prefs),base:previous};
      preview();
    };
  }
  function preview(){
    const {week,equipment,minutes,goal}=proposed;
    const rows=week.map((d,i)=>{
      const high=proposed.carbDays.includes(i)?'<small class="carb-note">高碳日</small>':'';
      const edit=d.entries.length?'<button type="button" class="button compact quiet" data-preview-edit="'+i+'" aria-label="编辑周'+weekdays[i]+'动作">编辑</button>':'';
      return '<div class="suggest-day"><div class="panel-head"><b>周'+weekdays[i]+' · '+escape(d.title)+'</b>'+high+edit+'</div>'+list(d.entries)+'</div>';
    }).join('');
    openDialog('预览一周安排','<div class="vspace plan-preview"><div class="plan-summary"><strong>'+summary(week)+'</strong>'+
      '<small>'+escape(equipment)+' · '+escape(goal)+' · 每次可用 '+minutes+' 分钟</small></div>'+rows+
      '<small>适合健康成人的起始模板。按实际恢复情况调整难度和组数。<a href="https://acsm.org/resistance-training-guidelines-update-2026/" target="_blank" rel="noopener">参考 ACSM 抗阻训练建议</a></small>'+
      '<p class="muted">采用后替换每周安排及临时顺延，保留训练记录。</p>'+
      '<div class="actions">'+button('采用此计划','adopt-week','primary')+button('调整条件','revise-week','quiet')+'</div></div>');
    for(const b of dialog.querySelectorAll('[data-preview-edit]'))b.onclick=()=>editDay(Number(b.dataset.previewEdit),true);
    dialog.scrollTop=0;
  }
  function adopt(){
    if(!proposed)return;
    const {week,base,bodyProfile,carbDays,...plannerPrefs}=proposed;
    let latest;
    try {latest={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};}
    catch {alertText('无法读取本机计划，请稍后再试。');return;}
    if(scheduleKey(latest)!==base){
      data=latest;proposed=null;dialog.close();render();alertText('其他页面已修改计划，请重新预览。');return;
    }
    if(persist({...withProfile(latest,{bodyProfile,carbDays}),mode:'fixed',plan:week.map(d=>d.title),weekDetails:week,dateDetails:{},overrides:{},plannerPrefs})){
      proposed=null;dialog.close();render();alertText('已采用，可在每天的安排中修改动作。');
    }
  }
  function editDay(index,inPreview=false){
    const title=inPreview?proposed.week[index].title:actualPlan(index);
    const previous=scheduleKey(data);
    let entries=(inPreview?proposed.week[index].entries:details(index)?.entries||[]).map(e=>({...e}));
    if(!entries.length)entries.push({name:'徒手深蹲',sets:2,amount:8});
    function draw(){
      const position=dialog.querySelector('form[data-form=dose]')?dialog.scrollTop:0;
      const options=FitnessWorkout.names();
      const rows=entries.map((e,i)=>'<fieldset><legend>动作 '+(i+1)+'</legend><label>动作'+select('exercise'+i,options,e.name)+'</label><div class="two"><label>组数<input name="sets'+i+'" required type="number" min="1" max="99" value="'+e.sets+'"></label><label>每组（'+FitnessWorkout.unit(e.name)+'）<input name="amount'+i+'" required type="number" min="1" max="'+FitnessWorkout.maxAmount(e.name)+'" value="'+e.amount+'"></label></div>'+(entries.length>1?button('移除','remove-dose','quiet compact','data-index="'+i+'"'):'')+'</fieldset>').join('');
      openDialog('周'+weekdays[index]+' · '+escape(title),form('dose',rows+button('添加动作','add-dose','quiet'),'保存动作安排'));
      const f=dialog.querySelector('form');
      dialog.scrollTop=position;
      if(inPreview){
        const back=dialog.querySelector('[data-action=close]');
        back.textContent='返回预览';back.removeAttribute('data-action');back.onclick=()=>preview();
      }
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
        if(inPreview){proposed.week[index]=value;preview();return;}
        if(scheduleKey(data)!==previous){
          dialog.close();render();alertText('计划已在其他页面更新，请重新选择训练日。');return;
        }
        const key=dayKey(dateAt(index));
        const changes=Object.hasOwn(data.overrides,key)?{dateDetails:{...data.dateDetails,[key]:value}}:{weekDetails:{...data.weekDetails,[index]:value}};
        if(persist({...data,...changes})){dialog.close();render();alertText('动作安排已保存');}
      };
    }
    draw();
  }
  return {show,preview,adopt,generate,details,editDay,list};
})();
