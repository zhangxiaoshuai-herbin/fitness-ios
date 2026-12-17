'use strict';

// Run with node --test web/tests/saved_shops.js. No browser, localStorage or network.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = file => fs.readFileSync(path.join(__dirname, '../dist', file), 'utf8');
const catalog = vm.runInNewContext(source('meal-catalog.js') + '\nmealCatalog');
const foods = ['早餐', '午餐', '晚餐'].map(meal => catalog.filter(food => food.meal === meal));
require('../dist/saved-shops.js');
const {entries, replace} = globalThis.SavedShops;
const city = '哈尔滨';
const key = '1-0';
const first = {name:'老街小馆', url:'https://example.org/harbin?a=1&b=2'};
const second = {name:'中央大街店', url:'https://example.org/central'};
const other = {name:'朝阳店', url:'https://example.org/beijing'};
function state(shops) {
  return {
    mealCity:'北京', merchants:{[key]:{name:'未分城市', url:'https://example.org/old'}},
    cityMerchants:{北京:{[key]:other}, [city]:shops},
    dietPrefs:{avoid:['大豆'], budget:28}, logs:[{finishedAt:'2026-12-10T03:00:00Z'}]
  };
}

test('list only personal links for the requested city, sorted by meal and dish', () => {
  const data = state({'2-1':second, [key]:first, '0-2':first, '0-0':second});
  const rows = entries({data, city, foods});
  assert.deepEqual(rows.map(r => r.meal), [0, 0, 1, 2]);
  assert.ok(rows[0].food.name.localeCompare(rows[1].food.name, 'zh-CN') < 0);
  assert.deepEqual(rows[2], {key, meal:1, index:0, food:foods[1][0], shop:first, reason:'', destination:first.url});
  assert.equal(entries({data, city:'北京', foods})[0].destination, other.url);
  assert.deepEqual(entries({data, city:'', foods}), []);
  assert.deepEqual(entries({data:{merchants:data.merchants}, city, foods}), []);
});

test('show all restrictions, allow a dish at the budget limit, recompute after preferences change', () => {
  const data = state({'0-1':first, '1-1':second, '2-1':second, [key]:first});
  const row = k => entries({data, city, foods}).find(r => r.key === k);
  assert.match(row('1-1').reason, /大豆/);
  assert.match(row('2-1').reason, /29.*预算.*28/);
  assert.equal(row('1-1').destination, null);
  assert.equal(row('2-1').destination, null);
  assert.equal(row(key).destination, first.url);
  data.dietPrefs = {avoid:['鸡蛋','大豆'], budget:15};
  assert.match(row('0-1').reason, /鸡蛋.*大豆.*预算/);
  assert.equal(row('0-1').destination, null);
  delete data.dietPrefs;
  assert.equal(row('0-1').destination, first.url);
  assert.equal(row('2-1').destination, second.url);
});

test('retired menu items, empty names and bad URLs remain visible and removable', () => {
  const bad = {...first, url:'http://example.org'};
  const data = state({'1-100':first, [key]:bad, '0-0':{...first, name:'  '}});
  const rows = entries({data, city, foods});
  assert.deepEqual(rows.map(r => r.destination), [null, null, null]);
  assert.match(rows[0].reason, /名称/);
  assert.match(rows[1].reason, /链接/);
  assert.match(rows[2].reason, /菜单/);
  assert.equal(rows[2].food, null);
  assert.equal(replace({data, city, foods, key:'1-100', before:first, shop:second}), null);
  let updated = data;
  for (const item of rows) {
    updated = replace({data:updated, city, key:item.key, before:item.shop, shop:null});
    assert.ok(updated);
  }
  assert.deepEqual(updated.cityMerchants, {北京:{[key]:other}});
  assert.equal(updated.mealCity, '北京');
  assert.deepEqual(updated.merchants, data.merchants);
  assert.equal(Object.keys(data.cityMerchants[city]).length, 3);
});

test('stale updates and deletions cannot overwrite concurrent edits or restore removed links', () => {
  const data = state({[key]:first});
  for (const before of [null, {...first, name:second.name}, {...first, url:second.url}, {...first, extra:1}]) {
    for (const shop of [second, null]) assert.equal(replace({data, city, key, foods, before, shop}), null);
  }
  const removed = replace({data, city, key, before:{...first}, shop:null});
  assert.equal(replace({data:removed, city, key, foods, before:first, shop:second}), null);
  assert.equal(replace({data:removed, city, key, before:null, shop:null}), null);
  assert.equal(data.cityMerchants[city][key], first);
});

test('copy-on-write preserves other meals, the current city, legacy links and unrelated edits', () => {
  const data = state({[key]:first, '0-2':second});
  const original = structuredClone(data);
  const changed = replace({data, city, key, foods, before:{...first}, shop:{...second, name:'  中央大街店  '}});
  assert.deepEqual(data, original);
  const expected = structuredClone(original);
  expected.cityMerchants[city][key] = second;
  assert.deepEqual(changed, expected);
  assert.notEqual(changed.cityMerchants[city], data.cityMerchants[city]);
  assert.notEqual(changed.cityMerchants[city][key], second);
});

test('invalid cities, dish keys, credentials and malformed links cannot be saved', () => {
  const args = {data:state({}), city, key, foods, before:null, shop:first};
  for (const badCity of ['', '上海', '__proto__']) assert.equal(replace({...args, city:badCity}), null);
  for (const badKey of ['1:0', '01-0', '1--1', '3-0', '1-99', '__proto__']) {
    assert.equal(replace({...args, key:badKey}), null);
  }
  for (const url of ['http://example.org', 'javascript:void(0)', 'https://u:p@example.org', 'https://', 'https://a https://b']) {
    const shop = {...first, url};
    assert.equal(replace({...args, shop}), null);
    const [row] = entries({data:state({[key]:shop}), city, foods});
    assert.match(row.reason, /链接/);
    assert.equal(row.destination, null);
  }
  for (const name of ['', ' ', '店'.repeat(61)]) assert.equal(replace({...args, shop:{...first, name}}), null);
});

test('browser global works with the existing deferred script order and an initially empty directory', () => {
  const context = vm.createContext({URL, menu:foods});
  vm.runInContext(source('saved-shops.js'), context);
  vm.runInContext('const foods = menu;', context);
  const data = {mealCity:'北京', merchants:{[key]:other}};
  const result = context.SavedShops.replace({data, city, key, before:null, shop:first});
  assert.equal(result.mealCity, '北京');
  assert.equal(result.merchants[key], other);
  assert.equal(result.cityMerchants[city][key].url, first.url);
  assert.equal(data.cityMerchants, undefined);
});
