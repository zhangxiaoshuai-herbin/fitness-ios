'use strict';

const $ = (selector, root = document) => root.querySelector(selector);
const view = $('#view');
const dialog = $('#dialog');
const notice = $('#notice');
const escape = (value = '') => String(value).replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const paths = {
  today:'<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 10h18m-13 5h2m4 0h2"/>',
  train:'<path d="M3 9v6m4-8v10m14-8v6m-4-8v10M7 12h10"/>',
  meals:'<path d="M5 3v6a3 3 0 0 0 6 0V3M8 3v18m11-18c-3 2-4 5-4 9h4m0-9v18"/>',
  feed:'<rect x="3" y="4" width="18" height="16" rx="2"/><path d="m3 16 6-6 5 5 2-2 5 5"/><circle cx="16" cy="8" r="1"/>',
  profile:'<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a8 8 0 0 1 16 0v1"/>',
  camera:'<rect x="3" y="6" width="18" height="14" rx="2"/><path d="m8 6 2-3h4l2 3"/><circle cx="12" cy="13" r="3"/>'
};
const icon = name => '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+paths[name]+'</svg>';
const nav = {today:'今天',train:'计划',meals:'饮食',feed:'社区',profile:'我的',camera:'拍摄校准',workout:'本次训练',result:'训练报告'};
const weekdays = ['一','二','三','四','五','六','日'];
let date = new Date();
let dayIndex = (date.getDay() + 6) % 7;
const dayKey = value => [value.getFullYear(), value.getMonth()+1, value.getDate()].join('-');
const dateAt = index => new Date(date.getFullYear(),date.getMonth(),date.getDate()+index-dayIndex);
let todayKey = dayKey(date);
const defaultPlan = Array(7).fill('休息');
defaultPlan[dayIndex] = '全身力量';
defaultPlan[(dayIndex+2)%7] = '上肢训练';
defaultPlan[(dayIndex+4)%7] = '下肢训练';
const defaults = {plan:defaultPlan,mode:'fixed',rotation:0,overrides:{},logs:[],posts:[],likes:{},food:{},merchants:{}};
const storageKey = 'fitness-calendar-demo-v1';
let data = {...defaults};
try { data = {...defaults,...JSON.parse(localStorage.getItem(storageKey) || '{}')}; } catch {}
let activeDay = dayIndex, topic = '全部', noticeTimer, reviewWeek=0;
try {
  const saved=JSON.parse(sessionStorage.getItem('fitness-review-week')||'null');
  if(saved?.current===dayKey(dateAt(0)) && Number.isInteger(saved.offset) && saved.offset<=0 && saved.offset>=-10000)reviewWeek=saved.offset;
} catch {}
const rotationPlans = ['推训练','拉训练','腿部训练'];
// Older logs lack withinPlan. A named rotation can still identify those, but
// deliberately repeating an old workout must never consume a scheduled day.
function countsForRotation(log) {
  return rotationPlans.includes(log.name) && workoutPlanStatus(log)!==false;
}
function hasScheduledWorkout(logs,plan) {
  return logs.some(log=>{
    const planned=workoutPlanStatus(log);
    return planned===true || (planned===null && log.name===plan);
  });
}
const actualPlan = (index, state=data) => {
  const schedule = i => state.overrides[dayKey(dateAt(i))] ?? state.plan[i];
  const planned = schedule(index);
  if (state.mode==='fixed' || planned==='休息') return planned;
  const recorded = i => state.logs.find(log=>log.date===dayKey(dateAt(i)) && countsForRotation(log));
  const completed = recorded(index);
  if (completed) return completed.name;
  if (state.overrides[dayKey(dateAt(index))]) return planned;
  let offset=0;
  for (let i=Math.min(index,dayIndex); i<Math.max(index,dayIndex); i++) {
    if (schedule(i)!=='休息' && (index<dayIndex || !recorded(i))) offset+=index<dayIndex?-1:1;
  }
  return rotationPlans[((state.rotation+offset)%3+3)%3];
};
function archiveWeek(next, lastSaved) {
  const planChanged=next.plan!==data.plan || next.mode!==data.mode || next.overrides!==data.overrides;
  if(!planChanged && !next.scheduleConfigured && !next.plannerPrefs && !lastSaved?.scheduleConfigured)return next;
  const key=dayKey(dateAt(0));
  const history={...next.weeklySchedules,...lastSaved?.weeklySchedules};
  const previous=history[key];
  if(!previous || planChanged || data.rotation!==next.rotation){
    const titles=previous?.titles.slice()??Array(7).fill(null);
    for(let i=dayIndex;i<titles.length;i++){
      const completed=next.logs.find(log=>log.date===dayKey(dateAt(i)) && workoutPlanStatus(log)===true);
      titles[i]=completed?.name||actualPlan(i,next);
    }
    history[key]={firstRecordedDay:previous?.firstRecordedDay??dayIndex,titles};
  }
  return {...next,scheduleConfigured:true,weeklySchedules:history};
}
function persist(next,{archive=true}={}) {
  try {
    let latest;
    try {latest=JSON.parse(localStorage.getItem(storageKey)||'null');} catch {}
    const stored=archive?archiveWeek(next,latest):next;
    localStorage.setItem(storageKey,JSON.stringify(stored)); data=stored; return true;
  }
  catch { alertText('浏览器存储不可用或空间不足，本次修改未保存。'); return false; }
}
function alertText(message) {
  notice.textContent = message;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(()=>{notice.textContent='';},3400);
}
const exercises = [
  {name:'徒手深蹲', photo:'move-squat.webp', area:'下肢', set:'3 组 × 8 次', angle:'正侧面', height:'镜头与髋部大致同高', frame:'头顶和双脚全程入框', target:'中线对准身体中心', cue:'站稳后屈髋屈膝下蹲，脚掌保持着地。用自己能控制的幅度，起身后再开始下一次。'},
  {name:'俯卧撑', photo:'move-pushup.webp', area:'上肢', set:'3 组 × 8 次', angle:'正侧面', height:'镜头略高于地面，对准躯干', frame:'手掌、肩、髋和双脚全程入框', target:'水平线对准躯干区域', cue:'双手撑稳，下降和推起时尽量保持躯干成一条线。需要降低难度时，可用稳固的高支撑面。'},
  {name:'单臂哑铃划船', station:'bench', photo:'move-row.webp', area:'背部', set:'3 组 × 10 次', angle:'前侧约 45°', height:'镜头与髋部大致同高', frame:'躯干、工作侧手肘和哑铃全程入框', target:'中线对准工作侧身体', cue:'先摆稳支撑，再把手肘向身体后方拉。放下时控制速度，避免靠躯干摆动借力。'},
  {name:'平板支撑', photo:'move-plank.webp', area:'核心', set:'3 组 × 20 秒', angle:'正侧面', height:'镜头略高于地面，对准躯干', frame:'肩、髋、脚踝全程入框', target:'水平线对准躯干区域', cue:'前臂撑稳，自然呼吸，保持躯干和双腿连贯。姿势开始散开时结束这一组。'}
];
const mealNames = ['早餐','午餐','晚餐'];
// The first three items per meal retain their positions for existing selections and store links.
const foods = mealNames.map(meal=>mealCatalog.filter(item=>item.meal===meal));
const dishPhotos = [
  [['dish-oats.webp','水果燕麦酸奶碗'],['dish-egg.webp','切半的水煮蛋']],
  [['dish-chicken.webp','烤鸡肉和米饭'],['dish-tofu.webp','豆腐西兰花饭碗']],
  [['dish-fish.webp','葱香鱼肉配米饭'],['dish-sweetpotato.webp','烤盘里的红薯条']]
];
const samplePosts = [
  {id:'sample-1',title:'鞋尖终于没出画',body:'上次看回放，杠铃倒是拍全了，脚只剩一半。今天把手机往后挪了半块地砖，先空手走了一遍，蹲下去也看得见鞋尖了。',topic:'动作笔记',name:'阿禾',image:'note-gym.webp',alt:'杠铃前的训练鞋和双手',credit:'Victor Freitas',photoId:685531,sample:true},
  {id:'sample-2',title:'下班晚，还是想吃口热的',body:'今天没备餐。楼下打包了一盒炒饭，开盖还有热气。练完慢慢吃，这顿就很舒服。',topic:'饮食记录',name:'饭点见',image:'note-food.webp',alt:'摆在黄色桌面上的蔬菜炒饭',credit:'Usman Yousaf',photoId:5720819,sample:true},
  {id:'sample-3',title:'有人帮忙看着，最后一组踏实多了',body:'和搭子约好，今天互相看最后一组。组间才发现，我俩每次都在问同一句：刚才是第七个还是第八个？',topic:'训练日常',name:'小周',image:'note-log.webp',alt:'一位训练搭子在卧推凳旁协助看护',credit:'Ketut Subiyanto',photoId:4853666,sample:true},
  {id:'sample-4',title:'休息日也去了操场',body:'没开计时，也没数圈。沿着跑道外圈慢慢走，路灯亮的时候刚好回家。',topic:'训练日常',name:'晚风',image:'note-track.webp',alt:'夕红色塑胶跑道上弯曲的白线',credit:'Giuseppe Cognata',photoId:13637797,sample:true}
];
// Keep local photo references in one place for the downloadable single-file build.
const mediaSource = name => name;
const currentDish = i => dishPhotos[i][foodIndex(i)];
function weekSummary() {
  const dates=weekdays.map((_,i)=>dayKey(dateAt(i)));
  return {days:new Set(data.logs.filter(log=>dates.includes(log.date)).map(log=>log.date)).size,
    planned:weekdays.filter((_,i)=>actualPlan(i)!=='休息').length};
}
function workoutPlanStatus(log) {
  if(log.repeatFrom)return false;
  if(typeof log.withinPlan==='boolean')return log.withinPlan;
  if(Array.isArray(log.planTargets)&&log.planTargets.length)return true;
  return null;
}
function recordedDay(key) {
  const parts=/^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(key);
  if(!parts)return null;
  const [year,month,day]=parts.slice(1).map(Number), parsed=new Date(year,month-1,day);
  return parsed.getMonth()===month-1 && parsed.getDate()===day?parsed:null;
}
function weekReview() {
  const first=dateAt(reviewWeek*7), last=dateAt(reviewWeek*7+6);
  const history=data.weeklySchedules??{};
  const archive=history[dayKey(first)];
  const grouped=new Map();
  let earlier=Object.keys(history).some(key=>{const day=recordedDay(key);return day && day<first;});
  for(const [index,log] of data.logs.entries()){
    const day=recordedDay(log.date);
    if(!day)continue;
    if(day<first){earlier=true;continue;}
    if(day>last)continue;
    const key=dayKey(day);
    if(!grouped.has(key))grouped.set(key,[]);
    grouped.get(key).push({log,index});
  }
  const days=weekdays.map((label,index)=>{
    const when=dateAt(reviewWeek*7+index), slots=grouped.get(dayKey(when))||[];
    const completed=slots.find(({log})=>workoutPlanStatus(log)===true)?.log;
    // A missed rotation changes the remaining days, never the archived past.
    const project=reviewWeek===0 && data.mode==='rotation' && index>=dayIndex;
    const plan=completed?.name || (project?actualPlan(index):archive?archive.titles[index]:reviewWeek===0?actualPlan(index):null);
    const scheduled=!!plan&&plan!=='休息';
    return {label,when,slots,completed,scheduled,plan};
  });
  const planned=days.filter(day=>day.scheduled).length;
  const complete=days.filter(day=>day.completed).length;
  const sessions=days.reduce((sum,day)=>sum+day.slots.length,0);
  const firstRecorded=archive?.firstRecordedDay>0?dateAt(reviewWeek*7+archive.firstRecordedDay):null;
  return {first,last,earlier,days,planned,complete,sessions,firstRecorded};
}
function showWeekReview(){
  const review=weekReview(), heading=dayKey(review.first)===dayKey(dateAt(0))?'本周':'往周';
  const summary='<section class="panel vspace"><div class="panel-head"><h2>'+heading+'</h2><span>'+shortDate(review.first)+' 至 '+shortDate(review.last)+'</span></div>'+
    '<div class="actions">'+button('上一周','review-week','quiet compact','data-shift="-1" '+(review.earlier?'':'disabled'))+
    button('下一周','review-week','quiet compact','data-shift="1" '+(reviewWeek===0?'disabled':''))+'</div>'+
    '<div class="stats"><div class="stat"><b>'+review.days.filter(day=>day.slots.length).length+'</b><small>已练天数</small></div>'+
    '<div class="stat"><b>'+review.sessions+'</b><small>完成场数</small></div>'+
    (review.planned?'<div class="stat"><b>'+review.complete+' / '+review.planned+'</b><small>计划完成天数</small></div>':'')+'</div>'+
    (review.firstRecorded?'<small>计划从 '+shortDate(review.firstRecorded)+' 起留档</small>':'')+'</section>';
  const days=review.days.map(day=>{
    const status=day.completed?'完成计划':day.when<dateAt(dayIndex)?'未记录计划训练':'待完成';
    return '<article class="panel vspace"><div class="panel-head"><h3>周'+day.label+'</h3><span>'+shortDate(day.when)+'</span></div>'+
      (day.scheduled?'<p class="muted">'+escape(day.plan)+' · '+status+'</p>':'')+
      (day.slots.length?day.slots.map(({log,index})=>{
        const type=workoutPlanStatus(log), meta=type===true?'计划内':type===false?'自由训练':'训练记录';
        const dose=[log.sets?log.sets+' 组':'',log.capturedClips?log.capturedClips+' 段录像':''].filter(Boolean).join(' · ');
        return button('<span class="shortcut-copy"><strong>'+escape(log.name)+'</strong><small>'+meta+(dose?' · '+escape(dose):'')+'</small></span>',
          'report','quiet home-shortcut',reportTarget(log,index));
      }).join(''):day.scheduled?'':'<p class="muted">暂无训练记录</p>')+'</article>';
  }).join('');
  return '<section class="app-page weekly-review"><a class="focus-back" href="#train">‹ 返回训练</a>'+head('每周复盘')+summary+'<div class="vspace section-gap">'+days+'</div></section>';
}
function reportTarget(log,index){
  return log.id?'data-log-id="'+escape(log.id)+'"':'data-index="'+index+'"';
}
const page = () => {
  const route=location.hash.slice(1);
  if(route.startsWith('result?'))return 'result';
  return Object.hasOwn(nav,route)?route:'today';
};
const button = (label,action,kind='',extra='') => '<button type="button" class="button '+kind+'" data-action="'+action+'" '+extra+'>'+label+'</button>';
const head = (title,detail='',action='') => '<div class="page-head"><div><h1>'+title+'</h1>'+(detail?'<p class="muted">'+detail+'</p>':'')+'</div>'+action+'</div>';
const labelDate = index => new Intl.DateTimeFormat('zh-CN',{month:'long',day:'numeric',weekday:'short'}).format(dateAt(index));
function foodIndex(i) {
  const choices=mealChoices(i), saved=data.food[dayKey(new Date())]?.[i];
  return choices.includes(saved)?saved:(choices[0]??-1);
}
const currentFood = i => foods[i][foodIndex(i)];
const tabKeys = ['today','train','meals','feed','profile'];
const navList = () => tabKeys.map(key =>
  '<a class="nav-link" href="#'+key+'" '+(key===page()?'aria-current="page"':'')+'>'+icon(key)+'<span>'+nav[key]+'</span></a>'
).join('');
const shortDate = value => new Intl.DateTimeFormat('zh-CN',{month:'long',day:'numeric'}).format(value);
const mealAtThisHour = (at=new Date()) => at.getHours()<10?0:at.getHours()<15?1:2;
const nextMealSlot = () => MealDiary.remaining()[0] ?? 2;
let selectedMeal = nextMealSlot();
let lastMealPeriod = mealAtThisHour();
let mealOnArrival = null;
let mealPicked = false;
let displayedMeal = null;
const posts = () => [...CommunityHub.rows,...data.posts,...samplePosts];

