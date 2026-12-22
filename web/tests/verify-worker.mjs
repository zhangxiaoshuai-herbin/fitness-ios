// Run after worker/build.mjs, immediately before packaging the Site.
import assert from 'node:assert/strict';
import {readFile, readdir} from 'node:fs/promises';

const dist = new URL('../dist/', import.meta.url);
const source = await readFile(new URL('server/index.js', dist));
const {default: app} = await import('data:text/javascript;base64,'+source.toString('base64'));
let checked = 0;
for (const file of await readdir(dist, {withFileTypes:true})) {
  if (!file.isFile() || !/\.(html|js|css|webp|txt)$/.test(file.name)) continue;
  const url = new URL(encodeURIComponent(file.name), 'https://local.invalid/');
  const res = await app.fetch(new Request(url), {});
  assert.equal(res.status, 200, file.name+' is missing from the Worker');
  const actual = Buffer.from(await res.arrayBuffer());
  const expected = await readFile(new URL(encodeURIComponent(file.name), dist));
  assert.ok(actual.equals(expected), file.name+' differs from the Worker response. Run node worker/build.mjs first.');
  checked++;
}
assert.ok(checked>0);
console.log('Verified', checked, 'embedded files against the Worker responses.');
