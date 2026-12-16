'use strict';

const MealDiary = (() => {
  const prefix='fitness-eaten-meal-v1/';
  let pickedDay='';
  function today(d=new Date()){
    return [d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
  }
  const day=()=>pickedDay || today();
  const key=(date,slot)=>prefix+date+'/'+slot;
  const isToday=()=>day()===today();
  function entry(slot,at=new Date()){
    try{return localStorage.getItem(key(typeof at==='string'?at:today(at),slot));}
    catch{return null;}
  }
  function recentlyEaten(slot,at=new Date()){
    const recent=new Map();
    for(let ago=1;ago<=3;ago++){
      const d=new Date(at.getFullYear(),at.getMonth(),at.getDate()-ago);
      const name=entry(slot,d)?.trim();
      if(name && !recent.has(name))recent.set(name,4-ago);
    }
    return recent;
  }
  function remaining(at=new Date()){
    const current=mealAtThisHour(at);
    return mealNames.map((_,index)=>index).filter(index=>index>=current && !entry(index,at));
  }
  function selectToday(){pickedDay='';}
  function calendar(highCarbDay){
    const count=mealNames.filter((_,slot)=>entry(slot,day())).length;
    return '<div class="diary-calendar"><input type="date" aria-label="用餐记录日期" value="'+day()+'" max="'+today()+'" data-diary-date>'+
      '<small>'+(highCarbDay?'高碳日 · ':'')+'已记 '+count+' / 3 餐</small></div>';
  }
  function action(slot){
    return ' data-diary-slot="'+slot+'" data-diary-day="'+day()+'"';
  }
  function section(selected){
    try {
      const rows=mealNames.map((meal,slot)=>{
        if(slot===selected)return '';
        const value=localStorage.getItem(key(day(),slot));
        return '<button type="button" class="training-item"'+action(slot)+'><span class="shortcut-copy">'+
          (value || isToday()?'<small>'+meal+'</small>':'')+'<strong>'+escape(value || (isToday()?'记录实际用餐':'补记'+meal))+'</strong></span></button>';
      }).join('');
      return '<section class="panel section-gap" data-diary><h2>另外两餐</h2><div data-diary-rows>'+rows+'</div></section>';
    }catch{return '<p role="status">浏览器暂时无法读取本机用餐记录。</p>';}
  }
  function refresh(){
    if(page()==='meals' || page()==='today')render();
  }
  function editor(slot,date=day()){
    const storageKey=key(date,slot);
    let saved;
    try {saved=localStorage.getItem(storageKey);}
    catch {alertText('无法读取用餐记录，请检查浏览器存储。');return;}
    const initial=saved===null && date===today()?currentFood(slot)?.name:'';
    const useSuggestion=initial?'<button type="button" class="button quiet" data-fill-meal>填入推荐餐名 · '+escape(initial)+'</button>':'';
    openDialog('记录'+mealNames[slot],'<form class="form" data-diary-editor><small>'+escape(date)+'</small>'+
      '<label>实际吃了什么<textarea required rows="3" maxlength="120" name="dish">'+escape(saved??'')+'</textarea></label>'+useSuggestion+
      '<p role="status" hidden></p><button type="submit" class="button primary">保存用餐记录</button>'+
      (saved!==null?'<button type="button" class="button quiet" data-diary-remove>删除这餐记录</button>':'')+'</form>');
    const form=dialog.querySelector('[data-diary-editor]');
    const fill=form.querySelector('[data-fill-meal]');
    const input=form.elements.dish;
    function updateButton(){
      form.querySelector('[type=submit]').disabled=!input.value.trim();
      if(fill)fill.hidden=!!input.value;
    }
    input.oninput=updateButton;
    if(fill)fill.onclick=()=>{input.value=initial;updateButton();};
    updateButton();
    let notice=form.querySelector('[role=status]');
    function message(text){notice.hidden=false;notice.textContent=text;}
    async function write(value){
      const commit=()=>{
        if(localStorage.getItem(storageKey)!==saved){
          message('这餐已在其他页面修改，请重新打开后核对。');
          return;
        }
        if(saved===null && date===today() && initial && value===initial &&
           (!readMealState() || currentFood(slot)?.name!==initial)){
          message('这餐的推荐已变化。请重新打开核对，或填写实际吃的内容。');
          return;
        }
        if(value===null)localStorage.removeItem(storageKey);
        else localStorage.setItem(storageKey,value);
        if(notice.isConnected && dialog.open)dialog.close();
        if(date===day() && page()==='meals'){
          selectedMeal=slot;
          mealPicked=true;
          $('#main').scrollTop=0;
        }
        refresh();alertText(value===null?'已删除这餐记录':'已保存用餐记录');
      };
      try{
        if(navigator.locks)await navigator.locks.request(storageKey,commit);
        else commit();
      }catch{message('本机保存失败，请检查浏览器存储后重试。');}
    }
    form.onsubmit=event=>{
      event.preventDefault();
      const input=form.elements.dish, value=input.value.trim();
      if(!value || value.length>120){message('请填写 1 至 120 个字。');input.focus();return;}
      write(value);
    };
    const remove=form.querySelector('[data-diary-remove]');
    if(remove)remove.onclick=()=>{
      openDialog('删除这餐记录？','<p>'+escape(date)+' · '+mealNames[slot]+' · '+escape(saved)+'</p>'+
        '<button type="button" class="button quiet" data-diary-cancel>返回</button> '+
        '<button type="button" class="button primary" data-diary-confirm>确认删除</button><p role="status" hidden></p>');
      notice=dialog.querySelector('[role=status]');
      dialog.querySelector('[data-diary-cancel]').onclick=()=>editor(slot,date);
      dialog.querySelector('[data-diary-confirm]').onclick=()=>write(null);
    };
  }
  document.addEventListener('change',event=>{
    const input=event.target;
    if(!input.matches('[data-diary-date]'))return;
    if(!input.value || !input.validity.valid){input.value=day();return;}
    pickedDay=input.value===today()?'':input.value;
    mealPicked=true;
    refresh();
  });
  document.addEventListener('click',event=>{
    const row=event.target.closest('[data-diary-slot]');
    if(!row)return;
    if(row.dataset.diaryDay!==day() || !checkMealContext()){
      refresh();return;
    }
    editor(Number(row.dataset.diarySlot),row.dataset.diaryDay);
  });
  function syncDay(){
    if(page()!=='meals')return;
    const input=document.querySelector('[data-diary-date]');
    if(input && (input.max!==today() || input.value!==day()))refresh();
  }
  window.addEventListener('pageshow',syncDay);
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)syncDay();});
  window.addEventListener('storage',event=>{
    if(event.key!==null && !event.key.startsWith(prefix) && event.key!==storageKey)return;
    // The workout store has already adopted the latest data. The editor keeps
    // the values it opened with and checks them again before writing.
    if(page()==='meals'){
      if(dialog.open && dialog.querySelector('#open-delivery') && !deliveryStillCurrent())dismissStaleDelivery();
      refresh();
    }else if(event.key!==storageKey && page()==='today' && !dialog.open)render();
  });
  return {section,calendar,action,remaining,entry,recentlyEaten,selectToday,isToday,day,today};
})();