// Small pen drawings for the calendar, meal note and training log.
function dayRing(){
  return '<svg class="day-ring" viewBox="0 0 46 38" aria-hidden="true"><path d="M35 5C27 2 9 5 5 16S7 36 23 34C36 33 44 24 42 13S21 1 13 9" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg>';
}
function bowlSketch(){
  return '<svg class="bowl-sketch" viewBox="0 0 132 96" fill="none" stroke="currentColor" stroke-width="2.15" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+
    '<path fill="#c7a57e" opacity=".55" stroke="none" d="M18 79c6-5 69-5 74 0s-10 7-38 7c-24 0-48-2-36-7"/>'+
    '<path fill="#89a255" d="M32 41C18 35 20 21 29 23c-2-9 12-9 14 1 10-9 15 1 10 11l-9 10Z"/>'+
    '<path d="m28 29 10 11-2-13m2 12 9-9"/>'+
    '<path fill="#fff9e4" d="M38 40c0-9 7-13 14-12 3-8 13-9 17-4 6-4 13 0 15 6 7-1 12 4 13 11-8 13-46 13-59-1Z"/>'+
    '<path fill="#f2a04c" d="M46 40c1-13 24-14 26 4l-8 7-19-2Z"/>'+
    '<path d="m77 34 2-2m4 6 3-1m-15-8 2-1M56 24l-1 1"/>'+
    '<path fill="#f9f2d8" d="M16 37c18 6 68 10 89 1-3 19-15 32-32 36l-1 5q-13 3-25-1l-1-5C31 70 20 55 16 37Z"/>'+
    '<path d="M18 45q39 13 85 1M45 73q12 4 28 1m-45-22q3 9 11 13M75 37l45-32M80 39l46-27"/>'+
    '<path stroke="#bd6d44" d="m50 10-2-5m9 6 3-7m-19 11-6-6m75 52 8 2m-12 3 5 5"/>'+
    '<path fill="#d7673d" stroke="none" d="M65 56c-2-6-9-5-8 1 0 4 7 8 7 8s10-6 8-10c-2-4-6-2-7 1Z"/></svg>';
}
function restSketch(){
  // A sleeping gym cat on a kit bag. Leave the left side clear for the day title.
  return '<svg class="rest-sketch" viewBox="0 0 200 173" stroke="#493828" fill="none" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+
    '<path fill="#21271f" stroke="none" d="M9 153Q0 137 99 135c113-6 122 20 41 23-79 5-117 3-131-5Z"/>'+
    '<path fill="#b4b999" d="M33 94Q49 83 96 82t66 8c12 5 20 40 13 51-9 10-136 18-154 4-8-7-2-43 12-51Z"/>'+
    '<path d="M28 102Q66 110 161 99m-32 3q11 10 9 43M54 107q-7 21-6 38m75-35 3 27m-63-22q28 3 48-2l1 25q-17 6-51 1Z"/>'+
    '<path stroke="#f2e5b9" d="m74 127 6-8m4 8 6-8"/>'+
    '<path fill="#e8ac64" d="M49 81C59 40 95 35 122 48c25 10 39 31 21 42-17 11-69 12-94-9Z"/>'+
    '<path fill="#f6cc85" d="M46 89C33 84 32 70 33 51L48 62q12-5 22-1l13-12-1 25q6 17-16 21-13 3-20-6Z"/>'+
    '<path fill="#e8ac64" d="M128 71c16 27-34 11-41 28-3 7 3 14 13 9 16-9 46 6 53-22 2-10-1-14-4-19"/>'+
    '<path stroke="#b8723e" stroke-width="4" d="m53 64 1 5m9-6-1 4m29-18-5 11m18-12-4 10m34 34 4 9m-20-7 2 10"/>'+
    '<path d="M44 77q4 4 8-1m11 0q4 4 8-1m-16 6 2 2 2-2m-2 2q-1 5-6 2m6-2q2 5 6 2m-21-2-14 1m13 4-9 3m41-9 10-2m-10 6 12 2"/>'+
    '<path stroke="#e7dec2" stroke-width="3" d="m33 35 10-1-8 11 12-2m8-24 15-3-12 17 16-2m75 5 4-9m6 16 8-4"/></svg>';
}
function penLine(){
  return '<svg class="pen-line" viewBox="0 0 92 10" fill="none" aria-hidden="true"><path d="M3 7Q40 1 89 4M25 8q23-3 49-1" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg>';
}

