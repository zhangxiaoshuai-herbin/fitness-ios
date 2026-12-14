'use strict';
// Food composition values use USDA FoodData Central, SR Legacy, April 2018.
const mealCatalog = [
  {
    "id": "yogurt",
    "meal": "早餐",
    "name": "原味酸奶燕麦碗",
    "ingredients": "原味全脂酸奶 200 克、燕麦 40 克、蓝莓 50 克",
    "price": 19,
    "allergens": [
      "乳制品"
    ],
    "higherCarbOption": false,
    "deliveryKeyword": "酸奶燕麦",
    "protein": {
      "source": "酸奶",
      "portionGrams": 200,
      "gramsPer100": 3.47,
      "fdcID": 171284
    }
  },
  {
    "id": "egg",
    "meal": "早餐",
    "name": "鸡蛋玉米早餐",
    "ingredients": "水煮蛋 2 个（去壳约 100 克）、玉米 1 根、无糖豆浆 200 克",
    "price": 16,
    "allergens": [
      "鸡蛋",
      "大豆"
    ],
    "higherCarbOption": true,
    "deliveryKeyword": "鸡蛋玉米",
    "protein": {
      "source": "鸡蛋",
      "portionGrams": 100,
      "gramsPer100": 12.58,
      "fdcID": 173424
    }
  },
  {
    "id": "bean",
    "meal": "早餐",
    "name": "豆浆燕麦套餐",
    "ingredients": "无糖豆浆 250 克、燕麦 40 克、香蕉 1 根",
    "price": 15,
    "allergens": [
      "大豆"
    ],
    "higherCarbOption": true,
    "deliveryKeyword": "无糖豆浆 燕麦",
    "protein": {
      "source": "豆浆",
      "portionGrams": 250,
      "gramsPer100": 2.86,
      "fdcID": 175215
    }
  },
  {
    "id": "chicken",
    "meal": "午餐",
    "name": "鸡腿杂粮饭",
    "ingredients": "熟去骨鸡腿肉 120 克、熟杂粮饭 150 克、西兰花 100 克",
    "price": 28,
    "allergens": [],
    "higherCarbOption": false,
    "deliveryKeyword": "鸡腿饭",
    "protein": {
      "source": "鸡腿肉",
      "portionGrams": 120,
      "gramsPer100": 24.76,
      "fdcID": 172388
    }
  },
  {
    "id": "tofu",
    "meal": "午餐",
    "name": "香菇豆腐饭",
    "ingredients": "豆腐 180 克、熟米饭 150 克、香菇和青菜共 100 克",
    "price": 23,
    "allergens": [
      "大豆"
    ],
    "higherCarbOption": false,
    "deliveryKeyword": "香菇豆腐饭",
    "protein": {
      "source": "豆腐",
      "portionGrams": 180,
      "gramsPer100": 8.08,
      "fdcID": 172476
    }
  },
  {
    "id": "beef",
    "meal": "午餐",
    "name": "牛肉杂粮饭",
    "ingredients": "熟瘦牛肉 120 克、熟杂粮饭 180 克、胡萝卜和青菜共 100 克",
    "price": 34,
    "allergens": [],
    "higherCarbOption": true,
    "deliveryKeyword": "牛肉杂粮饭",
    "protein": {
      "source": "牛肉",
      "portionGrams": 120,
      "gramsPer100": 30.09,
      "fdcID": 168649
    }
  },
  {
    "id": "fish",
    "meal": "晚餐",
    "name": "清蒸鱼配南瓜",
    "ingredients": "熟鳕鱼肉 120 克、南瓜 150 克、绿叶菜 100 克",
    "price": 32,
    "allergens": [
      "鱼"
    ],
    "higherCarbOption": false,
    "deliveryKeyword": "清蒸鳕鱼 南瓜",
    "protein": {
      "source": "鳕鱼",
      "portionGrams": 120,
      "gramsPer100": 20.42,
      "fdcID": 175178
    }
  },
  {
    "id": "turkey",
    "meal": "晚餐",
    "name": "鸡肉红薯饭",
    "ingredients": "熟鸡胸肉 100 克、红薯 150 克、熟米饭 100 克、青菜 100 克",
    "price": 29,
    "allergens": [],
    "higherCarbOption": true,
    "deliveryKeyword": "鸡肉红薯饭",
    "protein": {
      "source": "鸡胸肉",
      "portionGrams": 100,
      "gramsPer100": 31.02,
      "fdcID": 171477
    }
  },
  {
    "id": "lentil",
    "meal": "晚餐",
    "name": "扁豆蔬菜饭",
    "ingredients": "熟小扁豆（Lentils）150 克、熟糙米饭 120 克、时蔬 100 克",
    "price": 24,
    "allergens": [],
    "higherCarbOption": false,
    "deliveryKeyword": "小扁豆 糙米饭",
    "protein": {
      "source": "小扁豆",
      "portionGrams": 150,
      "gramsPer100": 9.02,
      "fdcID": 172421
    }
  }
];
