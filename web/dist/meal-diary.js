'use strict';

const MealDiary = (() => {
  const prefix='fitness-eaten-meal-v1/';
  let pickedDay='';
  function today(d=new Date()){
    return [d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
  }
  const day=()=>pickedDay || today();
  const key=(date,slot)=>prefix+date+'/'+slot;
  function entry(slot,at=new Date()){
    try{return localStorage.getItem(key(today(at),slot));}
    catch{return null;}
  }
  function remaining(at=new Date()){
    const current=mealAtThisHour(at);
    return mealNames.map((_,index)=>index).filter(index=>index>=current && !entry(index,at));
  }
  function selectToday(){pickedDay='';}
  function rows(){
    try {
      return mealNames.map((meal,slot)=>{
        const value=localStorage.getItem(key(day(),slot));
        return '<button type="button" class="training-item" data-diary-slot="'+slot+'"><span class="shortcut-copy"><small>'+meal+
          '</small><strong>'+escape(value || '记录实际用餐')+'</strong></span><span aria-hidden="true">›</span></button>';
      }).join('');
    }catch{return '<p role="status">浏览器暂时无法读取本机用餐记录。</p>';}
  }
  function section(){
    return '<section class="panel section-gap" data-diary><div class="panel-head"><h2>我的用餐记录</h2>'+
      '<input type="date" aria-label="用餐记录日期" value="'+day()+'" max="'+today()+'" data-diary-date></div>'+
      '<div data-diary-rows>'+rows()+'</div></section>';
  }
  function refresh(){
    const list=document.querySelector('[data-diary-rows]');
    if(list)list.innerHTML=rows();
  }
  function editor(slot,date=day()){
    const storageKey=key(date,slot);
    let saved;
    try {saved=localStorage.getItem(storageKey);}
    catch {alertText('无法读取用餐记录，请检查浏览器存储。');return;}
    const initial=saved ?? (date===today()?currentFood(slot)?.name:'') ?? '';
    openDialog('记录'+mealNames[slot],'<form class="form" data-diary-editor><small>'+escape(date)+'</small>'+
      '<label>实际吃了什么<textarea required rows="3" maxlength="120" name="dish">'+escape(initial)+'</textarea></label>'+
      '<p role="status" hidden></p><button type="submit" class="button primary">保存用餐记录</button>'+
      (saved!==null?'<button type="button" class="button quiet" data-diary-remove>删除这餐记录</button>':'')+'</form>');
    const form=dialog.querySelector('[data-diary-editor]');
    let notice=form.querySelector('[role=status]');
    function message(text){notice.hidden=false;notice.textContent=text;}
    async function write(value){
      const commit=()=>{
        if(localStorage.getItem(storageKey)!==saved){
          message('这餐已在其他页面修改，请重新打开后核对。');
          return;
        }
        if(value===null)localStorage.removeItem(storageKey);
        else localStorage.setItem(storageKey,value);
        if(notice.isConnected && dialog.open)dialog.close();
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
    pickedDay=input.value===today()?'':input.value;refresh();
  });
  document.addEventListener('click',event=>{
    const row=event.target.closest('[data-diary-slot]');
    if(row)editor(Number(row.dataset.diarySlot),document.querySelector('[data-diary-date]').value);
  });
  function syncDay(){
    const input=document.querySelector('[data-diary-date]');
    if(!input)return;
    input.max=today();
    if(input.value!==day())input.value=day();
    refresh();
  }
  window.addEventListener('pageshow',syncDay);
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)syncDay();});
  window.addEventListener('storage',event=>{
    if(event.key!==null && !event.key.startsWith(prefix))return;
    refresh();
    if(page()==='today' && !dialog.open)render();
  });
  return {section,remaining,entry,selectToday};
})();
