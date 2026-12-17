import { readFile, writeFile, readdir, mkdir, copyFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { join, extname } from 'node:path';

const base = fileURLToPath(new URL('..',import.meta.url));
const dist = join(base,'dist');
const mime = {'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.webp':'image/webp','.txt':'text/plain; charset=utf-8'};
const assets = {};
for (const entry of await readdir(dist,{withFileTypes:true})) {
    const type = mime[extname(entry.name)];
    if (entry.isFile() && type) assets['/'+entry.name] = [type,(await readFile(join(dist,entry.name))).toString('base64')];
}
const api = (await Promise.all(['community','station','pose-assets'].map(name=>readFile(join(base,'worker/'+name+'.mjs'),'utf8')))).join('\n');
const handler = `
export default {async fetch(request,env) {
    const path = new URL(request.url).pathname;
    if (path.startsWith('/pose/')) return poseAsset(request);
    if (path.startsWith('/api/station/')) {
        try { return await station(request,env); }
        catch { return send({message:'工位暂时离线，请稍后重试。'},503); }
    }
    if (path.startsWith('/api/community/')) {
        try { return await community(request,env); }
        catch { return send({message:'社区暂时无法连接，请稍后再试。'},503); }
    }
    const asset = assets[path==='/'?'/index.html':path];
    if (!Array.isArray(asset) || !['GET','HEAD'].includes(request.method)) return new Response('Not found',{status:404});
    return new Response(request.method==='HEAD'?null:Uint8Array.from(atob(asset[1]),c=>c.charCodeAt(0)),{
        headers:{'Content-Type':asset[0],'Cache-Control':'no-cache','X-Content-Type-Options':'nosniff'}
    });
}};
`;
await mkdir(join(dist,'server'),{recursive:true});
await mkdir(join(dist,'.openai'),{recursive:true});
await writeFile(join(dist,'server/index.js'),api+'\nconst assets='+JSON.stringify(assets)+';\n'+handler);
await copyFile(join(base,'.openai/hosting.json'),join(dist,'.openai/hosting.json'));
console.log('Built community Worker with',Object.keys(assets).length,'frontend assets');
