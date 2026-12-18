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
