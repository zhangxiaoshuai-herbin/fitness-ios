'use strict';

globalThis.SavedShops = (() => {
  const record = value => value !== null && typeof value === 'object' && !Array.isArray(value);
  const supported = city => ['哈尔滨', '北京'].includes(city);
  const nameOf = shop => typeof shop?.name === 'string' ? shop.name.trim() : '';

  // The current storage keys are positions in the menu, e.g. "1-0" for the first lunch.
  function position(key) {
    if (typeof key !== 'string' || !/^(0|[1-9]\d*)-(0|[1-9]\d*)$/.test(key)) return null;
    const parts = key.split('-').map(Number);
    return parts.every(Number.isSafeInteger) ? parts : null;
  }

  function linkOf(shop) {
    if (typeof shop?.url !== 'string' || !/^https:\/\/[^\s\\]+$/i.test(shop.url)) return null;
    try {
      const url = new URL(shop.url);
      return url.hostname && !url.username && !url.password ? url.href : null;
    } catch { return null; }
  }

  // Do not use the selected meal, diary, partner list or legacy city-less links here.
  function entries({data, city, foods}) {
    const shops = data?.cityMerchants?.[city];
    if (!supported(city) || !record(shops)) return [];
    const prefs = data.dietPrefs ?? {};
    const avoid = new Set(Array.isArray(prefs.avoid) ? prefs.avoid : []);
    const budget = prefs.budget ?? 35;
    return Object.entries(shops).map(([key, shop]) => {
      const [meal, index] = position(key) ?? [-1, -1];
      const food = foods?.[meal]?.[index] ?? null;
      const link = linkOf(shop);
      const reasons = [];
      if (food) {
        const excluded = food.allergens.filter(item => avoid.has(item));
        if (excluded.length) reasons.push('含' + excluded.join('、') + '，已按忌口隐藏点餐入口');
        if (food.price > budget) reasons.push('示例 ¥' + food.price + '，超过预算 ¥' + budget);
      } else {
        reasons.push('这道菜已从菜单移除');
      }
      if (!nameOf(shop)) reasons.push('缺少店铺名称');
      if (!link) reasons.push('店铺链接无效');
      return {key, meal, index, food, shop, reason: reasons.join(' · '), destination: reasons.length ? null : link};
    }).sort((a, b) => (a.food ? a.meal : Infinity) - (b.food ? b.meal : Infinity) ||
      (a.food?.name ?? '').localeCompare(b.food?.name ?? '', 'zh-CN') ||
      nameOf(a.shop).localeCompare(nameOf(b.shop), 'zh-CN') || a.key.localeCompare(b.key));
  }

  // Pass the freshly read state and the exact shop snapshot captured by the editor.
  // Only the selected city's entry changes, even if another tab changed mealCity.
  function replace({data, city, key, before, shop, foods: menu = typeof foods === 'undefined' ? null : foods}) {
    if (!record(data) || !supported(city) || typeof key !== 'string') return null;
    const directory = data.cityMerchants ?? {};
    const current = directory[city] ?? {};
    if (!record(directory) || !record(current)) return null;
    const exists = Object.hasOwn(current, key);
    if (exists ? JSON.stringify(current[key]) !== JSON.stringify(before) : before != null) return null;
    const next = {...current};
    if (shop === null) {
      // A removed dish or a broken URL must still be removable.
      if (!exists) return null;
      delete next[key];
    } else {
      const [meal, index] = position(key) ?? [-1, -1];
      if (!menu?.[meal]?.[index]) return null;
      const name = nameOf(shop), url = linkOf(shop);
      if (!name || name.length > 60 || !url) return null;
      next[key] = {name, url};
    }
    const cityMerchants = {...directory};
    if (Object.keys(next).length) cityMerchants[city] = next;
    else delete cityMerchants[city];
    return {...data, cityMerchants};
  }

  return {entries, replace};
})();
