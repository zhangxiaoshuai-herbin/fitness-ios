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
