'use strict';

// node --test web/tests/training_appearance.js
// Set FFMPEG to its executable path to also exercise the two repository videos.
const test = require('node:test');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const path = require('node:path');
require('../dist/training-appearance.js');
const {people, match, reference} = globalThis.OutfitMatcher;

const first = {shirt:[168, 61, 39], shorts:[25, 35, 70]};
const second = {shirt:[25, 150, 170], shorts:[210, 169, 89]};
const shift = n => ({shirt:first.shirt.map(v => v+n), shorts:first.shorts.map(v => v+n)});

function scene(...outfits) {
  const width = 360, height = 240, data = new Uint8ClampedArray(width * height * 4);
  const poses = outfits.map(({shirt, shorts}, i) => {
    const cx = (i + 0.5) / outfits.length;
    const pose = Array(33).fill(null);
    for (const [index, y] of [[11, 0.2], [23, 0.55], [25, 0.9]]) {
      for (let side = 0; side < 2; side++) {
        pose[index+side] = {x:cx + (side ? 0.04 : -0.04), y, visibility:1, presence:1};
      }
    }
    for (let y = 0; y < height; y++) {
      const cloth = y < height * 0.55 ? shirt : shorts;
      const color = [...cloth, 255];
      for (let x = Math.floor(width*cx)-36; x < Math.floor(width*cx)+36; x++) {
        data.set(color, (y*width + x)*4);
      }
    }
    return pose;
  });
  return {image:{width, height, data}, poses};
}

function detect(...outfits) {
  const {image, poses} = scene(...outfits);
  return people(image, poses);
}

test('clip review needs separate, visible thighs and consistent fabric away from the shirt',()=>{
  const inspect=({image,poses})=>people(image,poses,{review:true})[0].legColor;
  const scene1=scene(first);
  assert.deepEqual(inspect(scene1),first.shorts);
  assert.equal(people(scene1.image,scene1.poses)[0].legColor,undefined);
  for(const i of [23,24,25,26]){
    const blocked=scene(first);
    blocked.poses[0][i].visibility=.47;
    assert.equal(inspect(blocked),null);
  }
  const side=scene(first);
  for(const i of [24,26])side.poses[0][i].x=side.poses[0][i-1].x;
  assert.equal(inspect(side),null);
  assert.equal(inspect(scene({...first,shorts:first.shirt})),null);
  const mixed=scene(first);
  for(let y=132;y<240;y++)for(let x=180;x<216;x++)
    mixed.image.data.set([...second.shorts,255],(y*360+x)*4);
  assert.equal(inspect(mixed),null);
});

test('selection stores two copied colors and no pixels, face, position or detector state', () => {
  const {image, poses} = scene(first, second);
  const rows = people(image, poses);
  const box = rows[0].box;
  assert.ok(box.x < 0.21 && box.x + box.width > 0.29);
  assert.ok(box.y < 0.2 && box.y + box.height > 0.55 && box.y + box.height < 0.9);
  const ref = reference(rows, 0);
  assert.deepEqual(ref, first);
  rows[0].shirt[0] = 0;
  image.data.fill(0);
  assert.deepEqual(ref, first);
  assert.equal(match(ref, detect(second, shift(19))), 1);
  assert.equal(match(ref, detect(shift(19), second)), 0);
  assert.equal(match(ref, detect(second)), null);
});

test('same or plausibly similar clothing prevents an automatic choice in either order', () => {
  for (const outfit of [first, shift(25), shift(40)]) {
    for (const pair of [[first, outfit], [outfit, first]]) {
      const candidates = detect(...pair);
      assert.equal(reference(candidates, 0), null);
      assert.equal(reference(candidates, 1), null);
      assert.equal(match(first, candidates), null);
    }
  }
  assert.equal(match(first, detect(shift(40))), null);
  assert.equal(match(first, detect({...first, shorts:second.shorts})), null);
});

test('a partially detected bystander cannot disappear from consideration', () => {
  for (const field of ['visibility', 'presence', 'x', 'y']) {
    const {image, poses} = scene(first, second);
    for (const knee of [25, 26]) poses[1][knee][field] = field.length > 1 ? 0.09 : 1.2;
    const candidates = people(image, poses);
    assert.equal(candidates.length, 2);
    assert.equal(candidates[1].shorts, null);
    assert.equal(match(first, candidates), null);
    assert.equal(reference(candidates, 0), null);
  }
  const {image, poses} = scene(first);
  assert.equal(match(first, people(image, [null, ...poses])), null);
  assert.equal(match(first, people(image, [...poses, Array(33)])), null);
});

