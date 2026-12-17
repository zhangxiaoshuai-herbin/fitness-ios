// Files are served from this origin, never from a URL supplied by a browser.
// Verified against the npm tarball @mediapipe/tasks-vision@0.10.21
// sha512-TuhKH+credq4zLksGbYrnvJ1aLIWMc5r0UHwzxzql4BHECJwIAoBR61ZrqwGOW6ZmSBIzU1t4VtKj8hbxFaKeA==
// and the Google float16/1 release. Changing any file requires a fresh hash.
const posePackage = 'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.21/';
const poseFiles = new Map([
    ['/pose/vision_bundle.mjs', {
        url: posePackage+'vision_bundle.mjs', type: 'text/javascript; charset=utf-8', size: 137735,
        sha: '40f4123dfcd75cfa58add046919cc6f52fde66f009ff582997c09ba54c6ba27c'
    }],
    ['/pose/vision_wasm_internal.js', {
        url: posePackage+'wasm/vision_wasm_internal.js', type: 'text/javascript; charset=utf-8', size: 204284,
        sha: '4a97e2520ba506c680ecd6ba6acfb146888afa0e2746d57f205352bc6ebb82eb'
    }],
    ['/pose/vision_wasm_internal.wasm', {
        url: posePackage+'wasm/vision_wasm_internal.wasm', type: 'application/wasm', size: 9574032,
        sha: 'f00ec4731faa23b3e714d00e88d4d10e2df5c0a427d3a2b4ae6e3526fdd14ef7'
    }],
    ['/pose/pose_landmarker_lite.task', {
        url: 'https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task',
        type: 'application/octet-stream', size: 5777746,
        sha: '59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a'
    }]
]);

// Only fully verified public bytes are reused. Never cache a request,
// response stream, failure, user-specific value or in-flight promise.
async function readPoseFile(file) {
    if (file.bytes) return file.bytes;
    // Always start a new public GET. Cross-zone Cloudflare subrequests use
    // the worker's address. Strip visitor addressing for the Google origin.
    const headers = {'Accept-Encoding':'identity'};
    if (file.url.startsWith('https://storage.googleapis.com/')) {
        headers['CF-Connecting-IP'] = headers['X-Forwarded-For'] = '0.0.0.0';
    }
    const upstream = await fetch(file.url, {
        method: 'GET', redirect: 'manual', credentials: 'omit', headers,
        signal: AbortSignal.timeout(25000)
    });
    const size = upstream.headers.get('Content-Length');
    if (upstream.status !== 200 || upstream.redirected || !upstream.body ||
        (!upstream.headers.has('Content-Encoding') && size !== null && Number(size) !== file.size)) {
        await upstream.body?.cancel();
        throw new Error('Invalid asset response');
    }
    const bytes = new Uint8Array(file.size);
    const reader = upstream.body.getReader();
    let offset = 0;
    while (true) {
        const {done, value} = await reader.read();
        if (done) break;
        if (value.byteLength > file.size-offset) {
            await reader.cancel();
            throw new Error('Oversize asset');
        }
        bytes.set(value, offset);
        offset += value.byteLength;
    }
    if (offset !== file.size) throw new Error('Incomplete asset');
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
    const sha = Array.from(digest, b => b.toString(16).padStart(2,'0')).join('');
    if (sha !== file.sha) throw new Error('Asset integrity mismatch');
    file.bytes = bytes;
    return bytes;
}

export async function poseAsset(request) {
    const file = poseFiles.get(new URL(request.url).pathname);
    const noStore = {'Cache-Control':'no-store'};
    if (!file) return new Response(null, {status:404, headers:noStore});
    if (request.method !== 'GET' && request.method !== 'HEAD') {
        return new Response(null, {status:405, headers:{...noStore, Allow:'GET, HEAD'}});
    }
    try {
        // HEAD describes the pinned resource without downloading a model.
        const body = request.method === 'HEAD' ? null : await readPoseFile(file);
        return new Response(body, {headers:{
            'Content-Type':file.type, 'Content-Length':String(file.size),
            'Cache-Control':'public, max-age=2592000, immutable',
            'Cross-Origin-Resource-Policy':'same-origin', 'X-Content-Type-Options':'nosniff',
            'ETag':'"sha256-'+file.sha+'"'
        }});
    } catch {
        // Degrade just this optional feature, without relaying host errors.
        return new Response(null, {status:503, headers:noStore});
    }
}
