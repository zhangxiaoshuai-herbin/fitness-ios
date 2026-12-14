import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {station} from './station.mjs';

test('station access is scoped to a single live lease, including concurrent claims and stale commands',async()=>{
    const sql=new DatabaseSync(':memory:');
    sql.exec(await readFile(new URL('../drizzle/0001_station.sql',import.meta.url),'utf8'));
    const DB={prepare(q){const st=sql.prepare(q);return {bind(...args){return {run:()=>st.run(...args),first:()=>st.get(...args)};}};}};
    const origin='https://test.invalid';
    async function call(actor,action,body={},source=origin){
        const headers={'Content-Type':'application/json',origin:source};
        if(actor)headers['oai-authenticated-user-id']=actor;
        return station(new Request(origin+'/api/station/'+action,{method:'POST',headers,body:JSON.stringify(body)}),{DB});
    }
    assert.equal((await call(null,'open')).status,401);
    assert.equal((await call('host','open',{},'https://other.invalid')).status,403);
    const {id,control,ticket}=await (await call('host','open')).json();
    const admin={id,control};
    const contenders=['user-a','user-b'];
    const attempts=await Promise.all(contenders.map(actor=>call(actor,'join',{id,ticket})));
    assert.deepEqual(attempts.map(r=>r.status).sort(),[200,410]);
    const winner=attempts.findIndex(r=>r.ok), user=contenders[winner], other=contenders[1-winner];
    const {lease}=await attempts[winner].json();
    const auth={id,lease},sdp='v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96';
    assert.equal((await call(other,'viewer',auth)).status,410);
    assert.equal((await call(other,'answer',{...admin,lease,sdp})).status,410);
    assert.equal((await call(user,'offer',{...auth,sdp})).status,200);
    assert.equal((await call('host','answer',{...admin,lease,sdp})).status,200);
    assert.deepEqual(await (await call(user,'viewer',auth)).json(),{answer:sdp});
    await call(other,'release',auth);
    assert.equal((await call(user,'viewer',auth)).status,200);
    await call(user,'release',auth);
    const next=await (await call('host','host',admin)).json();
    assert.ok(next.ticket && next.ticket!==ticket && !next.offer && !next.lease);
    assert.equal((await call(other,'join',{id,ticket})).status,410);
    const second=await (await call(other,'join',{id,ticket:next.ticket})).json();
    assert.ok(second.lease && second.lease!==lease);
    await call(user,'release',auth);
    assert.equal((await call(user,'viewer',auth)).status,410);
    assert.deepEqual(await (await call(other,'viewer',{id,lease:second.lease})).json(),{answer:null});
    sql.exec('UPDATE fitness_station SET viewer_until=0');
    const reset=await (await call('host','host',admin)).json();
    assert.ok(reset.ticket && !reset.lease);
    sql.exec('UPDATE fitness_station SET ticket_until=0');
    assert.equal((await call(other,'join',{id,ticket:reset.ticket})).status,410);
    await call('host','shutdown',admin);
    assert.equal((await call('host','host',admin)).status,410);
    sql.close();
});

