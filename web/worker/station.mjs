const stationReply = (status, data) => Response.json(data, {status,headers:{'Cache-Control':'no-store'}});
// A QR ticket and an active lease are mutually exclusive. Once claimed,
// ticket_until holds the immutable cut-off for this turn. Reuse this column
// so older installations do not need a schema migration. Heartbeats only
// extend viewer_until; they never extend the cut-off.
const maxStationTurnMs = 330_000;
const emptyLease = 'viewer=NULL, lease=NULL, viewer_until=0, offer=NULL, answer=NULL, ticket=NULL, ticket_until=0';
const validKey = value => typeof value==='string' && /^[a-f0-9-]{36}$/.test(value);

export async function station(request, env) {
    const url=new URL(request.url), actor=request.headers.get('oai-authenticated-user-id');
    if (!actor) return stationReply(401,{message:'请先登录再连接工位。'});
    if (request.method!=='POST' || request.headers.get('origin')!==url.origin ||
        !request.headers.get('content-type')?.startsWith('application/json')) return stationReply(403,{message:'请从本站连接。'});
    const action=url.pathname.slice('/api/station/'.length);
    const reader=request.body?.getReader(), decoder=new TextDecoder();
    let raw='',bytes=0;
    if (!reader) return stationReply(400,{});
    while (true) {
        const {value,done}=await reader.read();
        if (done) break;
        bytes+=value.byteLength;
        if(bytes>48000){await reader.cancel();return stationReply(413,{});}
        raw+=decoder.decode(value,{stream:true});
    }
    let body;
    try {body=JSON.parse(raw+decoder.decode());} catch {return stationReply(400,{});}
    if (!body || typeof body!=='object') return stationReply(400,{});
    const now=Date.now(), db=env.DB;
    const query=(sql,...args)=>db.prepare(sql).bind(...args);
    const expired=()=>stationReply(410,{message:'本次连接已结束。请扫描设备上的新二维码。'});
    if(action==='open'){
        await query('DELETE FROM fitness_station WHERE seen<?',now-90000).run();
        const id=crypto.randomUUID(),control=crypto.randomUUID(),ticket=crypto.randomUUID();
        await query('INSERT INTO fitness_station(id,host,control,seen,ticket,ticket_until) VALUES(?,?,?,?,?,?)',
            id,actor,control,now,ticket,now+60000).run();
        return stationReply(201,{id,control,ticket});
    }
    if(!validKey(body.id))return expired();
    const id=body.id;
    if(action==='join'){
        if(!validKey(body.ticket))return expired();
        const lease=crypto.randomUUID();
        const row=await query('UPDATE fitness_station SET ticket=NULL,ticket_until=?,viewer=?,lease=?,viewer_until=? WHERE id=? AND ticket=? AND ticket_until>? AND seen>? AND lease IS NULL RETURNING id',
            now+maxStationTurnMs,actor,lease,now+35000,id,body.ticket,now,now-15000).first();
        return row?stationReply(200,{lease}):expired();
    }
    if(['host','answer','shutdown','eject'].includes(action)){
        if(!validKey(body.control)) return expired();
        const auth=[id,actor,body.control];
        const where=' WHERE id=? AND host=? AND control=?';
        if(action==='shutdown'){
            await query('DELETE FROM fitness_station'+where,...auth).run();
            return stationReply(200,{});
        }
        if(action==='host'){
            await query('UPDATE fitness_station SET '+emptyLease+where+' AND lease IS NOT NULL AND (viewer_until<=? OR ticket_until<=? OR seen<=?)',...auth,now,now,now-15000).run();
            const ticket=crypto.randomUUID();
            await query('UPDATE fitness_station SET ticket=?,ticket_until=?'+where+' AND lease IS NULL AND (ticket IS NULL OR ticket_until<=?)',ticket,now+60000,...auth,now).run();
            const row=await query('UPDATE fitness_station SET seen=?'+where+' RETURNING ticket,lease,offer',now,...auth).first();
            return row?stationReply(200,row):expired();
        }
        if(!validKey(body.lease))return expired();
        if(action==='eject'){
            await query('UPDATE fitness_station SET '+emptyLease+where+' AND lease=?',...auth,body.lease).run();
            return stationReply(200,{});
        }
        if(!validSdp(body.sdp))return stationReply(400,{});
        const row=await query('UPDATE fitness_station SET answer=?'+where+' AND lease=? AND viewer_until>? AND ticket_until>? AND offer IS NOT NULL RETURNING id',body.sdp,...auth,body.lease,now,now).first();
        return row?stationReply(200,{}):expired();
    }
    if(!validKey(body.lease))return expired();
    const auth=[id,actor,body.lease],where=' WHERE id=? AND viewer=? AND lease=?';
    if(action==='release'){
        await query('UPDATE fitness_station SET '+emptyLease+where,...auth).run();
        return stationReply(200,{});
    }
    if(!['viewer','offer'].includes(action))return stationReply(404,{});
    if(action==='offer'&&!validSdp(body.sdp))return stationReply(400,{});
    const sql='UPDATE fitness_station SET viewer_until=MIN(?,ticket_until)'+(action==='offer'?',offer=?':'')+where+
        ' AND viewer_until>? AND ticket_until>? AND seen>?'+(action==='offer'?' AND offer IS NULL':'')+' RETURNING answer';
    const row=await query(sql,now+35000,...(action==='offer'?[body.sdp]:[]),...auth,now,now,now-15000).first();
    return row?stationReply(200,row):expired();
}
function validSdp(value){return typeof value==='string' && value.length<=40000 && value.startsWith('v=0') && /\nm=video /.test(value);}

