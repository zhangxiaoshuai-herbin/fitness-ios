/* Camera landmarks are expressed in the unmirrored, center-cropped 4:3 preview. */
window.FitnessAlignment = (() => {
  'use strict';

  const width = 192;
  const height = 144;
  const holdMs = 1100;
  const maxGapMs = 850;
  const positionTolerance = height * 0.055;
  const radius = 6;

  function result(code, message, progress = 0) {
    return { code, message, progress, ready: code === 'ready' };
  }

  function isPoint(p) {
    return p && Number.isFinite(p.x) && p.x >= 0 && p.x <= 1 &&
      Number.isFinite(p.y) && p.y >= 0 && p.y <= 1;
  }

  function readFrame(context, video) {
    const scale = Math.max(width / video.videoWidth, height / video.videoHeight);
    const sw = width / scale;
    const sh = height / scale;
    context.drawImage(video, (video.videoWidth - sw) / 2, (video.videoHeight - sh) / 2,
      sw, sh, 0, 0, width, height);
    const rgba = context.getImageData(0, 0, width, height).data;
    const gray = new Uint8Array(width * height);
    for (let i = 0; i < gray.length; i++) {
      const k = i * 4;
      gray[i] = (rgba[k] * 77 + rgba[k + 1] * 150 + rgba[k + 2] * 29) >> 8;
    }
    return gray;
  }

  // Require multiple high-contrast pixels near each tap. A blank or severely
  // blurred view cannot pass just by tapping the illustrated markers.
  function hasEdge(frame, center) {
    let edgePixels = 0;
    let nearTap = false;
    let min = 255;
    let max = 0;
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        const k = center + dy * width + dx;
        const intensity = frame[k];
        min = Math.min(min, intensity);
        max = Math.max(max, intensity);
        const horizontal = Math.abs(frame[k + 1] - frame[k - 1]);
        const vertical = Math.abs(frame[k + width] - frame[k - width]);
        if (Math.max(horizontal, vertical) >= 20) {
          edgePixels++;
          if (dx * dx + dy * dy <= 16) nearTap = true;
        }
      }
    }
    return nearTap && edgePixels >= 7 && max - min >= 32;
  }

  // Compare texture around a fixed machine part, tolerating one thumbnail pixel
  // of jitter and uniform changes in exposure. Movement elsewhere is irrelevant.
  function correlation(reference, current, center, shift) {
    let aSum = 0, bSum = 0, aa = 0, bb = 0, ab = 0;
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        const k = center + dy * width + dx;
        const a = reference[k], b = current[k + shift];
        aSum += a; bSum += b; aa += a * a; bb += b * b; ab += a * b;
      }
    }
    const count = (2 * radius + 1) ** 2;
    const denom = Math.sqrt((aa - aSum * aSum / count) * (bb - bSum * bSum / count));
    return denom > 0 ? (ab - aSum * bSum / count) / denom : 0;
  }

  const shifts = [-width - 1, -width, -width + 1, -1, 0, 1, width - 1, width, width + 1];
  function stillMatches(reference, current, center) {
    return shifts.some(shift => correlation(reference, current, center, shift) >= 0.76);
  }

  function create() {
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext('2d', {willReadFrequently: true});
    let key, source, dimensions, reference, start, count, lastSample, lastAdvance, lastTime;
    let locked, invalidated, verdict;

    function clearHold() {
      reference = null;
      count = 0;
      start = 0;
    }
    function reset() {
      key = '';
      source = null;
      dimensions = '';
      lastSample = lastAdvance = lastTime = -Infinity;
      locked = invalidated = false;
      clearHold();
      verdict = result('frame', '请先开启摄像头。');
    }
    function changed() {
      invalidated = true;
      return result('retap', '机位或画面已变化，请重新点选器械参照点。');
    }
    function unavailable(message) {
      clearHold();
      return locked ? changed() : result('frame', message);
    }
    function sample(video, anchors, taps, now = performance.now()) {
      if (invalidated) return changed();
      if (!video || video.readyState < 2 || video.paused || video.ended ||
          !video.videoWidth || !video.videoHeight || !context) {
        return unavailable('等待实时摄像画面。');
      }
      if (!Array.isArray(anchors) || anchors.length < 2 || !Array.isArray(taps) ||
          taps.length !== anchors.length || !anchors.every(isPoint) || !taps.every(isPoint)) {
        reset();
        return result('landmarks', '请依次点选实景中的器械参照点。');
      }
      const pointsKey = JSON.stringify(anchors.map((a, i) => [a.x, a.y, taps[i].x, taps[i].y]));
      const size = video.videoWidth + 'x' + video.videoHeight;
      if (key !== pointsKey || source !== video.srcObject || dimensions !== size) {
        if (locked) return changed();
        reset();
        key = pointsKey;
        source = video.srcObject;
        dimensions = size;
      }
      for (let i = 0; i < anchors.length; i++) {
        const dx = (taps[i].x - anchors[i].x) * width;
        const dy = (taps[i].y - anchors[i].y) * height;
        if (Math.hypot(dx, dy) > positionTolerance) {
          return result('position', '第 ' + (i + 1) + ' 个实景点偏离虚线。请调整机位后重新点选。');
        }
      }
      const elapsed = now - lastSample;
      if (locked && (elapsed > maxGapMs || video.currentTime < lastTime)) return changed();
      if (elapsed > maxGapMs) clearHold();
      if (elapsed < 70 && video.currentTime === lastTime) return verdict;
      lastSample = now;
      if (!Number.isFinite(video.currentTime) || video.currentTime === lastTime) {
        if (now - lastAdvance > 450) {
          verdict = unavailable('摄像画面已停顿，请等待实时画面恢复。');
        }
        return verdict;
      }
      lastAdvance = now;
      lastTime = video.currentTime;
      let frame;
      try {
        frame = readFrame(context, video);
      } catch {
        verdict = unavailable('暂时无法读取摄像画面，请重新开启摄像头。');
        return verdict;
      }
      const centers = taps.map(p => {
        const x = Math.max(radius + 2, Math.min(width - radius - 3, Math.round(p.x * (width - 1))));
        const y = Math.max(radius + 2, Math.min(height - radius - 3, Math.round(p.y * (height - 1))));
        return y * width + x;
      });
      const missing = centers.findIndex(center => !hasEdge(frame, center));
      if (missing >= 0) {
        clearHold();
        verdict = locked ? changed() : result('edges', '第 ' + (missing + 1) + ' 个实景点的边缘不清晰，请检查光线或重新点选器械边缘。');
        return verdict;
      }
      if (reference && !centers.every(center => stillMatches(reference, frame, center))) {
        if (locked) return changed();
        clearHold();
      }
      if (!reference) {
        reference = frame;
        start = now;
      }
      count++;
      const progress = Math.min(1, (now - start) / holdMs, count / 5);
      if (progress >= 1) locked = true;
      verdict = locked ? result('ready', '器械参照点已对齐，画面稳定。', 1)
        : result('holding', '请保持机位稳定。', progress);
      return verdict;
    }
    reset();
    return {reset, sample};
  }
  return {create};
})();
