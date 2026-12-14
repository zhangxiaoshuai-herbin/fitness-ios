const topics = new Set(['训练日常', '饮食记录', '动作笔记']);
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const noCache = {'Cache-Control':'no-store', 'X-Content-Type-Options':'nosniff'};
const send = (value, status = 200) => Response.json(value, {status, headers:noCache});
const clean = (v, max) => typeof v === 'string' && v.trim().length <= max ? v.trim() : '';
const reportReasons = new Set(['骚扰或攻击', '隐私或肖像', '危险内容', '垃圾广告', '其他']);
const visible = `NOT EXISTS (SELECT 1 FROM community_block b WHERE b.viewer=?1 AND b.author=p.owner)
    AND NOT EXISTS (SELECT 1 FROM community_report r WHERE r.viewer=?1 AND r.post=p.id)`;

async function readCommunityJSON(request, limit) {
    const chunks = [];
    let size = 0;
    const reader = request.body?.getReader();
    if (!reader) return null;
    while (true) {
        const {value, done} = await reader.read();
        if (done) break;
        if ((size += value.length) > limit) { await reader.cancel(); return null; }
        chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
    try { return JSON.parse(new TextDecoder().decode(bytes)); }
    catch { return null; }
}

async function readPost(request) {
    try {
        const v = await readCommunityJSON(request,520000);
        if (!v || !uuid.test(v.id) || !topics.has(v.topic)) return null;
        const title = clean(v.title,46), body = clean(v.body,500), author = clean(v.author,16);
        if (!title || !author || typeof v.body !== 'string' || v.body.trim().length > 500 || (!body && !v.image)) return null;
        let photo = null;
        if (v.image) {
            const match = typeof v.image === 'string' && /^data:image\/jpeg;base64,([A-Za-z0-9+/=]+)$/.exec(v.image);
            if (!match) return null;
            const raw = Uint8Array.from(atob(match[1]), c=>c.charCodeAt(0));
            if (raw.length < 4 || raw.length > 380000 || raw[0] !== 255 || raw[1] !== 216 ||
                raw.at(-2) !== 255 || raw.at(-1) !== 217) return null;
            photo = raw.buffer;
        }
        return {id:v.id, topic:v.topic, author, title, body, photo};
    } catch { return null; }
}

const commentThreadVisible = `p.state='published' AND ${visible}
    AND NOT EXISTS (SELECT 1 FROM community_block b WHERE b.viewer=p.owner AND b.author=?1)`;
const visibleComment = `NOT EXISTS (SELECT 1 FROM community_block b
        WHERE (b.viewer=?1 AND b.author=c.owner) OR (b.viewer=c.owner AND b.author=?1))
    AND NOT EXISTS (SELECT 1 FROM community_comment_report r WHERE r.viewer=?1 AND r.comment=c.id)`;

const postSelect = `SELECT p.id,p.author,p.topic,p.title,p.body,p.created,p.state,
            p.owner=?1 AS mine,p.photo IS NOT NULL AS hasPhoto,
            EXISTS(SELECT 1 FROM community_like l WHERE l.post=p.id AND l.viewer=?1) AS liked,
            (SELECT count(*) FROM community_like l WHERE l.post=p.id) AS likes
            FROM community_post p`;

async function commentThread(request, db, actor, post, tail, requiresReview, canReview) {
    const [id,action] = tail;
    const url = new URL(request.url);
    if ((id !== undefined && !uuid.test(id)) || tail.length>2) return send({},404);
    const parent = await db.prepare(`SELECT 1 FROM community_post p WHERE p.id=?2 AND ${commentThreadVisible}`)
        .bind(actor,post).first();
    if (!parent) return send({message:'这篇笔记的评论已不可见。'},404);
    if (!id && request.method==='GET') {
        const cursor = url.searchParams.get('before');
        let time = Number.MAX_SAFE_INTEGER, lastID = '';
        if (cursor) {
            const parts=cursor.split('_');
            time=Number(parts[0]);lastID=parts[1];
            if (parts.length!==2 || !Number.isSafeInteger(time) || time<=0 || !uuid.test(lastID)) return send({},400);
        }
        const {results} = await db.prepare(`SELECT c.id,c.author,c.body,c.created,c.state,c.owner=?1 AS mine
            FROM community_comment c JOIN community_post p ON p.id=c.post
            WHERE p.id=?2 AND ${commentThreadVisible} AND (c.state='published' OR c.owner=?1) AND ${visibleComment}
            AND (c.created<?3 OR (c.created=?3 AND c.id<?4))
            ORDER BY c.created DESC,c.id DESC LIMIT 21`).bind(actor,post,time,lastID).all();
        const rows=results.slice(0,20), last=rows.at(-1);
        return send({rows,next:results.length>20 ? last.created+'_'+last.id:null,requiresReview});
    }
    if (!id && request.method==='POST') {
        if (requiresReview && !canReview) return send({message:'社区暂未开放评论。'},503);
        if (!request.headers.get('content-type')?.startsWith('application/json')) return send({},415);
        const value=await readCommunityJSON(request,4096);
        const author=clean(value?.author,16),body=clean(value?.body,240);
        if (!uuid.test(value?.id) || !author || !body) return send({message:'请填写昵称和 1 至 240 字的评论。'},400);
        await db.prepare(`INSERT INTO community_comment(id,post,owner,author,body,created,state)
            SELECT ?3,p.id,?1,?4,?5,?6,?7 FROM community_post p WHERE p.id=?2 AND ${commentThreadVisible}
            ON CONFLICT(id) DO NOTHING`).bind(actor,post,value.id,author,body,Date.now(),requiresReview?'pending':'published').run();
        const saved=await db.prepare(`SELECT c.id,c.state FROM community_comment c JOIN community_post p ON p.id=c.post
            WHERE p.id=?2 AND ${commentThreadVisible} AND c.id=?3 AND c.owner=?1 AND c.author=?4 AND c.body=?5 AND c.state!='removed'`)
            .bind(actor,post,value.id,author,body).first();
        return saved ? send(saved,201):send({message:'评论未能保存，请刷新这篇笔记后重试。'},409);
    }
    if (!id) return send({},405);
    const comment=await db.prepare(`SELECT c.owner,c.state FROM community_comment c JOIN community_post p ON p.id=c.post
        WHERE p.id=?2 AND ${commentThreadVisible} AND c.id=?3 AND (c.state='published' OR c.owner=?1) AND ${visibleComment}`)
        .bind(actor,post,id).first();
    if (!comment) return send({},404);
    if (!action && request.method==='DELETE') {
        if (comment.owner!==actor) return send({},403);
        await db.prepare('DELETE FROM community_comment WHERE id=? AND post=? AND owner=?').bind(id,post,actor).run();
    } else if (action==='report' && request.method==='POST' && comment.state==='published' && comment.owner!==actor) {
        const reason=url.searchParams.get('reason')??'其他';
        if (!reportReasons.has(reason)) return send({},400);
        await db.prepare(`INSERT OR IGNORE INTO community_comment_report(comment,viewer,created,reason)
            SELECT c.id,?1,?4,?5 FROM community_comment c JOIN community_post p ON p.id=c.post
            WHERE p.id=?2 AND ${commentThreadVisible} AND c.id=?3 AND c.state='published' AND c.owner!=?1 AND ${visibleComment}`)
            .bind(actor,post,id,Date.now(),reason).run();
    } else if (action==='block' && request.method==='POST' && comment.state==='published' && comment.owner!==actor) {
        await db.prepare('INSERT OR IGNORE INTO community_block(viewer,author) VALUES(?,?)').bind(actor,comment.owner).run();
    } else { return send({},405); }
    return send({ok:true});
}

async function commentModeration(request, db, actor, tail) {
    if (tail.length===0 && request.method==='GET') {
        const {results}=await db.prepare(`SELECT c.id,c.author,c.body,c.created,c.state,c.review_revision AS revision,
            p.title,count(r.comment) AS reports,group_concat(DISTINCT r.reason) AS reasons
            FROM community_comment c JOIN community_post p ON p.id=c.post
            LEFT JOIN community_comment_report r ON r.comment=c.id AND r.resolved=0
            WHERE p.state='published' AND c.state IN ('pending','published') GROUP BY c.id
            HAVING c.state='pending' OR count(r.comment)>0
            ORDER BY c.created,c.id LIMIT 25`).bind().all();
        return send({rows:results});
    }
    const [id]=tail;
    if (tail.length!==1 || !uuid.test(id) || request.method!=='POST') return send({},404);
    const params=new URL(request.url).searchParams;
    const decision=params.get('decision'),revision=params.get('revision');
    if (!['published','removed'].includes(decision) || !/^\d{1,12}$/.test(revision??'')) return send({},400);
    const result=await db.prepare(`UPDATE community_comment SET state=?,reviewed_by=?,reviewed_at=?,review_revision=review_revision+1
        WHERE id=? AND review_revision=? AND EXISTS (SELECT 1 FROM community_post p WHERE p.id=community_comment.post AND p.state='published')
        AND (state='pending' OR (state='published' AND
            EXISTS (SELECT 1 FROM community_comment_report r WHERE r.comment=community_comment.id AND r.resolved=0)))`)
        .bind(decision,actor,Date.now(),id,Number(revision)).run();
    return (result.meta?.changes??result.changes)===1 ? send({ok:true}):send({message:'评论已处理或帖子已撤下，请刷新审核列表。'},409);
}

async function moderation(request, env, actor, allowed, route) {
    if (!allowed) return send({},403);
    const db = env.DB;
    if (route[1]==='comments') return commentModeration(request,db,actor,route.slice(2));
    const [,id,action] = route;
    if (route.length===1 && request.method==='GET') {
        const {results} = await db.prepare(`SELECT p.id,p.author,p.title,p.body,p.created,p.state,p.review_revision AS revision,
            p.photo IS NOT NULL AS hasPhoto, count(r.post) AS reports,
            group_concat(DISTINCT r.reason) AS reasons
            FROM community_post p LEFT JOIN community_report r ON r.post=p.id AND r.resolved=0
            WHERE p.state IN ('pending','published') GROUP BY p.id
            HAVING p.state='pending' OR count(r.post)>0
            ORDER BY p.created,p.id LIMIT 25`).bind().all();
        return send({rows:results});
    }
    if (!id || !uuid.test(id) || route.length>3) return send({},404);
    if (action==='photo' && request.method==='GET') {
        return photoResponse(await db.prepare("SELECT photo FROM community_post WHERE id=? AND state IN ('pending','published')").bind(id).first('photo'));
    }
    if (action || request.method!=='POST') return send({},405);
    const params = new URL(request.url).searchParams;
    const decision = params.get('decision'), rawRevision = params.get('revision');
    if (!['published','removed'].includes(decision) || !/^\d{1,12}$/.test(rawRevision ?? '')) return send({},400);
    const result = await db.prepare(`UPDATE community_post
        SET state=?,reviewed_by=?,reviewed_at=?,review_revision=review_revision+1
        WHERE id=? AND review_revision=? AND (state='pending' OR (state='published' AND
            EXISTS (SELECT 1 FROM community_report r WHERE r.post=community_post.id AND r.resolved=0)))`)
        .bind(decision,actor,Date.now(),id,Number(rawRevision)).run();
    return (result.meta?.changes ?? result.changes)===1 ? send({ok:true}) : send({message:'笔记已处理或已撤下，请刷新审核列表。'},409);
}

function photoResponse(bytes) {
    return bytes ? new Response(Array.isArray(bytes)?new Uint8Array(bytes):bytes,
        {headers:{...noCache,'Content-Type':'image/jpeg'}}) : send({},404);
}

async function communityAccountData(request, db, actor) {
    if (request.method === 'GET') {
        const counts = await db.prepare(`SELECT
            (SELECT count(*) FROM community_post WHERE owner=?1) AS posts,
            (SELECT count(*) FROM community_comment WHERE owner=?1) AS comments,
            (SELECT count(*) FROM community_like WHERE viewer=?1) AS likes,
            (SELECT count(*) FROM community_report WHERE viewer=?1)
                + (SELECT count(*) FROM community_comment_report WHERE viewer=?1) AS reports,
            (SELECT count(*) FROM community_block WHERE viewer=?1) AS blocks`).bind(actor).first();
        return send({...counts,subject:actor});
    }
    if (request.method !== 'DELETE') return send({},405);
    if (request.headers.get('x-community-confirmation') !== 'erase') {
        return send({message:'请先确认永久删除社区数据。'},400);
    }
    if (request.headers.get('x-community-subject') !== actor) {
        return send({message:'当前登录账号已变更。请刷新社区数据。'},409);
    }
    await db.batch([
        // Invalidate a moderator's open card if it included a withdrawn report.
        db.prepare(`UPDATE community_post SET review_revision=review_revision+1 WHERE id IN
            (SELECT post FROM community_report WHERE viewer=? AND resolved=0)`).bind(actor),
        db.prepare(`UPDATE community_comment SET review_revision=review_revision+1 WHERE id IN
            (SELECT comment FROM community_comment_report WHERE viewer=? AND resolved=0)`).bind(actor),
        db.prepare('DELETE FROM community_like WHERE viewer=?').bind(actor),
        db.prepare('DELETE FROM community_report WHERE viewer=?').bind(actor),
        db.prepare('DELETE FROM community_comment_report WHERE viewer=?').bind(actor),
        db.prepare('DELETE FROM community_block WHERE viewer=?').bind(actor),
        db.prepare('UPDATE community_post SET reviewed_by=NULL WHERE reviewed_by=?').bind(actor),
        db.prepare('UPDATE community_comment SET reviewed_by=NULL WHERE reviewed_by=?').bind(actor),
        db.prepare('DELETE FROM community_comment WHERE owner=?').bind(actor),
        db.prepare('DELETE FROM community_post WHERE owner=?').bind(actor)
    ]);
    return send({ok:true});
}

export async function community(request, env) {
    const url = new URL(request.url);
    const actor = request.headers.get('oai-authenticated-user-id');
    if (!actor) return send({message:'登录后可进入社区。'},401);
    if (request.method !== 'GET' && request.headers.get('origin') !== url.origin) {
        return send({message:'请从本站操作。'},403);
    }
    const db = env.DB;
    const route = url.pathname.replace(/^\/api\/community\/?/,'').split('/');
    if (route.length===1 && route[0]==='account' && request.method==='GET') return send({id:actor});
    if (route.length===2 && route[0]==='account' && route[1]==='data') return communityAccountData(request,db,actor);
    if (route.length===2 && route[0]==='account' && route[1]==='comments' && request.method==='GET') {
        const cursor=url.searchParams.get('before');
        let time=Number.MAX_SAFE_INTEGER, lastID='';
        if (cursor!==null) {
            const parts=cursor.split('_');
            time=Number(parts[0]); lastID=parts[1];
            if (parts.length!==2 || !Number.isSafeInteger(time) || time<=0 || !uuid.test(lastID)) return send({},400);
        }
        const {results}=await db.prepare(`SELECT c.id,c.author,c.body,c.created,p.id AS postID,p.title
            FROM community_post p JOIN community_comment c ON c.post=p.id
            WHERE p.owner=?1 AND c.owner!=?1 AND c.state='published' AND ${commentThreadVisible} AND ${visibleComment}
            AND (c.created<?2 OR (c.created=?2 AND c.id<?3))
            ORDER BY c.created DESC,c.id DESC LIMIT 21`).bind(actor,time,lastID).all();
        const rows=results.slice(0,20), last=rows.at(-1);
        return send({rows,next:results.length>20 ? last.created+'_'+last.id:null});
    }
    const moderators = typeof env.COMMUNITY_MODERATORS==='string' ? env.COMMUNITY_MODERATORS.split(',').map(v=>v.trim()).filter(Boolean) : [];
    const canModerate = moderators.includes(actor);
    const requiresReview = env.COMMUNITY_REVIEW_REQUIRED==='true';
    const supportEmail = typeof env.COMMUNITY_SUPPORT_EMAIL==='string' &&
        /^[a-z0-9._+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(env.COMMUNITY_SUPPORT_EMAIL) ? env.COMMUNITY_SUPPORT_EMAIL : '';
    if (route[0]==='moderation') return moderation(request,env,actor,canModerate,route);
    if (route[0] === 'blocks') {
        if (route.length === 1 && request.method === 'GET') {
        const {results} = await db.prepare(`SELECT b.rowid AS id,
            coalesce((SELECT p.author FROM community_post p WHERE p.owner=b.author AND p.state='published' ORDER BY p.created DESC LIMIT 1),
                (SELECT c.author FROM community_comment c JOIN community_post p ON p.id=c.post
                    WHERE c.owner=b.author AND c.state='published' AND p.state='published' ORDER BY c.created DESC LIMIT 1),'社区用户') AS name
                FROM community_block b WHERE viewer=? ORDER BY b.rowid DESC`).bind(actor).all();
            return send({rows:results});
        }
        if (route.length === 2 && /^\d+$/.test(route[1]) && request.method === 'DELETE') {
            await db.prepare('DELETE FROM community_block WHERE rowid=? AND viewer=?').bind(Number(route[1]),actor).run();
            return send({ok:true});
        }
        return send({},405);
    }
    if (route[0] !== 'posts') return send({},404);
    const [,id,action] = route;
    if (action==='comments' && uuid.test(id)) return commentThread(request,db,actor,id,route.slice(3),requiresReview,moderators.length>0);
    if (route.length > 3 || (id !== undefined && !uuid.test(id))) return send({},404);
    if (!id && request.method === 'GET') {
        const onlyMine = url.searchParams.get('scope') === 'mine';
        const cursor = url.searchParams.get('before');
        let millis = Number.MAX_SAFE_INTEGER, lastID = '';
        if (cursor) {
            const parts = cursor.split('_');
            millis = Number(parts[0]); lastID = parts[1];
            if (!Number.isSafeInteger(millis) || millis <= 0 || !uuid.test(lastID) || parts.length !== 2) return send({},400);
        }
        const {results} = await db.prepare(`${postSelect} WHERE ${visible} ${onlyMine ? 'AND p.owner=?1' : "AND p.state='published'"} AND (p.created<?2 OR (p.created=?2 AND p.id<?3))
            ORDER BY p.created DESC,p.id DESC LIMIT 21`).bind(actor,millis,lastID).all();
        const rows = results.slice(0,20), last = rows.at(-1);
        return send({rows,canModerate,requiresReview,supportEmail,next:results.length>20 ? last.created+'_'+last.id : null});
    }
    if (!id && request.method === 'POST') {
        if (requiresReview && !moderators.length) return send({message:'社区暂未开放投稿。'},503);
        if (!request.headers.get('content-type')?.startsWith('application/json')) return send({},415);
        const p = await readPost(request);
        if (!p) return send({message:'请核对昵称、正文和图片大小后重试。'},400);
        await db.prepare('INSERT INTO community_post(id,owner,author,topic,title,body,photo,created,state) VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING')
            .bind(p.id,actor,p.author,p.topic,p.title,p.body,p.photo,Date.now(),requiresReview?'pending':'published').run();
        const same = await db.prepare(`SELECT id,state FROM community_post WHERE id=? AND owner=?
            AND author=? AND topic=? AND title=? AND body=? AND photo IS ? AND state!='removed'`)
            .bind(p.id,actor,p.author,p.topic,p.title,p.body,p.photo).first();
        return same ? send(same,201) : send({message:'这条手记已有社区记录，请在「我的发布」查看状态。'},409);
    }
    if (!id) return send({},405);
    if (!action && request.method==='GET') {
        const post=await db.prepare(`${postSelect} WHERE p.id=?2 AND ${commentThreadVisible}`).bind(actor,id).first();
        return post ? send(post) : send({message:'这篇笔记已不可见。'},404);
    }
    if (action === 'photo' && request.method === 'GET') {
        return photoResponse(await db.prepare(`SELECT p.photo FROM community_post p WHERE p.id=?2 AND
            (p.state='published' OR (p.state='pending' AND p.owner=?1)) AND ${visible}`).bind(actor,id).first('photo'));
    }
    const row = await db.prepare(`SELECT p.owner,p.state FROM community_post p WHERE p.id=?2 AND
        (p.state='published' OR p.owner=?1) AND ${visible}`).bind(actor,id).first();
    if (!row) return send({},404);
    if (!action && request.method === 'DELETE') {
        if (row.owner !== actor) return send({},403);
        await db.prepare('DELETE FROM community_post WHERE id=? AND owner=?').bind(id,actor).run();
    } else if (row.state!=='published') {
        return send({},404);
    } else if (action === 'like' && request.method === 'PUT') {
        await db.prepare('INSERT OR IGNORE INTO community_like(post,viewer) VALUES(?,?)').bind(id,actor).run();
    } else if (action === 'like' && request.method === 'DELETE') {
        await db.prepare('DELETE FROM community_like WHERE post=? AND viewer=?').bind(id,actor).run();
    } else if (action === 'report' && request.method === 'POST' && row.owner !== actor) {
        const reason = url.searchParams.get('reason') ?? '其他';
        if (!reportReasons.has(reason)) return send({},400);
        await db.prepare(`INSERT OR IGNORE INTO community_report(post,viewer,created,reason)
            SELECT id,?,?,? FROM community_post WHERE id=? AND state='published'`).bind(actor,Date.now(),reason,id).run();
    } else if (action === 'block' && request.method === 'POST' && row.owner !== actor) {
        await db.prepare('INSERT OR IGNORE INTO community_block(viewer,author) VALUES(?,?)').bind(actor,row.owner).run();
    } else { return send({},405); }
    return send({ok:true});
}