function week(interactive) {
  const days = weekdays.map((day,i)=>{
    const plan = actualPlan(i);
    const dateValue = dateAt(i);
    const done = data.logs.some(log=>log.date===dayKey(dateValue));
    if (interactive) {
      return button('<span>周'+day+'</span><b>'+dateValue.getDate()+'</b>', 'day', 'day',
        'data-day="'+i+'" aria-label="周'+day+' '+shortDate(dateValue)+' '+escape(plan)+'" aria-pressed="'+(i===activeDay)+'"');
    }
    return '<span class="week-tick" '+(i===dayIndex?'aria-current="date"':'')+' data-trained="'+done+'" aria-label="周'+day+' '+shortDate(dateValue)+(done?' 已完成训练':'')+'"><span>周'+day+'</span><b>'+dateValue.getDate()+(i===dayIndex?dayRing():'')+'</b></span>';
  }).join('');
  return '<div class="'+(interactive?'strip':'week-rail')+'" aria-label="本周日历">'+days+'</div>';
}
function photo(post) {
  if (!post.image) return '';
  if (post.sample || post.shared || /^data:image\/jpeg;base64,/.test(post.image)) {
    return '<img loading="lazy" src="'+escape(post.sample?mediaSource(post.image):post.image)+'" alt="'+escape(post.alt||post.title)+'">';
  }
  return '';
}
function byline(post) {
  const author=post.sample||post.shared?post.name:(data.nickname||'我');
  const created=post.createdAt?new Date(post.createdAt):null;
  const dated=created && Number.isFinite(created.getTime()) ? ' · '+shortDate(created) : '';
  return '<span class="byline"><span class="author-mark" aria-hidden="true">'+escape(Array.from(author)[0])+'</span><small>'+escape(author)+
    (post.sample?' · 示例':dated)+'</small></span>';
}
function postCard(post) {
  const liked=post.shared?post.liked:!!data.likes[post.id];
  const likeLabel='<svg class="like-heart" aria-hidden="true" viewBox="0 0 26 25"><path d="M13 21C10 18 3 14 3 8.5 3 2 10 1 13 7 16 1 24 3 23 9S17 18 13 21Z" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round"/></svg>'+
    (post.shared&&post.likes?' '+escape(post.likes):'');
  return '<article class="panel post"><button class="note-open" type="button" data-action="note" data-id="'+escape(post.id)+'">'+photo(post)+
    '<span class="post-content"><small>'+escape(post.topic)+'</small><strong>'+escape(post.title)+'</strong><span class="note-excerpt">'+escape(post.body)+'</span></span></button>'+
    '<div class="post-footer">'+byline(post)+(post.stateLabel?'<small>'+escape(post.stateLabel)+'</small>':
    button(likeLabel,post.shared?'community-like':'like','compact quiet','data-id="'+escape(post.serverID||post.id)+'" aria-pressed="'+liked+'" aria-label="'+(liked?'取消喜欢':'喜欢')+escape(post.title)+'"'))+'</div></article>';
}
function noteDialog(id) {
  showNote(posts().find(item=>item.id===id));
}
function showNote(post, returnAction='') {
  if (!post) return;
  const credit=post.sample?'<small>示例手记 · 配图摄影 <a href="https://www.pexels.com/photo/'+post.photoId+'/" target="_blank" rel="noopener noreferrer">'+escape(post.credit)+'</a></small>':'';
  openDialog(escape(post.title),returnAction+'<article class="note-detail vspace">'+byline(post)+
    (post.stateLabel?'<small>'+escape(post.stateLabel)+'</small>':'')+photo(post)+'<p>'+escape(post.body)+'</p>'+credit+
    '<div class="actions">'+CommunityHub.toolsFor(post)+'</div></article>');
  if(post.workoutID&&!post.shared&&!nativeCommunity()){
    const actions=dialog.querySelector('.note-detail .actions');
    const log=data.logs.find(item=>item.id===post.workoutID);
    if(log){
      actions.insertAdjacentHTML('beforeend','<button class="button quiet compact" type="button" data-edit-note>编辑手记</button>');
      actions.querySelector('[data-edit-note]').onclick=()=>editWorkoutNote(log,post);
    }
    actions.insertAdjacentHTML('beforeend','<button class="button quiet compact" type="button" data-remove-note>删除本机手记</button>');
    actions.querySelector('[data-remove-note]').onclick=()=>{
      openDialog('删除本机手记？','<p>删除本机的文字和照片。训练记录和已发布的社区笔记都会保留。</p><p role="alert"></p><button type="button" class="button quiet" data-remove-confirm>确认删除</button>');
      dialog.querySelector('[data-remove-confirm]').onclick=()=>{
        const error=saveWorkoutNote({id:post.workoutID,previous:post},null);
        if(error)dialog.querySelector('[role=alert]').textContent=error;
      };
    };
  }
  CommunityHub.mountNote(post);
}
function notePeek(post) {
  return '<button class="note-peek" type="button" data-action="note" data-id="'+escape(post.id)+'">'+photo(post)+
    '<span><small>'+escape(post.topic)+'</small><strong>'+escape(post.title)+'</strong></span></button>';
}
function homeMeal(){
  const meal=MealDiary.remaining()[0];
  if(meal===undefined){
    return '<a class="meal-peek" href="#meals" data-action="meal-preview" data-meal="2" data-diary-link>'+
      '<div class="meal-peek-copy"><small>今天的晚餐已记录</small><h3>'+escape(MealDiary.entry(2))+
      '</h3><p>查看用餐记录</p></div>'+bowlSketch()+'</a>';
  }
  const food=currentFood(meal), [file,alt]=currentDish(meal)||[];
  const title=trainingBeforeMeal(meal)?'练后这餐 · '+mealNames[meal]:mealNames[meal]+'吃什么';
  return '<a class="meal-peek" href="#meals" data-action="meal-preview" data-meal="'+meal+'">'+
    '<div class="meal-peek-copy"><small>'+title+'</small><h3>'+(food?escape(food.name):'暂无匹配餐品')+
    '</h3><p>'+(food?escape(proteinLabel(food)):'查看饮食偏好')+'</p></div>'+
    (file?'<img src="'+mediaSource(file)+'" alt="'+alt+'，搭配示意">':bowlSketch())+'</a>';
}
function showToday() {
  const plan = actualPlan(dayIndex), todayLogs = data.logs.filter(item=>item.date===todayKey);
  const active = FitnessWorkout.isActive();
  const configured=data.scheduleConfigured||data.plannerPrefs||Object.keys(data.overrides||{}).length||data.mode!=='fixed'||JSON.stringify(data.plan)!==JSON.stringify(defaultPlan);
  const setup=!active&&!data.logs.length&&!configured;
  const recent=todayLogs[0];
  const pending=!active && !!recent && configured && plan!=='休息' && !hasScheduledWorkout(todayLogs,plan);
  const log=pending?null:recent;
  const title = setup?'每周练几天？':active ? FitnessWorkout.name() : log?.name || plan;
  const resting=!active&&!log&&!setup&&plan==='休息';
  const status = setup||resting?'':active?'训练中':log?'今天练完了':'今天练';
  const action = setup?button('帮我排课','suggest-week','primary')+button('开始训练','workout','quiet compact'):!active && log ? button('查看训练报告','report','primary',reportTarget(log,data.logs.indexOf(log))) :
    button(active?'继续训练':plan==='休息'?'开始自由训练':'开始训练','workout','primary');
  const previous=data.logs[0];
  const detail=setup?'选几天空闲的日子，或<button type="button" class="custom-link" data-action="plan">自己排课</button>。':active?escape(FitnessWorkout.resumeSummary()):log?(log.sets?['完成 '+log.sets+' 组',log.total?log.total+' 次':'',log.seconds?log.seconds+' 秒':'',log.minutes?log.minutes+' 分钟':''].filter(Boolean).map(escape).join(' · '):'录像已保存。'):plan==='休息'?'今天没排训练，给自己放个假。':
    pending?'今天已练 '+todayLogs.length+' 场，计划还没练。':previous&&previous.sets?'上次练了 '+previous.sets+' 组。':'先从第一个动作开始。';
  const summary=weekSummary();
  const previews=data.posts.filter(item=>!item.workoutID);
  return '<div class="home"><div class="home-heading"><h1>今天</h1><time>'+shortDate(dateAt(dayIndex))+'</time><div class="weekly-count"><small>本周已练</small><strong>'+summary.days+' 天</strong></div></div>'+week(false)+
    '<section class="today-hero" data-moment="'+(resting?'rest':active?'active':log?'finished':'plan')+'">'+(resting?restSketch():'')+'<div class="hero-inner">'+(status?'<span class="label">'+status+'</span>':'')+'<h2>'+escape(title)+'</h2><p>'+detail+'</p><div class="actions">'+action+
    (pending?button('查看训练报告','report','quiet',reportTarget(recent,data.logs.indexOf(recent))):!active&&log?button('再练一场','workout','quiet'):'')+'</div></div></section>'+
    '<aside class="home-aside">'+homeMeal()+'</aside>'+
    '<section class="home-community"><div class="section-heading"><h2>训练手记'+penLine()+'</h2><a class="notes-link" href="#feed">'+(!previews.length&&!CommunityHub.rows.length?'示例手记':'去社区')+' <span aria-hidden="true">↗</span></a></div><div class="home-notes">'+
    [...previews,...CommunityHub.rows,...samplePosts].slice(0,4).map(notePeek).join('')+'</div></section></div>';
}
function showTrain() {
  const plan = actualPlan(activeDay);
  const logs = data.logs.filter(item=>item.date===dayKey(dateAt(activeDay)));
  const canMove = activeDay===dayIndex && !hasScheduledWorkout(logs,plan) && !FitnessWorkout.isActive() && plan!=='休息' &&
    weekdays.some((_,i)=>i>dayIndex && actualPlan(i)==='休息');
  const routine=WeekPlanner.details(activeDay);
  return head('训练计划','',button('生成计划','suggest-week','primary'))+
    '<section class="panel vspace plan-week"><div class="panel-head"><h2>本周安排</h2>'+button('手动编辑','plan','quiet compact')+'</div>'+week(true)+
    '<div class="profile-row"><div><small>'+labelDate(activeDay)+'</small><h3>'+escape(plan)+'</h3>'+(logs.length?'<small>已记录 '+logs.length+' 次训练</small>':'')+'</div>'+
    (canMove?button('顺延今天','postpone','quiet compact'):'')+'</div>'+
    (routine?.entries.length?'<div>'+WeekPlanner.list(routine.entries)+'</div>':'')+
    '<div class="week-links">'+(data.mode==='fixed' && plan!=='休息'?button(routine?'编辑当日动作':'编排当日动作','edit-dose','quiet compact'):'')+
    '<a class="button quiet compact" href="#week-review">每周复盘</a></div></section>'+
    '<div class="section-heading"><h2>动作库</h2>'+button('查看全部 '+availableMovements().length+' 个','movement-library','quiet compact')+'</div><div class="training-list">'+
    exercises.map((ex,i)=>'<button class="training-item" type="button" data-action="exercise" data-exercise="'+i+'"><span class="move-thumb"><img loading="lazy" src="'+mediaSource(ex.photo)+'" alt=""></span><span class="shortcut-copy"><strong>'+ex.name+'</strong><small>'+ex.area+' · '+ex.set+'</small></span><span class="menu-chevron" aria-hidden="true">›</span></button>').join('')+'</div>';
}
function exerciseDialog(i) {
  const ex=exercises[i];
  if (ex) openDialog(ex.name,'<div class="vspace"><img class="exercise-photo" src="'+mediaSource(ex.photo)+'" alt="'+ex.name+'动作参考"><small>'+ex.area+' · '+ex.set+'</small><h3>动作要点</h3><p>'+ex.cue+'</p><h3>录像时看哪里</h3><p>'+ex.frame+'。</p>'+
    button('查看取景指引','guide','quiet','data-exercise="'+i+'"')+'</div>');
}

