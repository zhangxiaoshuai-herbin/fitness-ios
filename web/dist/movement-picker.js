'use strict';

const movementGuides = {
  '杠铃背蹲':{station:'rackSide',frame:'从训练者侧面看清同侧髋、膝、脚踝，头脚全程入画'},
  '杠铃卧推':{station:'bench',frame:'卧推凳、肩肘腕和杠铃全程入画'},
  '高位下拉':{station:'pulldown',frame:'顶梁、坐垫、手肘与拉杆全程入画'},
  '腿举':{station:'legpress',frame:'靠背、踏板、髋膝踝全程入画'},
  '俯卧撑':{station:'mat',frame:'低机位从侧面拍，同侧肩、肘、手腕以及双脚全程可见'}
};
function shootingGuide(name) {
  const guide=Object.hasOwn(movementGuides,name)?movementGuides[name]:null;
  return guide?{name,...guide}:exercises.find(m=>m.name===name);
}
const personalMovementPrefix='fitness-personal-movement-v1:';
function movementNameKey(name) {
  const key=name.normalize('NFKC').toLowerCase().replace(/\s+/g,'');
  return key==='提踵'?'站姿提踵':key;
}
function readPersonalMovements() {
  const moves=[];
  try {
    for(let i=0;i<localStorage.length;i++){
      const key=localStorage.key(i);
      if(!key?.startsWith(personalMovementPrefix))continue;
      try {
        const move=JSON.parse(localStorage.getItem(key));
        if(typeof move?.name==='string' && key===personalMovementPrefix+movementNameKey(move.name) &&
           ['次','秒','分钟'].includes(move.unit))moves.push(move);
      } catch { /* A malformed entry must not hide the rest of the library. */ }
    }
  } catch { /* Built-in exercises remain available offline or with storage disabled. */ }
  return moves.sort((a,b)=>a.name.localeCompare(b.name,'zh'));
}
let personalMovements=readPersonalMovements();
function availableMovements(){
  const names=new Set(personalMovements.map(move=>movementNameKey(move.name)));
  return personalMovements.concat(MovementLibrary.filter(move=>!names.has(movementNameKey(move.name))));
}
function searchMovements(moves, query) {
  const normalize=text=>text.normalize('NFKC').toLowerCase().replace(/[-\s]+/g,' ').trim();
  const phrase=normalize(query);
  if(!phrase)return moves;
  const words=phrase.split(' ');
  const key=movementNameKey(phrase);
  return moves.flatMap(move=>{
    const text=normalize([move.name,move.aliases,move.area,move.gear,move.focus].join(' '));
    if(!words.every(word=>text.includes(word)))return [];
    const name=movementNameKey(move.name);
    if(name===key)return [{move,rank:0}];
    if(name.startsWith(key))return [{move,rank:1}];
    if(name.includes(key))return [{move,rank:2}];
    return [{move,rank:normalize(move.aliases).includes(phrase)?3:4}];
  }).sort((a,b)=>a.rank-b.rank).map(result=>result.move);
}
window.addEventListener('storage',event=>{
  if(event.key===null || event.key.startsWith(personalMovementPrefix)){
    personalMovements=readPersonalMovements();
    if(!dialog.open && ['train','workout'].includes(page()))render();
  }
});
function openMovementLibrary(onSelect, onReturn, initial='') {
  const library=availableMovements();
  const filter=(field,title)=>'<label>'+title+'<select data-filter="'+field+'"><option value="">全部</option>'+
    [...new Set(library.map(m=>m[field]))].map(value=>'<option>'+escape(value)+'</option>').join('')+'</select></label>';
  openDialog('动作库','<div class="form"><label>搜索动作<input type="search" placeholder="动作名、别名或肌群，如肩后束" id="move-search"></label>'+
    '<div class="two">'+filter('area','部位')+filter('gear','器械')+'</div><div class="actions"><button class="button quiet compact" id="new-move" type="button">自建动作</button>'+(onReturn?'<button class="button quiet compact" id="back-plan" type="button">返回计划编辑</button>':'')+'</div><small id="move-count" role="status"></small><div id="move-results" class="vspace"></div></div>');
  if(onReturn)dialog.querySelector('#back-plan').onclick=onReturn;
  const search=dialog.querySelector('#move-search');
  search.value=initial;
  const filters=[...dialog.querySelectorAll('[data-filter]')];
  const results=dialog.querySelector('#move-results');
  let limit=24;
  function display(){
    const found=searchMovements(library.filter(m=>filters.every(f=>!f.value||m[f.dataset.filter]===f.value)),search.value);
    dialog.querySelector('#move-count').textContent=found.length?'找到 '+found.length+' 个动作':'没有匹配的动作，可以更换名称或筛选条件。';
    results.innerHTML=found.slice(0,limit).map(m=>'<details class="panel"><summary>'+escape(m.name)+' <small>'+escape(m.gear)+'</small></summary>'+
      (m.focus?'<p>训练重点 · '+escape(m.focus)+'</p>':'')+
      (m.cue?'<p>'+escape(m.cue)+'</p>':'')+'<small>'+(personalMovements.includes(m)?'我的动作 · ':'')+escape(m.area)+' · 按'+escape(m.unit)+'手动记录'+(shootingGuide(m.name)?' · 有取景指引':'')+'</small>'+
      '<div class="actions">'+button(onSelect?'加入训练日':'加入本次训练','use-movement','compact quiet','data-move="'+escape(m.name)+'"')+'</div></details>').join('')+
      (found.length>limit?'<button type="button" id="more-moves" class="button quiet">继续查看</button>':'');
    const more=results.querySelector('#more-moves');if(more)more.onclick=()=>{limit+=24;display();};
  }
  [search,...filters].forEach(el=>el.oninput=()=>{limit=24;display();});
  results.onclick=e=>{
    const target=e.target.closest('[data-action=use-movement]');
    if(target){if(onSelect){onSelect(target.dataset.move);}else{dialog.close();FitnessWorkout.addMovement(target.dataset.move);}}
  };
  dialog.querySelector('#new-move').onclick=()=>{
    const draft=search.value;
    const choices=field=>[...new Set([...MovementLibrary.map(m=>m[field]),'其他'])];
    openDialog('自建动作',form('personal-movement',
      '<label>动作名称<input name="movementName" maxlength="48" required value="'+escape(draft)+'"></label>'+
      '<div class="two"><label>训练部位'+select('area',choices('area'),filters[0].value||'胸部')+'</label>'+
      '<label>器械'+select('gear',choices('gear'),filters[1].value||'徒手')+'</label></div>'+
      '<label>每组按什么记录'+select('unit',['次','秒','分钟'],'次')+'</label>'+
      '<label>自己的动作提示（选填）<textarea name="cue" maxlength="160"></textarea></label>'+
      '<small>保存在这个浏览器，可在排计划和记训练时重复使用。</small>'+
      '<span role="status" id="create-move-message"></span><button type="button" class="button quiet compact" id="return-library">返回动作库</button>','保存到动作库'));
    dialog.querySelector('#return-library').onclick=()=>openMovementLibrary(onSelect,onReturn,draft);
    const editor=dialog.querySelector('form');
    editor.onsubmit=e=>{
      e.preventDefault();e.stopPropagation();
      const fields=editor.elements, name=fields.movementName.value.trim();
      const key=movementNameKey(name), message=dialog.querySelector('#create-move-message');
      if(!key){message.textContent='请输入动作名称。';return;}
      personalMovements=readPersonalMovements();
      if(availableMovements().some(m=>movementNameKey(m.name)===key)){
        message.textContent='动作库已有同名动作，可返回搜索并使用。';return;
      }
      const move={name,area:fields.area.value,gear:fields.gear.value,unit:fields.unit.value,
        aliases:'',cue:fields.cue.value.trim()};
      try {localStorage.setItem(personalMovementPrefix+key,JSON.stringify(move));}
      catch {message.textContent='浏览器未能保存，请检查存储空间后重试。';return;}
      personalMovements=readPersonalMovements();
      render();
      openMovementLibrary(onSelect,onReturn,name);
    };
  };
  display();
}
