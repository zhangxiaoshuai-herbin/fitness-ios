'use strict';

const CommunityHub = (() => {
  let status='idle', rows=[], next=null, pending=false, revision=0, mineOnly=false, canModerate=false, requiresReview=false, supportEmail='';
  const base='/api/community/';
  let account={state:'idle'};
  const erasePhrase='删除社区数据';
  const otherTabs=typeof BroadcastChannel==='function'?new BroadcastChannel('fitness-community-data'):null;
  const reviewLabel={pending:'待审核',removed:'已下架'};
  const reportReasons=['骚扰或攻击','隐私或肖像','危险内容','垃圾广告','其他'];
  async function api(path,method='GET',body,headers={}) {
    const res=await fetch(base+path,{method,credentials:'same-origin',cache:'no-store',
      headers:body?{...headers,'Content-Type':'application/json'}:headers,body:body?JSON.stringify(body):undefined,
      signal:AbortSignal.timeout(15000)});
    const json=await res.json().catch(()=>null);
    if (!res.ok || !json) {
      const error=new Error(json?.message||'社区暂时无法连接。');error.status=res.status;throw error;
    }
    return json;
  }
  function map(row) {
    return {id:'shared-'+row.id,serverID:row.id,name:row.author,topic:row.topic,title:row.title,body:row.body,
      image:row.hasPhoto&&row.state!=='removed'?base+'posts/'+row.id+'/photo':'',createdAt:new Date(row.created).toISOString(),
      shared:true,mine:!!row.mine,liked:!!row.liked,likes:row.likes,stateLabel:reviewLabel[row.state]||''};
  }
  async function load(more=false, scoped=mineOnly) {
    if (location.protocol==='file:') {status='offline';return;}
    if (pending && more) return;
    const version=++revision;
    pending=true;
    try {
      const query=new URLSearchParams();
      if(scoped)query.set('scope','mine');
      if(more && next)query.set('before',next);
      const json=await api('posts'+(query.size?'?'+query:''));
      if (version!==revision) return;
      const incoming=json.rows.map(map);
      rows=more?[...new Map([...rows,...incoming].map(p=>[p.id,p])).values()]:incoming;
      next=json.next;mineOnly=scoped;status='ready';
      canModerate=json.canModerate===true;
      requiresReview=json.requiresReview===true;
      supportEmail=json.supportEmail||'';
    } catch (err) {
      if (version!==revision) return;
      if(err.status===401) {rows=[];next=null;status='login';}
      else if(scoped!==mineOnly) alertText('切换失败，请重试。');
      else if(rows.length) alertText('未能刷新，当前显示上次读取的笔记。');
      else status='offline';
    } finally {
      if(version===revision){pending=false;if(page()==='feed')render();}
    }
  }
  function ensure(){if(status==='idle'&&!pending)void load();}
  function invalidateFeed(){
    ++revision;rows=[];next=null;pending=false;status='idle';
    if(page()==='feed'){if(dialog.open)dialog.close();render();}
  }
  if(otherTabs)otherTabs.onmessage=event=>{
    if(event.data!=='erased')return;
    invalidateFeed();
    if(page()==='community-data' && account.state!=='erasing')void readAccountData();
  };
  async function readAccountData(){
    if(account.state==='erasing')return;
    const reading={state:'reading'};
    account=reading;
    try {
      const data=await api('account/data');
      if(account===reading)account={state:'ready',data};
    } catch (error) {
      if(account===reading)account={state:error.status===401?'login':'failed'};
    }
    if(page()==='community-data')render();
  }
  function accountView(){
    const back=nativeCommunity()==='privacy'?'':'<a class="focus-back" href="#feed">‹ 返回社区</a>';
    let content='<p role="status">正在读取社区数据…</p>';
    if(location.protocol==='file:')content='<p>请打开在线预览并登录，查看社区数据。</p>';
    else if(account.state==='idle')void readAccountData();
    else if(account.state==='login')content='<p>登录后可查看自己的社区数据。</p><a class="button primary" target="_top" href="/signin-with-chatgpt?return_to=%2F%23community-data">登录</a>';
    else if(account.state==='failed')content='<p>暂时无法读取社区数据。</p>'+button('重试','community-account-retry','quiet');
    else if(account.state==='erasing')content='<p role="status">正在删除社区数据…</p>';
    else if(account.state==='erased')content='<p role="status">社区数据已删除。</p>'+button('重新查看数据','community-account-retry','quiet');
    else if(account.state==='ready'){
      const {posts,comments=0,likes,reports,blocks}=account.data;
      content='<div class="stats">'+[[posts,'篇笔记'],[comments,'条评论'],[likes,'个点赞'],[reports,'条举报'],[blocks,'位已屏蔽作者']].map(([count,label])=>
        '<div class="stat"><b>'+escape(count)+'</b><small>'+label+'</small></div>').join('')+'</div>'+
        '<p>发布总数包含已公开、待审核和已下架的笔记。</p>'+
        (posts+comments+likes+reports+blocks>0?button('删除社区数据','community-erase-open','quiet'):'<p>这个账号目前没有可删除的社区记录。</p>');
    }
    return '<section class="app-page">'+back+head('社区数据')+'<article class="panel vspace">'+content+
      '<p class="muted">本机训练、录像、手记与饮食偏好在设备上管理。ChatGPT 账号由其账号设置管理。</p></article></section>';
  }
  function confirmErasure(){
    openDialog('永久删除社区数据？','<form id="community-erase-form" class="form"><p>将永久删除这个账号发布的笔记、图片和评论，以及点赞、举报和屏蔽列表。</p>'+
      '<label>输入「'+erasePhrase+'」确认<input name="confirmation" autocomplete="off" required></label>'+
      '<button type="submit" class="button quiet" disabled>永久删除</button></form>');
    const form=dialog.querySelector('#community-erase-form'), submit=form.querySelector('button');
    form.oninput=()=>{submit.disabled=form.elements.confirmation.value.trim()!==erasePhrase;};
    form.onsubmit=async event=>{
      event.preventDefault();
      if(submit.disabled || form.elements.confirmation.value.trim()!==erasePhrase || account.state!=='ready')return;
      submit.disabled=true;
      dialog.close();
      const previous=account;
      account={state:'erasing'};
      render();
      try {
        await api('account/data','DELETE',undefined,{'X-Community-Confirmation':'erase','X-Community-Subject':previous.data.subject});
        invalidateFeed();
        account={state:'erased'};
        otherTabs?.postMessage('erased');
      } catch {
        account=previous;
        alertText('未能确认删除结果。请重新查看数据后再试。');
        await readAccountData();
      }
      if(page()==='community-data')render();
    };
  }
  function info(){
    if(status==='ready')return '<div class="actions">'+button(mineOnly?'返回全部动态':'我的发布','community-scope','compact quiet')+(mineOnly?button('收到的评论','community-inbox','compact quiet'):'')+button('刷新','community-refresh','compact quiet')+
      button('屏蔽管理','community-blocks','compact quiet')+'<a class="button compact quiet" href="#community-data">社区数据</a>'+
      (canModerate?button('社区审核','community-moderation','compact quiet'):'')+
      (supportEmail&&!nativeCommunity()?'<a class="button compact quiet" href="mailto:'+escape(supportEmail)+'">联系社区</a>':'')+'</div>'+
      (supportEmail&&nativeCommunity()?'<details class="community-contact"><summary>联系社区</summary><p>长按复制邮箱，写信时请遮住截图里的个人信息。</p><strong>'+escape(supportEmail)+'</strong></details>':'');
    if(status==='login')return '<p class="muted">登录后可查看和发布社区笔记。</p><a class="button quiet" target="_top" href="/signin-with-chatgpt?return_to=%2F%23feed">登录</a>';
    if(status==='offline')return '<p class="muted">'+(nativeCommunity()?'暂时无法读取社区动态。':'当前可保存和查看本机手记。')+'</p>'+
      (location.protocol==='file:'?'':button('重新连接社区','community-refresh','compact quiet'));
    return '<p class="muted" role="status">正在读取社区笔记…</p>';
  }
  function publicFields(post,author) {
    return {id:post.id,author:(author||'训练搭子').trim(),title:post.title,
      body:post.body,topic:post.topic,image:post.image||''};
  }
  async function publish(post,author) {
    if(post.image && post.image.length>506700) throw Error('图片过大，请选择更小的训练照片。');
    return api('posts','POST',publicFields(post,author||data.nickname));
  }
  // Keep the displayed fields with the actual button. A storage event can
  // replace data.posts between viewing a local photo and confirming a post.
  const reviewedNotes=new WeakMap();
  function stillReviewed(trigger,id){
    const seen=reviewedNotes.get(trigger);
    try{
      const saved=JSON.parse(localStorage.getItem(storageKey)||'{}');
      const latest=saved.posts?.find(p=>p.id===id);
      if(seen&&latest&&JSON.stringify(seen)===JSON.stringify(publicFields(latest,saved.nickname)))return seen;
    }catch{}
    openDialog('请重新核对手记','<p>本机内容有变化或暂时读不到。没有发布，请关闭后再查看。</p>');
    return null;
  }
  function toolsFor(post){
    if(post.sample||status!=='ready')return '';
    if(!post.shared) return button('发布到社区','community-publish','primary','data-id="'+escape(post.id)+'"');
    const id='data-id="'+escape(post.serverID)+'"';
    return post.mine?button('撤下笔记','community-delete','quiet',id):
      button('举报并隐藏','community-report','quiet',id)+button('屏蔽作者','community-block','quiet',id);
  }
  async function showInbox() {
    openDialog('收到的评论','<section class="vspace" data-inbox><div class="vspace" data-replies></div>'+
      '<p role="status" class="muted"></p><button type="button" class="button compact quiet" hidden>更早的评论</button></section>');
    const panel=dialog.querySelector('[data-inbox]'), list=panel.querySelector('[data-replies]');
    const notice=panel.querySelector('[role=status]'), more=panel.querySelector('button');
    let cursor=null;
    async function readPage(){
      more.disabled=true;
      notice.textContent='正在读取评论…';
      try {
        const page=await api('account/comments'+(cursor?'?'+new URLSearchParams({before:cursor}):''));
        if(!panel.isConnected || !dialog.open)return;
        for(const comment of page.rows){
          const when=new Date(comment.created).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'});
          list.insertAdjacentHTML('beforeend','<article class="panel vspace"><div class="panel-head"><strong>'+escape(comment.author)+
            '</strong><small>'+escape(when)+'</small></div><p>'+escape(comment.body)+'</p>'+
            button('查看原帖 · '+escape(comment.title),'community-inbox-note','compact quiet','data-id="'+escape(comment.postID)+'"')+'</article>');
        }
        cursor=page.next;
        notice.textContent=list.childElementCount?'':'有人评论你的训练笔记后，会出现在这里。';
        more.hidden=!cursor;
        more.textContent='更早的评论';
      }catch(err){
        notice.textContent=err.message;
        more.hidden=false;
        more.textContent='重新读取';
      }finally{more.disabled=false;}
    }
    more.onclick=readPage;
    await readPage();
  }
  function mountNote(post) {
    if(!post.shared){
      const publishButton=dialog.querySelector('[data-action=community-publish]');
      if(publishButton)reviewedNotes.set(publishButton,publicFields(post,data.nickname));
      return;
    }
    if(post.stateLabel || status!=='ready')return;
    const endpoint='posts/'+post.serverID+'/comments';
    const section=document.createElement('section');
    section.className='comment-thread vspace';
    section.innerHTML='<h3>评论</h3><p class="muted" role="status" data-comment-status>正在读取评论…</p>'+
      '<div class="vspace" data-comment-list></div><button type="button" class="button quiet compact" data-comment-more hidden>更早的评论</button>'+
      '<div class="panel vspace" data-comment-confirmation hidden></div>'+
      '<form class="form comment-form" hidden><label>评论昵称<input name="author" value="'+escape(data.nickname||'')+'" required maxlength="16"></label>'+
      '<label>写评论<textarea name="body" rows="2" required maxlength="240" placeholder="分享你的训练心得"></textarea></label>'+
      '<button type="submit" class="button primary compact">发送评论</button></form>';
    dialog.append(section);
    const list=section.querySelector('[data-comment-list]'),statusLine=section.querySelector('[data-comment-status]');
    const more=section.querySelector('[data-comment-more]'),form=section.querySelector('form');
    const confirmBox=section.querySelector('[data-comment-confirmation]');
    let comments=[],cursor=null,version=0,draft;
    const actions={delete:'删除评论',report:'举报评论',block:'屏蔽评论作者'};
    const descriptions={delete:'删除后，这条评论会从帖子中移除。',report:'提交后会隐藏这条评论，并将举报交给社区管理。',block:'屏蔽后，该作者的笔记和评论会隐藏。'};

    function draw() {
      list.innerHTML=comments.map(comment=>{
        const attrs=' data-id="'+escape(comment.id)+'"';
        const options=comment.mine?['delete']:['report','block'];
        const when=new Date(comment.created).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'});
        return '<article class="comment-card vspace"><div class="panel-head"><strong>'+escape(comment.author)+'</strong>'+
          '<small>'+escape(reviewLabel[comment.state]||when)+'</small></div><p>'+escape(comment.body)+'</p>'+
          '<details><summary>操作</summary><div class="actions">'+options.map(action=>
            '<button type="button" class="button compact quiet" data-comment-op="'+action+'"'+attrs+'>'+actions[action]+'</button>').join('')+
          '</div></details></article>';
      }).join('');
      more.hidden=!cursor;
    }

    async function read(append=false,message='') {
      const current=++version;
      more.disabled=true;
      try {
        const query=append && cursor?'?'+new URLSearchParams({before:cursor}):'';
        const page=await api(endpoint+query);
        if(!section.isConnected || !dialog.open || current!==version)return;
        comments=append?[...new Map([...comments,...page.rows].map(row=>[row.id,row])).values()]:page.rows;
        cursor=page.next;
        draw();
        form.hidden=false;
        statusLine.textContent=message || (comments.length?'':'还没有评论。');
      } catch(error) {
        if(section.isConnected && dialog.open && current===version){
          if(error.status===404){form.hidden=true;list.replaceChildren();more.hidden=true;}
          statusLine.textContent=error.message;
        }
      } finally { if(current===version)more.disabled=false; }
    }
    more.onclick=()=>void read(true);
    form.onsubmit=async event=>{
      event.preventDefault();
      const send=form.querySelector('[type=submit]');
      if(send.disabled)return;
      const author=form.elements.author.value.trim(),body=form.elements.body.value.trim();
      if(!author||!body){statusLine.textContent='请填写昵称和评论。';return;}
      if(!draft||draft.author!==author||draft.body!==body)draft={id:crypto.randomUUID(),author,body};
      send.disabled=true;
      try {
        const result=await api(endpoint,'POST',draft);
        if(!section.isConnected)return;
        form.elements.body.value='';
        draft=undefined;
        await read(false,result.state==='pending'?'评论已提交审核。':'评论已发送。');
      } catch(error) { if(section.isConnected)statusLine.textContent=error.message; }
      finally {send.disabled=false;}
    };
    list.onclick=event=>{
      const trigger=event.target.closest('[data-comment-op]');
      if(!trigger)return;
      const {id,commentOp:action}=trigger.dataset;
      if(!Object.hasOwn(actions,action))return;
      confirmBox.hidden=false;
      const reason=action==='report'?'<label>举报原因<select>'+reportReasons.map(value=>'<option>'+value+'</option>').join('')+'</select></label>':'';
      confirmBox.innerHTML='<p>'+descriptions[action]+'</p>'+reason+
        '<div class="actions"><button type="button" class="button primary compact">确认'+actions[action]+'</button>'+
        '<button type="button" class="button quiet compact">取消</button></div>';
      const [confirm,cancel]=confirmBox.querySelectorAll('button');
      cancel.onclick=()=>{confirmBox.hidden=true;trigger.focus();};
      confirm.onclick=async()=>{
        if(confirm.disabled)return;
        confirm.disabled=true;
        const query=action==='report'?'?'+new URLSearchParams({reason:confirmBox.querySelector('select').value}):'';
        try {
          await api(endpoint+'/'+id+(action==='delete'?'':'/'+action)+query,action==='delete'?'DELETE':'POST');
          if(!section.isConnected)return;
          confirmBox.hidden=true;
          await read(false,{delete:'评论已删除。',report:'已举报并隐藏评论。',block:'已屏蔽评论作者。'}[action]);
          if(action==='block')await load();
        } catch(error) {
          if(section.isConnected && error.status===404){
            confirmBox.hidden=true;
            await read(false,'这条评论已不可见。');
          } else if(section.isConnected)statusLine.textContent=error.message;
        }
        finally {confirm.disabled=false;}
      };
      confirm.focus();
    };
    void read();
  }
  async function showBlocks(){
    const {rows:blocks}=await api('blocks');
    openDialog('已屏蔽的作者',blocks.length?blocks.map(b=>'<div class="profile-row"><span>'+escape(b.name)+'</span>'+
      button('解除屏蔽','community-unblock','quiet compact','data-id="'+escape(b.id)+'"')+'</div>').join(''):'<p>还没有屏蔽作者。</p>');
  }
  const publishMessage=post=>post?.state==='pending'?'已提交，审核通过后公开':'已发布到社区';
  async function showModeration(){
    const [{rows:queue},{rows:comments}]=await Promise.all([api('moderation'),api('moderation/comments')]);
    const items=[
      ...queue.map(row=>({...row,kind:'post'})),
      ...comments.map(row=>({...row,kind:'comment'}))
    ];
    openDialog('社区审核',
      '<div class="actions">'+button('刷新审核列表','community-moderation','quiet compact')+'</div>'+
      (items.length?'<div class="vspace">'+items.map(p=>{
        const comment=p.kind==='comment', type=comment?'评论':'笔记';
        const attrs='data-id="'+escape(p.id)+'" data-revision="'+escape(p.revision)+'" data-kind="'+p.kind+'"';
        return '<article class="panel vspace"><strong>'+escape(p.title)+'</strong><small>'+escape(p.author)+' · '+
          type+' · '+(p.state==='pending'?'待发布':'收到 '+p.reports+' 条举报 · '+escape(p.reasons))+'</small>'+
          '<p>'+escape(p.body)+'</p>'+(p.hasPhoto?'<div class="journal-attachment"><img loading="lazy" src="'+base+'moderation/'+escape(p.id)+'/photo" alt="待审核笔记图片"></div>':'')+
          '<div class="actions">'+button(p.state==='pending'?(comment?'通过评论':'通过发布'):'保留'+type,'community-review-published','quiet compact',attrs)+
          button(p.state==='pending'?(comment?'驳回评论':'驳回投稿'):'下架'+type,'community-review-removed','quiet compact',attrs)+'</div></article>';
      }).join('')+'</div>':'<p>目前没有待审内容或待处理举报。</p>'));
  }
  document.addEventListener('click',async event=>{
    const trigger=event.target.closest('[data-action^="community-"]');
    if(!trigger)return;
    const id=trigger.dataset.id,action=trigger.dataset.action.slice(10);
    trigger.disabled=true;
    try {
      if(action==='refresh'||action==='more') {await load(action==='more');return;}
      if(action==='account-retry'){await readAccountData();return;}
      if(action==='erase-open'){confirmErasure();return;}
      if(action==='scope'){await load(false,!mineOnly);return;}
      if(action==='inbox'){await showInbox();return;}
      if(action==='inbox-note'){
        try{
          const row=await api('posts/'+id);
          if(trigger.isConnected && dialog.open)showNote(map(row),button('返回收到的评论','community-inbox','compact quiet'));
        }catch(err){
          if(!trigger.isConnected || !dialog.open)return;
          if(err.status!==404)throw err;
          await showInbox();
          alertText('原帖已不可见，评论列表已刷新。');
        }
        return;
      }
      if(action==='moderation'){await showModeration();return;}
      if(action==='review-removed'){
        const comment=trigger.dataset.kind==='comment';
        openDialog(comment?'确认处理这条评论？':'确认处理这篇笔记？',
          '<p>'+(comment?'处理后，这条评论将从帖子中隐藏。':'处理后，这篇笔记和图片将从社区隐藏。')+'</p>'+
          button('确认驳回或下架','community-confirm-removed','primary','data-id="'+escape(id)+'" data-revision="'+escape(trigger.dataset.revision)+'" data-kind="'+(comment?'comment':'post')+'"')+
          button('返回审核列表','community-moderation','quiet'));
        return;
      }
      if(action==='review-published'||action==='confirm-removed'){
        const query=new URLSearchParams({decision:action==='review-published'?'published':'removed',revision:trigger.dataset.revision});
        const path=trigger.dataset.kind==='comment'?'moderation/comments/':'moderation/';
        try{await api(path+id+'?'+query,'POST');}
        catch(err){if(err.status!==409)throw err;await showModeration();alertText(err.message);return;}
        await load();await showModeration();alertText('审核结果已保存');return;
      }
      if(action==='blocks'){await showBlocks();return;}
      if(action==='unblock'){await api('blocks/'+id,'DELETE');await load();await showBlocks();return;}
      if(action==='publish'){
        const seen=stillReviewed(trigger,id);
        if(!seen)return;
        openDialog('发布这篇笔记？','<article class="note-detail vspace"><small>'+escape(seen.author)+' · '+escape(seen.topic)+'</small>'+
          '<strong>'+escape(seen.title)+'</strong>'+photo(seen)+'<p>'+escape(seen.body)+'</p></article>'+
          '<p>'+(requiresReview?'审核通过后，社区用户可以看到以上内容。':'社区用户可以看到以上内容。')+'请先裁掉未同意入镜的旁人。</p>'+
          button('确认发布','community-confirm-publish','primary','data-id="'+escape(id)+'"'));
        reviewedNotes.set(dialog.querySelector('[data-action=community-confirm-publish]'),seen);
        return;
      }
      if(action==='confirm-publish'){
        const seen=stillReviewed(trigger,id);
        if(!seen)return;
        const result=await publish(seen,seen.author);
        if(dialog.contains(trigger))dialog.close();
        await load(false,result.state==='pending'||mineOnly);alertText(publishMessage(result));return;
      }
      if(action==='like'){
        const row=rows.find(p=>p.serverID===id);if(!row)return;
        await api('posts/'+id+'/like',row.liked?'DELETE':'PUT');
        row.likes+=row.liked?-1:1;row.liked=!row.liked;render();return;
      }
      const labels={delete:'撤下后，其他人将无法再看到社区里的这篇笔记。',report:'提交后会隐藏这篇笔记，并将举报记录交给社区管理。',block:'将隐藏这位作者的笔记，可以在屏蔽管理里恢复。'};
      if(labels[action]){
        const reason=action==='report'?'<label>举报原因<select id="report-reason">'+reportReasons.map(v=>'<option>'+v+'</option>').join('')+'</select></label>':'';
        openDialog('确认操作','<p>'+labels[action]+'</p>'+reason+button('确认','community-confirm-'+action,'primary','data-id="'+escape(id)+'"'));return;
      }
      const op=action.replace('confirm-','');
      if(labels[op]){
        const query=op==='report'?'?'+new URLSearchParams({reason:dialog.querySelector('#report-reason').value}):'';
        await api('posts/'+id+(op==='delete'?'':'/'+op)+query,op==='delete'?'DELETE':'POST');
        dialog.close();await load();alertText(op==='delete'?'已撤下社区笔记':op==='report'?'已举报并隐藏':'已屏蔽作者');
      }
    } catch(err){alertText(err.message||'操作未完成，请重试。');}
    finally{trigger.disabled=false;}
  });
  return {ensure,load,info,publish,publishMessage,toolsFor,mountNote,accountView,readAccountData,get requiresReview(){return requiresReview;},get ready(){return status==='ready';},get mineOnly(){return mineOnly;},
    get rows(){return rows;},get hasMore(){return !!next;}};
})();