const mealCities=Object.keys(mealPartners);
const deliveryPage='https://i.waimai.meituan.com/';
const nutritionReference='https://fdc.nal.usda.gov/download-datasets/';
const estimatedProtein=({protein})=>Math.round(protein.portionGrams*protein.gramsPer100/100);
const proteinLabel=food=>food.protein.source+'约含 '+estimatedProtein(food)+' 克蛋白质';
const avoidOptions=['鸡蛋','乳制品','大豆','鱼'];
function trainingBeforeMeal(i) {
  const today=dayKey(new Date());
  return data.logs.find(log=>{
    if(!log.finishedAt)return false;
    const at=new Date(log.finishedAt);
    const target=Array.isArray(log.remainingMeals)?log.remainingMeals[0]:mealAtThisHour(at);
    return dayKey(at)===today && target===i;
  });
}
function mealChoices(i) {
  const prefs=data.dietPrefs??{}, excluded=new Set(prefs.avoid??[]);
  const items=foods[i];
  const choices=items.map((_,j)=>j).filter(j=>items[j].price<=(prefs.budget??35)&&items[j].allergens.every(a=>!excluded.has(a)));
  const high=prefs.carbDays?.includes((new Date().getDay()+6)%7);
  const trained=!!trainingBeforeMeal(i);
  const recent=MealDiary.recentlyEaten(i);
  const repetition=j=>recent.get(items[j].name)??0;
  const city=mealCities.includes(data.mealCity)?data.mealCity:'';
  return choices.sort((a,b)=>(high?Number(items[b].higherCarbOption)-Number(items[a].higherCarbOption):0) ||
    Number(Boolean(mealShop(city,i,b).merchant))-Number(Boolean(mealShop(city,i,a).merchant)) ||
    repetition(a)-repetition(b) ||
    (trained?estimatedProtein(items[b])-estimatedProtein(items[a]):0) ||
    items[a].price-items[b].price || items[a].id.localeCompare(items[b].id));
}
function dietDialog(){
  const prefs=data.dietPrefs??{};
  openDialog('饮食偏好',form('diet','<label>单餐预算（元）<input name="budget" type="number" min="10" max="150" step="1" required value="'+escape(prefs.budget??35)+'"></label><fieldset><legend>需要避开的食材</legend>'+
    avoidOptions.map(a=>'<label><input name="avoid" type="checkbox" value="'+a+'" '+(prefs.avoid?.includes(a)?'checked':'')+'>'+a+'</label>').join('')+
    '</fieldset><fieldset><legend>每周高碳日（可选）</legend><div class="diet-days">'+weekdays.map((d,n)=>'<label><input name="carbDay" type="checkbox" value="'+n+'" '+(prefs.carbDays?.includes(n)?'checked':'')+'>周'+d+'</label>').join('')+'</div></fieldset><p class="muted">按示例菜单筛选。点餐前请向门店确认配料和过敏原。</p>','保存饮食偏好'));
}
function usableShop(shop) {
  if (typeof shop?.name!=='string' || !shop.name.trim()) return false;
  try { const u=new URL(shop.url);return u.protocol==='https:' && !u.username && !u.password; } catch {return false;}
}
function sharedShopURL(text) {
  const candidates = new Set();
  for (const match of text.matchAll(/https?:\/\/[^\s<>"“”「」『』【】，。！？；、（）]+/gi)) {
    let value = match[0];
    if (text[match.index - 1] === '(' && value.endsWith(')')) value = value.slice(0, -1);
    candidates.add(value);
  }
  if (candidates.size !== 1) return null;
  try {
    const url = new URL([...candidates][0]);
    return url.protocol === 'https:' && !url.username && !url.password ? url : null;
  } catch { return null; }
}

function showShopLinkPreview() {
  const field = dialog.querySelector('[name=url]');
  const url = sharedShopURL(field.value);
  const warning = field.value && !url ? '请保留一个完整的 HTTPS 门店或菜品链接。' : '';
  field.setCustomValidity(warning);
  dialog.querySelector('#shop-link-preview').textContent = url ? '将打开 ' + url.host : warning;
}
function personalShop(city,key) { return city?data.cityMerchants?.[city]?.[key]:data.merchants?.[key]; }
function mealShop(city,i,j) {
  const personal=personalShop(city,i+'-'+j);
  const partner=city?mealPartners[city].find(p=>p.foodID===foods[i][j]?.id && usableShop(p)):null;
  return {partner,merchant:usableShop(personal)?personal:partner};
}
// Match the visible date, dish and shop before starting an external action.
// Another tab can update localStorage before this one receives its event.
function mealContext(i) {
  const day=MealDiary.day(), entry=MealDiary.entry(i,day);
  if(entry || !MealDiary.isToday())return JSON.stringify([day,i,entry]);
  const j=foodIndex(i), food=foods[i][j], city=data.mealCity;
  const shop=mealShop(mealCities.includes(city)?city:'',i,j).merchant;
  return JSON.stringify([day,i,city,food?.id,shop?.name,shop?.url]);
}
function readMealState(){
  try {
    data={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};
    return true;
  } catch { return false; }
}
function checkMealContext(){
  if(page()!=='meals' || !readMealState() || displayedMeal!==mealContext(selectedMeal)){
    if(page()==='meals')render();
    alertText('这餐的信息有变动，请核对后再试。');
    return false;
  }
  return true;
}
function deliveryStillCurrent(){
  const link=dialog.querySelector('#open-delivery');
  return link && readMealState() && link.mealContext===mealContext(selectedMeal);
}
function dismissStaleDelivery(){
  dialog.close();
  if(page()==='meals')render();
  alertText('这餐的信息有变动，请重新选择外卖。');
}
function showMealDelivery() {
  const city=data.mealCity, food=currentFood(selectedMeal);
  if(!mealCities.includes(city)||!food)return;
  const {deliveryKeyword:keyword,allergens}=food;
  openDialog('找附近外卖','<div class="form"><strong>'+escape(food.name)+'</strong><p>'+escape(food.ingredients)+'</p><small>'+escape(proteinLabel(food))+'</small>'+
    '<label>搜索词<input id="delivery-keyword" value="'+escape(keyword)+'" readonly></label>'+
    '<p>在美团外卖确认 '+escape(city)+' 的收货地址，再粘贴搜索词查看可配送门店。</p>'+
    (allergens.length?'<small>这份搭配含 '+escape(allergens.join('、'))+'。实际菜品和配料请向门店确认。</small>':'')+
    '<div class="actions"><button type="button" class="button quiet" id="copy-delivery-keyword">复制搜索词</button>'+
      '<a class="button primary" id="open-delivery" href="'+deliveryPage+'" target="_blank" rel="noopener noreferrer">复制搜索词并打开美团外卖</a></div>'+
      '<small id="delivery-copy-status" role="status"></small></div>');
  const field=dialog.querySelector('#delivery-keyword'), status=dialog.querySelector('#delivery-copy-status');
  async function copyKeyword(){
    try {await navigator.clipboard.writeText(keyword);status.textContent='已复制，可粘贴到外卖搜索框。';}
    catch {field.focus();field.select();status.textContent='搜索词已选中，可手动复制。';}
  }
  const link=dialog.querySelector('#open-delivery');
  link.mealContext=displayedMeal;
  function copyCurrent(event){
    if(!deliveryStillCurrent()){event.preventDefault();dismissStaleDelivery();return;}
    void copyKeyword();
  }
  dialog.querySelector('#copy-delivery-keyword').onclick=copyCurrent;
  link.onclick=copyCurrent;
  link.onauxclick=copyCurrent;
}
function pickMeal(i) {
  const choices=mealChoices(i), current=foodIndex(i), city=data.mealCity;
  if(i!==selectedMeal || !MealDiary.isToday() || MealDiary.entry(i) || choices.length<2)return;
  const before=displayedMeal;
  openDialog('换一份'+mealNames[i],'<div class="meal-options">'+choices.map(j=>{
    const option=foods[i][j];
    const linked=mealCities.includes(city) && mealShop(city,i,j).merchant;
    const detail=[proteinLabel(option),option.allergens.length?'含'+option.allergens.join('、'):'',linked?'有店铺链接':''].filter(Boolean);
    return '<button type="button" data-meal-choice="'+j+'" aria-pressed="'+(j===current)+'">'+
      '<strong>'+escape(option.name)+'</strong><span>¥'+option.price+'</span>'+
      '<small>'+escape(detail.join(' · '))+'</small></button>';
  }).join('')+'</div><p class="meal-source">价格和分量为示例。换餐只改变当天的推荐。</p>');
  dialog.scrollTop=0;
  dialog.querySelector('.meal-options').onclick=event=>{
    const row=event.target.closest('[data-meal-choice]');
    if(!row)return;
    const j=Number(row.dataset.mealChoice);
    if(!readMealState() || page()!=='meals' || i!==selectedMeal || before!==mealContext(i) ||
       !MealDiary.isToday() || MealDiary.entry(i) || !mealChoices(i).includes(j)){
      dialog.close();
      render();
      alertText('这餐的信息有变动，请核对后再选。');
      return;
    }
    const key=dayKey(new Date()), selections={...data.food[key],[i]:j};
    if(persist({...data,food:{...data.food,[key]:selections}})){
      dialog.close();
      mealPicked=true;
      render();
      $('#main').scrollTop=0;
    }
  };
}
function showMeals() {
  const i=selectedMeal, today=MealDiary.isToday(), day=MealDiary.day();
  const actual=MealDiary.entry(i,day), name=mealNames[i];
  displayedMeal=mealContext(i);
  const tabs=mealNames.map((meal,j)=>button(meal,'meal-tab','compact quiet'+(MealDiary.entry(j,day)?' meal-noted':''),
    'data-meal="'+j+'" aria-pressed="'+(j===i)+'"')).join('');
  const tools='<div class="meal-tools">'+button('常点店铺','saved-shops','quiet compact')+
    (today?button('饮食偏好','diet','quiet compact'):button('回到今天','meal-today','quiet compact'))+'</div>';
  const intro=head(today?'今日饮食':'用餐记录','',tools)+
    MealDiary.calendar(today && data.dietPrefs?.carbDays?.includes((new Date().getDay()+6)%7))+'<div class="tabs meal-tabs" aria-label="选择餐次">'+tabs+'</div>';
  const trained=today?trainingBeforeMeal(i):null;
  const guidance=trained?'<p class="meal-training">练后这餐 · '+escape(trained.name)+'已完成'+(trained.sets?' · '+escape(trained.sets)+' 组':'')+'</p>':'';
  const section=MealDiary.section(i);
  if(actual || !today){
    const edit=actual?'修改'+name+'记录':'补记'+name;
    return intro+'<article class="meal-detail panel meal-paper"><button class="meal-entry" type="button" aria-label="'+edit+'"'+MealDiary.action(i)+'>'+
      '<span class="meal-scribble">'+name+(actual?' · 已记':' · 未记')+'</span>'+bowlSketch()+
      '<strong>'+escape(actual || '这餐吃了什么？')+'</strong><span class="meal-edit">'+edit+'</span></button>'+
      guidance+'</article>'+section;
  }
  const j=foodIndex(i), food=foods[i][j], key=i+'-'+j;
  const record='<button type="button" class="button quiet record-meal"'+MealDiary.action(i)+'>记录实际用餐</button>';
  if(!food)return intro+'<article class="panel vspace"><h2>'+name+'暂无匹配餐品</h2><p>当前菜单没有同时符合预算和食材偏好的搭配。</p>'+record+'</article>'+section;
  const city=mealCities.includes(data.mealCity)?data.mealCity:'';
  const {partner,merchant}=mealShop(city,i,j);
  const cityButtons=mealCities.map(c=>button(c,'meal-city','compact quiet','data-city="'+c+'" aria-pressed="'+(city===c)+'"')).join('');
  const order=merchant?'<small>'+escape(city||'未分城市')+' · '+(merchant===partner?'门店菜单':'我的店铺链接')+' · '+escape(new URL(merchant.url).host)+'</small><a class="button primary" data-shop-order href="'+escape(merchant.url)+'" target="_blank" rel="noopener noreferrer">去'+escape(merchant.name)+'点餐</a>':
    (city?button('找附近外卖','meal-delivery','primary'):'');
  const [file,alt]=currentDish(i)||[];
  const image=file?'<img class="dish-photo" src="'+mediaSource(file)+'" alt="'+escape(alt)+'，搭配示意">':bowlSketch();
  const allergens=food.allergens.length?'<small class="muted">含 '+escape(food.allergens.join('、'))+'</small>':'';
  const swap=mealChoices(i).length>1?button('换一道','swap','quiet compact','data-meal="'+i+'"'):'';
  return intro+'<article class="meal-detail panel meal-suggestion">'+image+
    '<div class="vspace"><div class="meal-byline"><small>'+name+'搭配 · 示例 ¥'+food.price+'</small>'+swap+'</div>'+
    '<h2>'+escape(food.name)+'</h2>'+guidance+'<p class="ingredients">'+escape(food.ingredients.replace(/（[A-Za-z ,.-]+）/g,'').replace(/(\d+) 克/g,'$1\u00a0克'))+'</p>'+
    '<strong>'+escape(proteinLabel(food))+'</strong>'+allergens+
    '<div class="actions" aria-label="用餐城市"><span>用餐城市</span>'+cityButtons+'</div>'+order+
    '<div class="meal-buttons">'+record+(city?button(merchant?'管理店铺链接':'添加常点店铺','merchant','quiet','data-food="'+key+'"'):'')+
    (merchant&&city?button('找附近外卖','meal-delivery','quiet'):'')+'</div><small class="muted">分量和蛋白质按示例食材估算。实际配料、过敏原和价格请向门店确认。'+
    ' <a href="'+nutritionReference+'" target="_blank" rel="noopener noreferrer">营养数据来源</a></small></div></article>'+section;
}
function nativeCommunity() {
  return document.documentElement.dataset.fitnessCommunity || window.fitnessCommunitySurface || '';
}
function showFeed() {
  CommunityHub.ensure();
  const filter=post=>topic==='全部'||post.topic===topic;
  const grid=items=>'<div class="community-grid section-gap">'+items.filter(filter).map(postCard).join('')+'</div>';
  const remote=CommunityHub.rows;
  const embed=nativeCommunity();
  let compose=button('发笔记','post','primary');
  if(embed && !CommunityHub.ready)compose='';
  else if(embed==='draft')compose=button('编辑待发布手记','prepare-journal','primary');
  return head(CommunityHub.mineOnly?'我的发布':embed?'训练动态':'社区','',compose)+
    '<div class="tags">'+['全部','训练日常','饮食记录','动作笔记'].map(item=>button(item,'filter','compact quiet '+(item===topic?'active-chip':''),'data-topic="'+item+'" aria-pressed="'+(item===topic)+'"')).join('')+'</div>'+
    CommunityHub.info()+
    (CommunityHub.ready?(remote.filter(filter).length?grid(remote):'<p class="muted section-gap">'+(CommunityHub.mineOnly?'你还没有发布这个话题的笔记。':'这里还没有这个话题的社区笔记。')+'</p>'):'')+
    (CommunityHub.hasMore?button('更多社区笔记','community-more','quiet compact'):'')+
    (embed || CommunityHub.mineOnly?'':(data.posts.some(filter)?'<h2 class="section-gap">本机手记</h2>'+grid(data.posts):'')+
    '<h2 class="section-gap">示例手记</h2>'+grid(samplePosts));
}
function showProfile() {
  const totalSets=data.logs.reduce((sum,log)=>sum+log.sets,0);
  const summary=weekSummary();
  const latest=data.logs[0];
  const firstNote=data.posts[0];
  const snippet=firstNote?'<button type="button" class="home-shortcut" data-action="note" data-id="'+escape(firstNote.id)+'"><span class="shortcut-copy"><small>最近一篇手记</small><strong>'+escape(firstNote.title)+'</strong></span></button>':'';
  return head('我的')+
    '<section class="profile-summary panel"><div class="member-identity"><span class="member-avatar" aria-hidden="true">'+escape(Array.from(data.nickname||'我')[0])+'</span><div><small>我的训练手帐</small><h2>'+escape(data.nickname||'我的健身日历')+'</h2></div>'+
    button('改昵称','nickname','quiet compact edit-name')+'</div><div class="profile-week"><small>训练周历</small><h2>本周已练 '+summary.days+' 天</h2><p>计划 '+summary.planned+' 天 · '+(latest?'最近一次 '+escape(latest.name):'完成训练后会在日历上点亮当天')+'</p></div>'+week(false)+'</section>'+snippet+
    '<section class="panel vspace"><h2>训练记录</h2><div class="stats"><div class="stat"><b>'+data.logs.length+'</b><small>次训练</small></div><div class="stat"><b>'+totalSets+'</b><small>累计完成组数</small></div></div>'+
    (data.logs.length?'<div class="training-list">'+data.logs.map((log,i)=>'<button class="training-item" type="button" data-action="report" '+reportTarget(log,i)+'><span class="shortcut-copy"><strong>'+escape(log.name)+'</strong><small>'+escape(log.date)+' · '+log.sets+' 组</small></span><span class="menu-chevron" aria-hidden="true">›</span></button>').join('')+'</div>':'<p class="muted">完成第一场训练后，在这里回看报告。</p><a class="sample-report-link" href="#result?example=upper">先看一份示例报告</a>')+'</section>'+
    '<div id="all-local-clips"></div><div class="section-heading"><h2>个人设置</h2></div><button type="button" class="home-shortcut" data-action="body-profile"><span class="shortcut-copy"><strong>身体资料与高碳日</strong><small>管理身高、体重和饮食安排</small></span><span class="menu-chevron" aria-hidden="true">›</span></button><button type="button" class="home-shortcut" data-action="merchant"><span class="shortcut-icon">'+icon('meals')+'</span><span class="shortcut-copy"><strong>关联点餐商家</strong><small>为常吃的餐品添加店铺链接</small></span><span class="menu-chevron" aria-hidden="true">›</span></button>';
}

nav.station='工位摄像头';
nav['community-data']='社区数据';
nav['week-review']='每周复盘';
FitnessStation.readLink();
const views={today:showToday,train:showTrain,meals:showMeals,feed:showFeed,profile:showProfile,camera:FitnessCamera.view,station:FitnessStation.view,workout:FitnessWorkout.view,result:FitnessWorkout.result,'community-data':CommunityHub.accountView,'week-review':showWeekReview};
function syncCalendar(){
  const now=new Date(), nextKey=dayKey(now);
  if(nextKey===todayKey)return false;
  date=now;
  todayKey=nextKey;
  dayIndex=(now.getDay()+6)%7;
  activeDay=dayIndex;
  reviewWeek=0;
  if(MealDiary.isToday()){mealPicked=false;selectedMeal=nextMealSlot();}
  return true;
}
function refreshMealPeriod(){
  if(document.hidden || dialog.open || !['today','meals'].includes(page()))return;
  const period=mealAtThisHour();
  if(!syncCalendar() && lastMealPeriod===period)return;
  lastMealPeriod=period;
  if(!mealPicked && MealDiary.isToday())selectedMeal=nextMealSlot();
  render();
}
document.addEventListener('visibilitychange',refreshMealPeriod);
window.addEventListener('pageshow',refreshMealPeriod);
window.setInterval(refreshMealPeriod,60000);
function render() {
  syncCalendar();
  const current=page(), focused=['camera','station','workout','result','community-data','week-review'].includes(current);
  TrainingPhoto.checkWorkout(FitnessWorkout.id());
  document.body.dataset.screen=current;
  $('.sidebar').hidden=focused;
  $('.app-bar').hidden=focused;
  $('#bar-date').textContent=labelDate(dayIndex);
  $('#nav').innerHTML=navList();
  view.innerHTML=views[current]();
  document.title=nav[current]+' · 健身日历';
  if (current==='camera') FitnessCamera.mount();
  if (current==='station') FitnessStation.mount();
  if (current==='workout') FitnessWorkout.mount();
  if (current==='profile') FitnessClips.mount(document.getElementById('all-local-clips'),null);
  else if (current==='workout' || current==='result') FitnessWorkout.mountClips();
  else FitnessClips.release();
}

// A dialog's close event is queued. It can arrive after the same dialog
// has already opened another clip. Keep the new owner's listener armed.
function onDialogClose(owner,cleanup){
  function closed(){
    if(dialog.open && dialog.contains(owner))return;
    detach();
    cleanup();
  }
  function detach(){dialog.removeEventListener('close',closed);}
  dialog.addEventListener('close',closed);
  return detach;
}
function openDialog(title,content){
  dialog.innerHTML='<div class="panel-head"><h2 id="dialog-title">'+title+'</h2>'+button('关闭','close','compact quiet')+'</div>'+content;
  if(!dialog.open) dialog.showModal();
}
const select=(name,options,selected)=>'<select name="'+name+'">'+options.map(value=>'<option '+(value===selected?'selected':'')+'>'+escape(value)+'</option>').join('')+'</select>';
const form=(type,body,label)=>'<form class="form" data-form="'+type+'">'+body+'<button class="button primary" type="submit">'+label+'</button></form>';
function profileFields(profile={},carbDays=[],expanded=false){
  const metric=(label,key,min,max)=>'<label>'+label+'<input type="number" inputmode="decimal" name="'+key+'" step="0.1" min="'+min+'" max="'+max+'" value="'+escape(profile?.[key]??'')+'" placeholder="选填"></label>';
  const fields='<div class="plan-pair">'+metric('身高（厘米）','heightCM',80,250)+metric('体重（公斤）','weightKG',20,400)+'</div>'+
    '<fieldset class="week-choice"><legend>每周高碳日（选填）</legend><div class="planner-days">'+weekdays.map((d,i)=>'<label><input name="planCarb" aria-label="高碳日 周'+d+'" type="checkbox" value="'+i+'" '+(carbDays?.includes(i)?'checked':'')+'><span>'+d+'</span></label>').join('')+'</div></fieldset>'+
    '<small>身高和体重只保存在当前浏览器，留空可清除。高碳日同步到饮食偏好。</small>';
  return expanded?fields:'<details class="profile-fields"><summary>身体资料与高碳日（选填）</summary>'+fields+'</details>';
}
function readProfile(source){
  const bodyProfile={};
  for(const key of ['heightCM','weightKG'])if(source.get(key))bodyProfile[key]=Number(source.get(key));
  const carbDays=source.getAll('planCarb').map(Number).filter(i=>Number.isInteger(i)&&i>=0&&i<7);
  return {bodyProfile,carbDays};
}
function withProfile(state,{bodyProfile,carbDays}){
  return {...state,bodyProfile,dietPrefs:{budget:35,avoid:[],...state.dietPrefs,carbDays}};
}
function planDialog() {
  const fixedOptions=['休息','全身力量','上肢训练','下肢训练','胸部训练','肩部训练','背部训练','腿部训练','推训练','拉训练'];
  const days=weekdays.map((day,i)=>{
    return '<label>周'+day+
      '<span data-plan-fixed><input name="day'+i+'" list="plan-types" maxlength="24" value="'+escape(data.plan[i])+'" placeholder="例如 胸背训练"></span>'+
      '<span data-plan-cycle>'+select('cycle'+i,['训练','休息'],data.plan[i]==='休息'?'休息':'训练')+'</span></label>';
  }).join('');
  openDialog('编辑本周计划',form('plan','<label>安排方式'+
    select('mode',['固定星期','推拉腿轮转'],data.mode==='fixed'?'固定星期':'推拉腿轮转')+
    '</label><datalist id="plan-types">'+[...fixedOptions,'轻松活动'].map(x=>'<option value="'+x+'"></option>').join('')+'</datalist><p data-plan-cycle class="muted">选出训练日，按推、拉、腿的顺序安排训练。</p><div class="two">'+days+'</div>'+profileFields(data.bodyProfile,data.dietPrefs?.carbDays),'保存计划'));
  updatePlanFields();
}
function updatePlanFields() {
  const cycle=dialog.querySelector('[name="mode"]').value==='推拉腿轮转';
  for (const field of dialog.querySelectorAll('[data-plan-fixed]')) field.hidden=cycle;
  for (const field of dialog.querySelectorAll('[data-plan-cycle]')) field.hidden=!cycle;
}
// Browsing a different city must not change the delivery preference.
function shopDirectory(city, message=''){
  if(!readMealState()){alertText('无法读取店铺，请检查浏览器存储。');return;}
  if(!mealCities.includes(city))city=mealCities.includes(data.mealCity)?data.mealCity:mealCities[0];
  const entries=SavedShops.entries({data,city,foods});
  const tabs=mealCities.map(value=>button(value,'saved-city','quiet compact',
    'data-value="'+escape(value)+'" aria-pressed="'+(city===value)+'"')).join('');
  const preference=city===data.mealCity?'<small class="muted">当前用餐城市</small>':
    button('设为用餐城市','saved-use','quiet compact');
  let group=-2;
  const rows=entries.map((item,n)=>{
    const section=group===item.meal?'':'<h3>'+(mealNames[item.meal]||'已下架')+'</h3>';
    group=item.meal;
    const name=String(item.shop?.name||'未填写店名');
    const destination=item.destination?'<a data-saved-order href="'+escape(item.destination)+
      '" target="_blank" rel="noopener noreferrer" aria-label="打开'+escape(name)+'的点餐链接">'+
      escape(new URL(item.destination).host)+' ↗</a>':'<small class="saved-reason">'+escape(item.reason)+'</small>';
    return section+'<section data-saved-key="'+escape(item.key)+'" data-index="'+n+'"><div><strong>'+
      escape(item.food?.name||'原餐品已下架')+'</strong><span>'+escape(name)+'</span>'+destination+'</div>'+
      button(item.food?'编辑':'管理','saved-edit','quiet compact')+'</section>';
  }).join('');
  const empty='<p class="saved-empty">在'+escape(city)+'还没收藏过店铺。<br>从外卖 App 复制店铺或菜品的分享链接，就能把它存到对应的那一餐。</p>';
  const add=entries.filter(item=>item.food).length<foods.flat().length?button('添加店铺','saved-add','quiet compact'):'';
  openDialog('常点店铺','<div class="shop-book"><div class="shop-tabs">'+tabs+'</div>'+
    '<div class="shop-tools">'+preference+add+'</div><p role="status">'+escape(message)+'</p>'+
    (rows||empty)+'<p class="muted">链接只存在本机。下单前请向店家核对价格、配料和过敏原。</p></div>');
  dialog.querySelector('.shop-book').snapshot={city,entries,preference:data.mealCity};
  dialog.scrollTop=0;
}
window.addEventListener('storage',event=>{
  if(event.key!==null&&event.key!==storageKey)return;
  const book=dialog.open&&dialog.querySelector('.shop-book');
  if(!book)return; // Editors retain their original values for the comparison at save time.
  if(!readMealState()){
    book.querySelectorAll('[data-saved-order]').forEach(link=>link.removeAttribute('href'));
    book.querySelector('[role=status]').textContent='暂时无法读取店铺，请关闭后重试。';
    return;
  }
  const {city,entries,preference}=book.snapshot;
  const latest=SavedShops.entries({data,city,foods});
  if(preference===data.mealCity&&JSON.stringify(entries)===JSON.stringify(latest)&&
    !book.querySelector('[data-saved-order]:not([href])'))return;
  const top=dialog.scrollTop;
  shopDirectory(city,'其他页面更新了店铺或饮食偏好，请核对。');
  dialog.scrollTop=top;
});
function shopEditor({city,entries},item){
  const options=item?[]:foods.flatMap((list,i)=>list.map((food,j)=>({key:i+'-'+j,name:mealNames[i]+' · '+food.name})))
    .filter(option=>!entries.some(saved=>saved.key===option.key));
  const dish=item?'<strong>'+escape(item.food?.name||'原餐品已下架')+'</strong>':
    '<label>餐品<select name="food" required>'+options.map(o=>'<option value="'+o.key+'">'+escape(o.name)+'</option>').join('')+'</select></label>';
  const remove=item?button('移除链接','saved-remove','quiet compact'):'';
  const back=button('返回店铺','saved-back','quiet compact');
  const details=item&&!item.food?'<p>'+escape(item.shop?.name||'未填写店名')+' · 这道菜已从菜单移除。</p>':
    '<label>门店名称<input name="name" maxlength="60" required value="'+escape(item?.shop?.name||'')+'" placeholder="含分店名"></label>'+
    '<label>外卖分享文案或点餐链接<textarea name="url" rows="3" required placeholder="粘贴门店或菜品分享文字">'+escape(item?.shop?.url||'')+
    '</textarea></label><small id="shop-link-preview" role="status"></small>';
  const content=dish+details+'<p class="saved-reason" role="alert"></p>';
  openDialog(escape(city)+' · '+(item?'编辑店铺':'添加店铺'),'<div class="shop-editor">'+
    (item&&!item.food?content:form('saved-shop',content,'保存店铺'))+'<div class="shop-tools">'+back+remove+'</div></div>');
  dialog.querySelector('.shop-editor').snapshot={city,item};
  const field=dialog.querySelector('[name=url]');
  if(field){field.addEventListener('input',showShopLinkPreview);showShopLinkPreview();}
  dialog.scrollTop=0;
}
function writeSavedShop(source){
  const editor=dialog.querySelector('.shop-editor');
  const {city,item}=editor.snapshot;
  const error=message=>{editor.querySelector('[role=alert]').textContent=message;};
  let shop=null;
  if(source){
    const name=String(source.get('name')||'').trim(), url=sharedShopURL(String(source.get('url')||''));
    if(!name||name.length>60||!url)return error('请填写店名，并保留一个完整的 HTTPS 链接。');
    shop={name,url:url.href};
  }else if(!item||!confirm('移除'+city+'的这条店铺链接？用餐记录会保留。'))return;
  if(!readMealState())return error('无法读取最新记录，暂未修改。');
  const key=item?item.key:source.get('food');
  const next=SavedShops.replace({data,city,key,before:item?item.shop:null,shop,foods});
  if(!next)return error('店铺已更改，请返回店铺核对最新记录。');
  if(!persist(next,{archive:false}))return error('保存失败，请检查浏览器存储。');
  render();
  shopDirectory(city,shop?'已保存店铺':'已移除链接');
}
function handleSavedShop(action,trigger){
  if(action==='saved-shops')return shopDirectory();
  if(action==='saved-back')return shopDirectory(dialog.querySelector('.shop-editor').snapshot.city);
  if(action==='saved-remove')return writeSavedShop(null);
  const snapshot=dialog.querySelector('.shop-book').snapshot;
  if(action==='saved-city')return shopDirectory(trigger.dataset.value);
  if(action==='saved-use'){
    if(readMealState()&&persist({...data,mealCity:snapshot.city},{archive:false})){
      render();
      shopDirectory(snapshot.city,'已设为用餐城市');
    }else dialog.querySelector('.shop-book [role=status]').textContent='暂时无法更改用餐城市。';
  }
  if(action==='saved-add')shopEditor(snapshot,null);
  if(action==='saved-edit')shopEditor(snapshot,snapshot.entries[trigger.closest('[data-index]').dataset.index]);
}
function confirmDirectoryLink(event){
  const link=event.target.closest('[data-saved-order]');
  if(!link)return;
  const {city,entries}=link.closest('.shop-book').snapshot;
  const item=entries[link.closest('[data-index]').dataset.index];
  const current=readMealState()&&SavedShops.entries({data,city,foods}).find(entry=>entry.key===item.key);
  if(!current||current.destination!==link.href||current.shop?.name!==item.shop?.name){
    event.preventDefault();
    link.removeAttribute('href');
    shopDirectory(city,'店铺或饮食偏好有变动，请重新核对。');
  }
}
function merchantDialog(preselect){
  const choices=foods.flatMap((options,i)=>options.map((food,j)=>[i+'-'+j,mealNames[i]+' · '+escape(food.name)]));
  const key=choices.some(c=>c[0]===preselect)?preselect:choices[0][0];
  const city=mealCities.includes(data.mealCity)?data.mealCity:'';
  const selected=personalShop(city,key);
  openDialog('管理常点店铺',form('merchant','<label>用餐城市<select required id="match-city" name="city"><option value="">选择城市</option>'+mealCities.map(c=>'<option '+(c===city?'selected':'')+'>'+c+'</option>').join('')+'</select></label><label>餐品<select id="match-food" name="food">'+choices.map(item=>'<option value="'+item[0]+'" '+(item[0]===key?'selected':'')+'>'+item[1]+'</option>').join('')+'</select></label><label>门店名称<input name="name" required maxlength="60" value="'+escape(selected?.name)+'" placeholder="含分店名"></label><label>外卖分享文案或点餐链接<textarea name="url" rows="2" required placeholder="粘贴门店或菜品分享文字">'+escape(selected?.url)+'</textarea></label><small id="shop-link-preview" role="status"></small><p class="muted">这条链接保存在本机，只在所选城市和餐品下显示。</p>','保存商家链接'));
  const actions=document.createElement('div');
  actions.className='actions';
  actions.innerHTML=button('使用之前未分城市的链接','old-merchant','quiet')+button('移除我的链接','remove-merchant','quiet');
  const editor=dialog.querySelector('[data-form=merchant]');
  editor.append(actions);
  editor.originMeal=page()==='meals'?displayedMeal:null;
  dialog.querySelector('[name=url]').addEventListener('input',showShopLinkPreview);
  updateMerchantEditor();
}
function updateMerchantEditor(){
  const city=dialog.querySelector('#match-city').value, key=dialog.querySelector('#match-food').value;
  const selected=personalShop(city,key);
  dialog.querySelector('[data-form=merchant]').shopBefore=JSON.stringify([city,key,selected]);
  dialog.querySelector('[name=name]').value=selected?.name||'';
  dialog.querySelector('[name=url]').value=selected?.url||'';
  showShopLinkPreview();
  dialog.querySelector('[data-action=old-merchant]').hidden=!city||!!selected||!usableShop(personalShop('',key));
  dialog.querySelector('[data-action=remove-merchant]').hidden=!city||!selected;
}
function merchantUnchanged(city,key){
  const form=dialog.querySelector('[data-form=merchant]');
  const valid=readMealState() && form.shopBefore===JSON.stringify([city,key,personalShop(city,key)]) &&
    (!form.originMeal || form.originMeal===mealContext(selectedMeal));
  if(!valid){
    dialog.querySelector('#shop-link-preview').textContent='店铺或餐品已更改。请关闭后重新打开，核对最新信息。';
    form.querySelector('[type=submit]').disabled=true;
    form.querySelector('[data-action=remove-merchant]').disabled=true;
  }
  return valid;
}
async function prepareJournal(trigger) {
  const bridge=window.webkit?.messageHandlers?.communityDraft;
  if(!bridge || !CommunityHub.ready)return;
  trigger.disabled=true;
  try {
    const seed=await bridge.postMessage('prepare');
    if(page()!=='feed' || !CommunityHub.ready || dialog.open)return;
    postDialog(seed);
  } catch {alertText('本机手记暂时无法读取，请返回后重试。');}
  finally {trigger.disabled=false;}
}

const sampleWorkoutNote=samplePosts.find(item=>item.id==='sample-3');
function workoutJournal(log,example=false){
  if(!example&&(!log.id || !data.logs.includes(log) || nativeCommunity()))return '';
  const post=example?sampleWorkoutNote:data.posts.find(p=>p.workoutID===log.id);
  const pen='<svg viewBox="0 0 29 26" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 20.4l1.3-5L18 2q2-1.5 4 1t.4 3.5L8 19.8l-5 .6Zm12-15 4.4 4M3 24c7-1 16-2 23-1"/></svg>';
  return '<section class="report-journal">'+(post?
    '<button type="button" class="journal-leaf" '+(example?'data-action="sample-report-note"':'data-action="note" data-id="'+escape(post.id)+'"')+'>'+
      '<small>'+(example?'示例手记 · '+escape(post.name):'我的手记 · 本机')+'</small>'+photo(post)+
      '<strong>'+escape(post.title)+'</strong><span>'+escape(post.body)+'</span></button>':
    '<button type="button" class="journal-invite" data-action="write-workout-note">'+pen+'写训练手记<small>照片和文字先存本机</small></button>')+'</section>';
}

// A report note belongs to this browser. Community publishing uses a separate
// confirmation and an allow-list of public fields, never the originating log.
function editWorkoutNote(log,previous=null){
  if(!log?.id || nativeCommunity())return;
  postDialog(null,{id:log.id,previous:previous||null});
}

function saveWorkoutNote(binding,post){
  let latest;
  try {latest={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};}
  catch {return '读不到本机记录，请先保留这段文字。';}
  if(!Array.isArray(latest.posts)||!Array.isArray(latest.logs))return '读不到本机记录。';
  const found=latest.posts.find(p=>p.workoutID===binding.id)||null;
  if(JSON.stringify(found)!==JSON.stringify(binding.previous))return '手记在别处改过了。请保留文字，关闭后再核对。';
  if(post&&!latest.logs.some(item=>item.id===binding.id))return '找不到原训练，请先保留这段文字。';
  const posts=latest.posts.filter(item=>item!==found);
  if(post)posts.unshift({...post,workoutID:binding.id});
  if(!persist({...latest,posts},{archive:false}))return '空间不足或浏览器没能保存，请保留原文。';
  dialog.close();render();alertText(post?'手记已存到本机':'本机手记已删除');
  return '';
}

function postDialog(seed=null,local=null){
  const embedded=!!nativeCommunity();
  if(embedded && !CommunityHub.ready){alertText('请先连接社区。');return;}
  const visibility=local?'<small>仅保存在本机。要分享时，在社区的「本机手记」里单独发布。</small>':embedded?'<input type="hidden" name="audience" value="shared"><p class="muted">有社区访问权限的人可以看到发布的图文及昵称。</p>':
    CommunityHub.ready?'<label>谁可以看<select name="audience"><option value="local">仅本机</option><option value="shared">有社区访问权限的人</option></select></label>':'';
  const byline=embedded?'<label>社区昵称<input name="author" maxlength="16" required></label>':'';
  const workout=seed?.workout?'<label class="checkline"><input type="checkbox" name="includeWorkout"> 附上训练卡 · '+escape(seed.workout)+'</label>':'';
  const attachment=(seed?.jpeg||local?.previous?.image)?'<div class="journal-attachment"><img alt="手记中的照片"><button type="button" class="button quiet compact">移除这张照片</button></div>':'';
  const privacy=local?'':'<p class="muted">分享前，请裁掉未同意入镜的旁人。'+(CommunityHub.requiresReview?'社区投稿审核通过后公开。':'')+'</p>';
  openDialog(local?(local.previous?'编辑训练手记':'写训练手记'):'写训练笔记',form('post',byline+'<label>标题<input name="title" maxlength="46" required placeholder="一句话记录今天"></label>'+attachment+'<label>图片（可选）<input type="file" name="photo" accept="image/jpeg,image/png,image/webp"></label><label>正文<textarea name="body" maxlength="500" placeholder="今天练了什么，吃了什么？"></textarea></label>'+workout+'<label>话题'+select('topic',['训练日常','饮食记录','动作笔记'],'训练日常')+'</label>'+visibility+privacy+'<p hidden role="alert" class="post-error"></p>',embedded?'发布到社区':'保存到本机'));
  const editor=dialog.querySelector('form');
  editor.dataset.postId=local?.previous?.id || seed?.id || crypto.randomUUID();
  if(local){
    editor.localWorkout=local;
    const old=local.previous;
    editor.elements.title.placeholder='给这次训练起个小标题';
    editor.elements.body.placeholder='有什么想提醒下次的自己？';
    editor.elements.body.rows=3;
    editor.elements.title.value=old?.title||'';
    editor.elements.body.value=old?.body||'';
    editor.elements.topic.value=old?.topic||'训练日常';
    if(!old?.image)return;
  }
  if(embedded)editor.elements.author.value=data.nickname||'训练搭子';
  if(!local){
    if(!seed)return;
    editor.elements.body.value=seed.body||'';
    // A photo-only note must not put the optional training card in its public title.
    editor.elements.title.value=(seed.body?.trim()||'训练日常').split(/\r?\n/)[0].slice(0,46);
    editor.journalWorkout=seed.workout||'';
    if(!seed.jpeg)return;
  }
  const original=local?local.previous.image:'data:image/jpeg;base64,'+seed.jpeg;
  const attachmentView=editor.querySelector('.journal-attachment');
  attachmentView.querySelector('img').src=original;
  editor.journalPhoto=original;
  attachmentView.querySelector('button').onclick=()=>{
    editor.journalPhoto='';attachmentView.remove();
  };
  editor.elements.photo.addEventListener('change',()=>{
    attachmentView.hidden=!!editor.elements.photo.files.length;
  });
}
async function compressImage(file) {
  if(!file.size) return '';
  if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>16000000) throw Error('请选择不超过 16 MB 的 JPG、PNG 或 WebP 图片。');
  const bitmap=await createImageBitmap(file);
  try {
    const canvas=document.createElement('canvas');
    const scale=Math.min(1,900/Math.max(bitmap.width,bitmap.height));
    canvas.width=Math.max(1,Math.round(bitmap.width*scale));
    canvas.height=Math.max(1,Math.round(bitmap.height*scale));
    const ctx=canvas.getContext('2d');
    ctx.fillStyle='#252a23';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
    return canvas.toDataURL('image/jpeg',.76);
  } finally { bitmap.close(); }
}
function confirmShopLink(event){
  confirmDirectoryLink(event);
  if(event.target.closest('[data-shop-order]') && !checkMealContext())event.preventDefault();
}
document.addEventListener('auxclick',confirmShopLink);
document.addEventListener('click',event=>{
  confirmShopLink(event);
  const trigger=event.target.closest('[data-action]');
  if(!trigger) return;
  const {action}=trigger.dataset;
  const i=Number(trigger.dataset.meal);
  if(action.startsWith('saved-')){handleSavedShop(action,trigger);return;}
  if(action==='meal-tab'){mealPicked=true;selectedMeal=i;render();return;}
  if(action==='meal-today'){MealDiary.selectToday();mealPicked=false;selectedMeal=nextMealSlot();render();return;}
  if(page()==='meals' && ['meal-delivery','swap','merchant','meal-city'].includes(action) && !checkMealContext())return;
  if(action==='meal-delivery'){showMealDelivery();return;}
  if(action==='diet'){dietDialog();return;}
  if(action==='meal-city' && mealCities.includes(trigger.dataset.city)){
    if(persist({...data,mealCity:trigger.dataset.city})) render();return;
  }
  if(action==='meal-preview'){
    MealDiary.selectToday();
    mealOnArrival=i;
    return;
  }
  if(action==='exercise'){exerciseDialog(Number(trigger.dataset.exercise));return;}
  if(action==='movement-library'){openMovementLibrary();return;}
  if(action==='sample-report-note'){showNote(sampleWorkoutNote);return;}
  if(action==='note'){noteDialog(trigger.dataset.id);return;}
  if(action==='close'){dialog.close();return;}
  if(action==='day'){activeDay=Number(trigger.dataset.day);render();return;}
  if(action==='body-profile'){openDialog('身体资料与高碳日',form('body-profile',profileFields(data.bodyProfile,data.dietPrefs?.carbDays,true),'保存资料'));return;}
  if(action==='suggest-week'){WeekPlanner.show();return;}
  if(action==='revise-week'){WeekPlanner.show(true);return;}
  if(action==='adopt-week'){WeekPlanner.adopt();return;}
  if(action==='edit-dose'){WeekPlanner.editDay(activeDay);return;}
  if(action==='plan'){planDialog();return;}
  if(action==='workout'){FitnessWorkout.start(actualPlan(dayIndex));return;}
  if(action==='review-week'){
    const shift=Number(trigger.dataset.shift);
    if((shift===-1 && weekReview().earlier) || (shift===1 && reviewWeek<0)){
      reviewWeek+=shift;
      try {sessionStorage.setItem('fitness-review-week',JSON.stringify({current:dayKey(dateAt(0)),offset:reviewWeek}));} catch {}
      render();
    }
    return;
  }
  if(action==='report'){
    const id=trigger.dataset.logId;
    const log=id?data.logs.find(item=>item.id===id):data.logs[Number(trigger.dataset.index)];
    if(log)FitnessWorkout.showResult(log);
    else {render();alertText('这次训练已经移除。');}
    return;
  }
  if(action==='prepare-journal'){void prepareJournal(trigger);return;}
  if(action==='post'){postDialog();return;}
  if(action==='merchant'){merchantDialog(trigger.dataset.food);return;}
  if(action==='old-merchant'||action==='remove-merchant'){
    const city=dialog.querySelector('#match-city').value,key=dialog.querySelector('#match-food').value;
    if (!mealCities.includes(city) || !merchantUnchanged(city,key)) return;
    if(action==='old-merchant'){
      const old=personalShop('',key);
      if(usableShop(old)){
        dialog.querySelector('[name=name]').value=old.name;
        dialog.querySelector('[name=url]').value=old.url;
        showShopLinkPreview();
      }
      return;
    }
    const entries={...data.cityMerchants?.[city]};
    delete entries[key];
    if(persist({...data,cityMerchants:{...data.cityMerchants,[city]:entries}})){
      dialog.close();render();alertText('已移除'+city+'的这条链接');
    }
    return;
  }
  if(action==='nickname'){
    openDialog('编辑昵称',form('nickname','<label>手记上的称呼<input name="nickname" maxlength="16" placeholder="你想让大家怎么称呼你" value="'+escape(data.nickname||'')+'" required></label>','保存昵称'));
    return;
  }
  if(action==='filter'){topic=trigger.dataset.topic;render();return;}
  if(action==='guide'){
    const exercise=exercises[Number(trigger.dataset.exercise)];
    FitnessCamera.enterForWorkout(exercise.name);
    return;
  }
  if(action==='swap'){pickMeal(i);return;}
  if(action==='like'){
    const id=trigger.dataset.id;
    if(persist({...data,likes:{...data.likes,[id]:!data.likes[id]}})) render();
  }
  if(action==='postpone'){
    const planned=actualPlan(dayIndex);
    const next=Array.from({length:6-dayIndex},(_,k)=>dayIndex+k+1).find(index=>actualPlan(index)==='休息');
    if(planned==='休息'||next===undefined){alertText('本周没有可顺延的训练或空闲日期。');return;}
    if(persist({...data,dateDetails:{...data.dateDetails,[dayKey(dateAt(next))]:WeekPlanner.details(dayIndex)},overrides:{...data.overrides,[todayKey]:'休息',[dayKey(dateAt(next))]:planned}})){render();alertText('已顺延至'+labelDate(next));}
  }
});
document.addEventListener('change',event=>{
  const target=event.target;
  if(target.name==='audience')target.form.querySelector('[type=submit]').textContent=target.value==='shared'?'发布到社区':'保存到本机';
  if(target.name==='mode' && target.closest('[data-form="plan"]')) updatePlanFields();
  if(target.id==='match-food' || target.id==='match-city'){
    updateMerchantEditor();
  }
});
document.addEventListener('submit',async event=>{
  const kind=event.target.dataset.form;
  if(!kind) return;
  event.preventDefault();
  const source=new FormData(event.target);
  const commit=(next,message)=>{
    if(!persist(next)) return false;
    dialog.close();render();alertText(message);return true;
  };
  if(kind==='body-profile'){commit(withProfile(data,readProfile(source)),'资料已保存');return;}
  if(kind==='diet'){
    const budget=Number(source.get('budget'));
    if(!Number.isInteger(budget)||budget<10||budget>150)return;
    const carbDays=source.getAll('carbDay').map(Number).filter(n=>Number.isInteger(n)&&n>=0&&n<7);
    commit({...data,dietPrefs:{budget,avoid:source.getAll('avoid').filter(a=>avoidOptions.includes(a)),carbDays}},'饮食偏好已保存');return;
  }
  if(kind==='plan'){
    const mode=source.get('mode')==='固定星期'?'fixed':'rotation';
    const plan=weekdays.map((_,i)=>{
      const fixed=String(source.get('day'+i)||'').trim()||'休息';
      if(mode==='fixed') return fixed;
      if(source.get('cycle'+i)==='休息') return '休息';
      return fixed==='休息'?'全身力量':fixed;
    });
    const weekDetails=Object.fromEntries(Object.entries(data.weekDetails||{}).filter(([i,item])=>item?.title===plan[i] && mode==='fixed'));
    commit({...withProfile(data,readProfile(source)),plan,mode,weekDetails,dateDetails:{},overrides:{},rotation:mode===data.mode?data.rotation:0},'已保存训练计划');
  }
  if(kind==='nickname'){
    const nickname=String(source.get('nickname')||'').trim();
    if(!nickname){alertText('请先写下昵称。');return;}
    commit({...data,nickname},'昵称已保存');
    return;
  }
  if(kind==='saved-shop'){writeSavedShop(source);return;}
  if(kind==='merchant'){
    const url=sharedShopURL(String(source.get('url')||''));
    const name=String(source.get('name')).trim();
    if(!name||!url){alertText('请填写店名，并保留一个 HTTPS 点餐链接。');return;}
    const city=source.get('city'), key=source.get('food');
    if (!mealCities.includes(city)) {alertText('请选择用餐城市。');return;}
    if(!merchantUnchanged(city,key))return;
    commit({...data,mealCity:city,cityMerchants:{...data.cityMerchants,[city]:{...data.cityMerchants?.[city],[key]:{name,url:url.href}}}},'已保存'+city+'的店铺链接');
  }
  if(kind==='post'){
    const editor=event.target, title=String(source.get('title')).trim();
    const failure=editor.querySelector('.post-error');
    const showFailure=message=>{failure.hidden=false;failure.textContent=message;};
    failure.hidden=true;
    const text=String(source.get('body')).trim();
    const body=[text,source.has('includeWorkout')?editor.journalWorkout:''].filter(Boolean).join('\n');
    if(!title || (!body && !source.get('photo')?.size && !editor.journalPhoto)){showFailure('请填写标题，并添加文字、照片或训练卡。');return;}
    if(title.length>46 || body.length>500){showFailure('标题最多 46 字，正文和训练卡合计最多 500 字，请缩短后发布。');return;}
    const submit=event.target.querySelector('button[type="submit"]');
    submit.disabled=true;
    try {
      let file=source.get('photo');
      if(!file?.size && editor.journalPhoto && !editor.localWorkout){
        const raw=atob(editor.journalPhoto.split(',')[1]);
        file=new File([Uint8Array.from(raw,c=>c.charCodeAt(0))],'训练照片.jpg',{type:'image/jpeg'});
      }
      const image=editor.localWorkout && !file?.size ? editor.journalPhoto||'' : await compressImage(file);
      if(!dialog.open||!submit.isConnected) return;
      const post={id:event.target.dataset.postId,title,body,image,topic:source.get('topic'),name:'我',createdAt:new Date().toISOString()};
      if(editor.localWorkout){
        post.createdAt=editor.localWorkout.previous?.createdAt||post.createdAt;
        const error=saveWorkoutNote(editor.localWorkout,post);
        if(error)showFailure(error);
        return;
      }
      topic='全部';
      if(source.get('audience')==='shared'){
        const author=source.has('author')?String(source.get('author')).trim():undefined;
        if(source.has('author') && !author){showFailure('请填写社区昵称。');return;}
        const result=await CommunityHub.publish(post,author);
        if(author && author!==data.nickname)persist({...data,nickname:author});
        if(nativeCommunity()==='draft')document.documentElement.dataset.fitnessCommunity='feed';
        if(dialog.contains(submit))dialog.close();
        await CommunityHub.load(false,result.state==='pending'||CommunityHub.mineOnly);alertText(CommunityHub.publishMessage(result));
      } else {commit({...data,posts:[post,...data.posts]},'已保存到本机');}
    } catch(error){if(editor.isConnected)showFailure(error.message||'图片读取失败，请换一张试试。');}
    finally { submit.disabled=false; }
  }
});
window.addEventListener('hashchange',()=>{
  if(location.hash.startsWith('#pair/')){FitnessCamera.leave();FitnessStation.readLink();}
  if(page()!=='camera') FitnessCamera.leave();
  if(page()!=='station') FitnessStation.closeHost();
  if(page()==='community-data' && location.protocol!=='file:')void CommunityHub.readAccountData();
  if(page()==='meals'){
    MealDiary.selectToday();
    selectedMeal=mealOnArrival??nextMealSlot();
    mealPicked=false;
    lastMealPeriod=mealAtThisHour();
  }
  mealOnArrival=null;
  if(dialog.open)dialog.close();render();$('#main').scrollTop=0;
});
window.addEventListener('pagehide',FitnessCamera.leave);

if((data.scheduleConfigured||data.plannerPrefs) && !data.weeklySchedules?.[dayKey(dateAt(0))])persist(data);
render();