test('overlap and close contact invalidate the whole frame even with distinct colors', () => {
  for (const gap of [-0.06, 0, 0.01]) {
    const rows = detect(first, second);
    rows[1].box.x = rows[0].box.x + rows[0].box.width + gap;
    assert.equal(match(first, rows), null);
    assert.equal(reference(rows, 1), null);
  }
});

test('horizontal training and a single visible side still sample shirt above and shorts below the waist', () => {
  const {image, poses} = scene(first);
  const {width, height, data} = image;
  const transposed = new Uint8ClampedArray(data.length);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const i = 4*(y*width + x);
    transposed.set(data.subarray(i, i+4), 4*(x*height + y));
  }
  const pose = poses[0].map((p, i) => p && ({x:p.y, y:p.x, visibility:i % 2 ? 0.98 : 0.02}));
  const rows = people({data:transposed, width:height, height:width}, [pose]);
  assert.deepEqual(reference(rows, 0), first);
  assert.ok(rows[0].box.width > rows[0].box.height);
});

test('reject monochrome clothing, blown highlights, darkness, transparent samples and very small bodies', () => {
  for (const [a, b] of [[122, 119], [255, 235], [43, 0]]) {
    assert.equal(reference(detect({shirt:[a,a,a], shorts:[b,b,b]}), 0), null);
  }
  const {image, poses} = scene(first);
  const tiny = poses[0].map(p => p && ({...p, y:p.y*0.1}));
  assert.equal(match(first, people(image, [tiny])), null);
  for (let i = 3; i < image.data.length; i += 4) image.data[i] = 0;
  assert.equal(reference(people(image, poses), 0), null);
});

test('reject a mixed background or occluder in the sampling strip', () => {
  const {image, poses} = scene(first);
  // Four cyan rows and three red rows in the seven sampling bands.
  for (let y = 0; y < 88; y++) {
    for (let x = 0; x < image.width; x++) image.data.set([0, 240, 235, 255], 4*(image.width*y + x));
  }
  assert.equal(reference(people(image, poses), 0), null);
});

test('malformed inputs and out-of-range choices never produce a reference or a match', () => {
  const {image, poses} = scene(first);
  const candidates = people(image, poses);
  for (const index of [-1, 0.5, 1, '0', null]) assert.equal(reference(candidates, index), null);
  for (const ref of [undefined, {}, {shirt:[0,0,NaN], shorts:first.shorts}, {shirt:[0,0,-1], shorts:first.shorts}]) {
    assert.equal(match(ref, candidates), null);
  }
  for (const invalid of [null, {}, {...image, data:image.data.subarray(4)}]) {
    assert.equal(match(first, people(invalid, poses)), null);
  }
  assert.equal(match(first, people(image, [])), null);
});

if (process.env.FFMPEG) test('first frames of squat-observed and its two-lane composite', () => {
  // MediaPipe Lite shoulder, hip and knee coordinates from the original 720 x 406
  // frames. No model download or detector is required to rerun this pixel test.
  function frame(name, torsos) {
    const file = path.resolve(__dirname, '../../Tests/Fixtures', name + '.mp4');
    const data = execFileSync(process.env.FFMPEG, ['-loglevel','error','-i',file,'-frames:v','1',
      '-f','rawvideo','-pix_fmt','rgba','pipe:1'], {maxBuffer:2**21});
    const landmarks = torsos.map(points => {
      const pose = Array(33).fill(null);
      points.forEach(([x,y], i) => { pose[[11,12,23,24,25,26][i]] = {x,y,visibility:1}; });
      return pose;
    });
    return people({width:720, height:406, data}, landmarks);
  }
  const single = frame('squat-observed', [
    [[0.54896,0.25413],[0.62506,0.23921],[0.57982,0.51566],[0.62375,0.50608],[0.57082,0.71807],[0.62557,0.69554]]
  ]);
  const twins = frame('squat-two-lanes', [
    [[0.23306,0.23895],[0.29324,0.23087],[0.25398,0.51421],[0.29615,0.50346],[0.24078,0.71084],[0.29651,0.69531]],
    [[0.71521,0.22624],[0.79366,0.23674],[0.74845,0.51196],[0.79425,0.50445],[0.74037,0.71627],[0.79561,0.69556]]
  ]);
  const ref = reference(single, 0);
  assert.ok(ref);
  assert.equal(match(ref, single), 0);
  assert.equal(match(ref, twins), null);
  assert.equal(reference(twins, 0), null);
  assert.equal(reference(twins, 1), null);
});
