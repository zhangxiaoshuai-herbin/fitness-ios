import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {poseAsset} from './pose-assets.mjs';

const js = 'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.21/';
const model = 'https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/';
const files = [
    ['vision_bundle.mjs',js+'vision_bundle.mjs',137735,'text/javascript; charset=utf-8'],
    ['vision_wasm_internal.js',js+'wasm/vision_wasm_internal.js',204284,'text/javascript; charset=utf-8'],
    ['vision_wasm_internal.wasm',js+'wasm/vision_wasm_internal.wasm',9574032,'application/wasm'],
    ['pose_landmarker_lite.task',model+'pose_landmarker_lite.task',5777746,'application/octet-stream']
];
const request = (name,init) => new Request('https://fitness.test/pose/'+name,init);
const bundle = files[0][0];

test('explicit routes only, HEAD does not contact upstream or return a body',async t=>{
    const upstream = t.mock.method(globalThis,'fetch',()=>{throw new Error('unexpected network');});
    for (const [name,,size,type] of files) {
        const r = await poseAsset(request(name,{method:'HEAD'}));
        assert.equal(r.status,200);
        assert.equal(r.body,null);
        assert.equal(r.headers.get('Content-Length'),String(size));
        assert.equal(r.headers.get('Content-Type'),type);
        assert.equal(r.headers.get('Cross-Origin-Resource-Policy'),'same-origin');
        assert.equal(r.headers.get('X-Content-Type-Options'),'nosniff');
        assert.match(r.headers.get('ETag'),/^"sha256-[a-f0-9]{64}"$/);
        assert.match(r.headers.get('Cache-Control'),/public, max-age=2592000, immutable/);
    }
    for (const name of ['','__proto__','constructor',bundle+'/','wasm/'+bundle,'https://example.test/', '%2f'+bundle]) {
        assert.equal((await poseAsset(request(name))).status,404);
    }
    for (const method of ['POST','PUT','DELETE','PATCH','OPTIONS']) {
        const r = await poseAsset(request(bundle,{method,body:'private image'}));
        assert.equal(r.status,405);
        assert.equal(r.headers.get('Allow'),'GET, HEAD');
    }
    assert.equal(upstream.mock.callCount(),0);
});

test('no inbound data reaches any fixed URL or returns with an upstream error', async t=>{
    const upstream = t.mock.method(globalThis,'fetch',async()=>new Response('upstream debug',{
        status:302, headers:{Location:'https://other.test/', 'Set-Cookie':'not-for-client=1'}
    }));
    for (const [name,url] of files) {
        const r = await poseAsset(request(name+'?url=https://private.example/id&token=secret',{headers:{
            Authorization:'Bearer personal', Cookie:'private=1', Referer:'https://fitness.test/private',
            'CF-Connecting-IP':'192.0.2.4','X-Forwarded-For':'192.0.2.4',Range:'bytes=1-2',
            'oai-authenticated-user-id':'someone', 'X-Image':'private'
        }}));
        assert.equal(r.status,503);
        assert.equal(r.headers.get('Cache-Control'),'no-store');
        assert.equal(r.headers.get('Set-Cookie'),null);
        assert.equal(r.headers.get('Location'),null);
        assert.equal(r.body,null);
        const [target,init] = upstream.mock.calls.at(-1).arguments;
        assert.equal(target,url);
        assert.equal(init.method,'GET');
        assert.equal(init.redirect,'manual');
        assert.equal(init.credentials,'omit');
        assert.equal(init.body,undefined);
        const headers = {'Accept-Encoding':'identity'};
        if (url.startsWith(model)) headers['CF-Connecting-IP'] = headers['X-Forwarded-For'] = '0.0.0.0';
        assert.deepEqual(init.headers,headers);
    }
    assert.equal(upstream.mock.callCount(),4);
});

test('size limits apply to the stream, digest failures, timeouts and retries are isolated',async t=>{
    const n = files[0][2];
    let cancelled = 0;
    const wrong = [
        ()=>new Response(null,{status:204}),
        ()=>new Response(new Uint8Array(n),{headers:{'Content-Length':String(n+1)}}),
        ()=>new Response(new Uint8Array(n-1)),
        ()=>new Response(new Uint8Array(n)),
        ()=>new Response(new ReadableStream({
            start(controller) { controller.enqueue(new Uint8Array(n)); controller.enqueue(Uint8Array.of(1)); },
            cancel() { cancelled++; }
        })),
        ()=>new Response(new ReadableStream({start(c){ c.error(new Error('broken pipe')); }})),
        ()=>{ throw new DOMException('timed out','TimeoutError'); }
    ];
    const upstream = t.mock.method(globalThis,'fetch',async()=>wrong.shift()());
    const count = wrong.length;
    for (let i=0; i<count; i++) {
        const r = await poseAsset(request(bundle));
        assert.equal(r.status,503);
        assert.equal(r.body,null);
        assert.equal(r.headers.get('Cache-Control'),'no-store');
    }
    assert.equal(upstream.mock.callCount(),count);
    assert.equal(cancelled,1);
});

// Optional offline integration against the unmodified release files; never
// download packages or require a network connection in the core test suite.
const directory = process.env.FITNESS_POSE_ASSET_DIR;
test('all four release files pass the real digest and are reused byte-for-byte',{skip:!directory},async t=>{
    const upstream = t.mock.method(globalThis,'fetch',async url=>{
        const file = files.find(([,expected])=>url === expected);
        return new Response(await readFile(join(directory,file[0])),{headers:{'Set-Cookie':'blocked=1'}});
    });
    for (const [name,,size] of files) {
        const bytes = await readFile(join(directory,name));
        const hash = createHash('sha256').update(bytes).digest('hex');
        for (const query of ['','?fresh=1']) {
            const r = await poseAsset(request(name+query));
            assert.equal(r.status,200);
            assert.equal(r.headers.get('Set-Cookie'),null);
            assert.equal(r.headers.get('ETag'),'"sha256-'+hash+'"');
            assert.equal(bytes.length,size);
            assert.ok(bytes.equals(new Uint8Array(await r.arrayBuffer())));
        }
    }
    assert.equal(upstream.mock.callCount(),4);
});
