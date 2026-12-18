'use strict';

// Keep the Blob alive across the system document picker. Java pulls one slice
// at a time. No native methods are exposed to web content.
window.trainingExport = (() => {
  let blob, pending, part, pos;
  function clear() { blob = pending = part = null; pos = 0; }
  clear();
  async function prepare(url) {
    clear();
    const token = pending = {};
    try {
      const response = await fetch(url);
      const data = await response.blob();
      if (pending !== token) return;
      if (!response.ok || !data.size) throw new Error();
      blob = data;
      read(token);
    } catch { if (pending === token) part = 'error'; }
  }
  function read(token) {
    if (pos >= blob.size) { part = 'done'; return; }
    const r = new FileReader();
    const slice = blob.slice(pos, pos + 96 * 1024, 'application/octet-stream');
    pos += slice.size;
    r.onload = () => { if (pending === token) part = r.result.split(',')[1]; };
    r.onerror = () => { if (pending === token) part = 'error'; };
    r.readAsDataURL(slice);
  }
  function pull() {
    const out = part;
    if (out && out !== 'done' && out !== 'error') { part = null; read(pending); }
    return out;
  }
  return {prepare, pull, clear};
})();

// Android decoders can signal seeked before replacing the previous texture.
// Wait for the decoded frame as well. A suspended compositor gets a bounded
// fallback so a paused video can still be analysed without autoplay.
window.trainingSeek = (video, target, signal) => new Promise((resolve, reject) => {
  let frame, timeout, settle, pts, sought = false;
  const finish = error => {
    clearTimeout(timeout);
    clearTimeout(settle);
    if (frame !== undefined) video.cancelVideoFrameCallback(frame);
    video.removeEventListener('seeked', ready);
    video.removeEventListener('error', stop);
    signal.removeEventListener('abort', stop);
    if (error) reject(Error('录像读取中断'));
    else resolve(pts);
  };
  const stop = () => finish(true);
  const ready = () => {
    sought = true;
    if (pts !== undefined) finish(false);
    else settle = setTimeout(() => finish(false), 120);
  };
  const presented = (_, meta) => {
    if (Math.abs(meta.mediaTime - target) <= .085) {
      pts = meta.mediaTime;
      if (sought) finish(false);
    } else frame = video.requestVideoFrameCallback(presented);
  };
  if (signal.aborted) return stop();
  video.addEventListener('seeked', ready, {once:true});
  video.addEventListener('error', stop, {once:true});
  signal.addEventListener('abort', stop, {once:true});
  timeout = setTimeout(stop, 10000);
  if (video.requestVideoFrameCallback) frame = video.requestVideoFrameCallback(presented);
  video.currentTime = target;
});


// Read consecutive samples from one muted playback. A skipped timestamp,
// slow compositor or retry falls back to the precise paused seek for that
// sample. Never feed a late frame into an earlier tracking decision.
window.trainingSequence = (video, canvas, end, signal) => {
  if (!video.requestVideoFrameCallback || !video.muted || signal.aborted) return;
  // Give slower WebView compositors two or more chances to present each
  // target. Repeated misses cost more than paused seeks alone.
  try { video.playbackRate = .625; } catch { return; }
  let misses = 0;
  const queue = [];
  let callback, waiter, timer, next, epoch = 0, disabled = false;
  const ctx = canvas.getContext('2d', {alpha:false, willReadFrequently:true});
  function pause() {
    epoch++;
    if (callback !== undefined) video.cancelVideoFrameCallback(callback);
    callback = undefined;
    video.pause();
  }
  function reset() {
    pause();
    next = undefined;
    for (const item of queue) item.image.then(frame => frame?.close());
    queue.length = 0;
    finish(null);
  }
  function finish(result) {
    clearTimeout(timer);
    const resolve = waiter;
    waiter = null;
    resolve?.(result);
  }
  function play() {
    if (callback !== undefined || next >= end - .002) return;
    const key = epoch;
    function skip() {
      if (key !== epoch) return;
      disabled = true;
      reset();
    }
    function tick(_, meta) {
      if (key !== epoch) return;
      callback = undefined;
      const delta = meta.mediaTime - next;
      if (!Number.isFinite(delta) || delta > .031) {
        if (waiter) {
          if (++misses >= 3) disabled = true;
          reset();
        }
        else pause();
        return;
      }
      if (delta >= -.031) {
        try {
          ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
          const image = createImageBitmap(canvas).catch(() => null);
          if (waiter) finish(image);
          else queue.push({time:next, image});
          next += .125;
        } catch { skip(); return; }
      }
      if (queue.length >= 3 || next >= end - .002) pause();
      else callback = video.requestVideoFrameCallback(tick);
    }
    callback = video.requestVideoFrameCallback(tick);
    try { video.play().catch(skip); } catch { skip(); }
  }
  signal.addEventListener('abort', reset, {once:true});
  return async time => {
    if (signal.aborted || disabled) return null;
    const expected = queue.length ? queue[0].time : next;
    if (expected !== undefined && Math.abs(expected-time) > .0001) {
      reset();
      return null;
    }
    if (queue.length) {
      const item = queue.shift();
      if (queue.length <= 1) play();
      return item.image;
    }
    if (next === undefined) next = time;
    if (video.ended || video.currentTime > time + .08) { reset(); return null; }
    return new Promise(resolve => {
      waiter = resolve;
      timer = setTimeout(() => { disabled = true; reset(); }, 900);
      play();
    });
  };
};

// Only the trusted top frame can talk to Android. The pose worker receives
// an isolated, disposable port and can ask for one frame at a time.
if (window.TrainingPose) {
  let sequence = 0;
  window.openTrainingPose = () => {
    const {port1, port2} = new MessageChannel();
    let pending = 0;
    const receive = event => {
      const [id, points] = JSON.parse(event.data);
      if (!pending || id !== pending) return;
      pending = 0;
      port1.postMessage(points);
    };
    TrainingPose.addEventListener('message', receive);
    port1.onmessage = ({data}) => {
      if (pending) return;
      sequence = sequence >= 2147483647 ? 1 : sequence + 1;
      pending = sequence;
      new DataView(data).setInt32(0, pending, true);
      try { TrainingPose.postMessage(data); }
      catch { pending = 0; port1.postMessage(null); }
    };
    return {port:port2, close() {
      port1.close();
      TrainingPose.removeEventListener('message', receive);
      TrainingPose.postMessage('release');
    }};
  };
}
