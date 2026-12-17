import SwiftUI

/// Browsing a second city never reranks the meals on the current day's diary.
struct SavedMealShopsView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.openURL) private var openURL
    @State private var city: MealCity
    @State private var editing: ShopEdit?
    @State private var failed = false
    @State private var search: MealDeliveryRequest?

    private struct ShopEdit: Identifiable {
        let id = UUID()
        let food: String?
        let original: MealShop?
    }

    init(initialCity: MealCity?) {
        _city = State(initialValue: initialCity ?? .harbin)
    }

    var body: some View {
        let rows = MealShops.saved(in: city, directory: store.data.mealShops, profile: store.profile)
        Screen {
            VStack(spacing: 8) {
                Picker("查看城市", selection: $city) {
                    ForEach(MealCity.allCases, id: \.self) { place in
                        Text(place.rawValue).tag(place)
                    }
                }.pickerStyle(.segmented)
                HStack {
                    Text("已存 \(rows.count) 道菜").foregroundStyle(Ink.muted)
                    Spacer()
                    if store.data.mealCity == city {
                        Label("当前点餐城市", systemImage: "checkmark").foregroundStyle(Ink.muted)
                    } else {
                        Button("设为点餐城市") { store.chooseMealCity(city) }
                            .accessibilityIdentifier("shop.useCity")
                    }
                }.font(.subheadline).frame(minHeight: 44)
            }
            if rows.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Image("MealBowl").resizable().scaledToFit().frame(width: 90)
                        .rotationEffect(.degrees(-5)).accessibilityHidden(true)
                    Text("在\(city.rawValue)，你常去哪家？").font(.title2.bold())
                    Text("从外卖 App 复制门店或菜品的分享链接，再选一道常吃的菜。下次推荐到这道菜，就能直接进店。")
                        .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                    Button("添加第一家") { editing = ShopEdit(food: nil, original: nil) }
                        .buttonStyle(ActionButton()).accessibilityIdentifier("shop.add")
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { entry in
                        if entry.id != rows.first?.id { Divider().overlay(Ink.border) }
                        shop(entry)
                    }
                }
                Text("这里只列出你自己保存的链接。价格和食材按示例餐判断，下单前向门店核对配料、过敏原和配送范围。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
        }
        .navigationTitle("常点店铺").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = ShopEdit(food: nil, original: nil)
                    } label: { Label("添加店铺", systemImage: "plus") }
                        .accessibilityIdentifier("shop.add")
                }
            }
        }
        .sheet(item: $editing) { draft in
            NavigationStack { MealShopEditor(food: draft.food, city: city, saved: draft.original) }
        }
        .sheet(item: $search) { request in NavigationStack { MealDeliveryView(request: request) } }
        .alert("没能打开店铺", isPresented: $failed) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("可以更新店铺链接，或用这道菜找附近的外卖。")
        }
    }

    private func shop(_ entry: MealShops.Saved) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    if let item = entry.item {
                        Text(item.meal.rawValue + "  ·  " + item.name)
                            .font(.subheadline.weight(.medium)).foregroundStyle(Ink.muted)
                    }
                    Text(entry.shop.name.isEmpty ? "未命名店铺" : entry.shop.name)
                        .font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    if let host = entry.shop.destination?.host {
                        Text(host).font(.caption).foregroundStyle(Ink.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    editing = ShopEdit(food: entry.id, original: entry.shop)
                } label: {
                    Image(systemName: "pencil").frame(width: 44, height: 44)
                        .background(Ink.surface, in: Circle()).contentShape(Rectangle())
                }
                .accessibilityLabel("编辑" + entry.shop.name)
                .accessibilityIdentifier("shop.edit." + entry.id)
            }
            if let reason = entry.reason {
                Text(reason).font(.subheadline).foregroundStyle(Ink.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shop.reason." + entry.id)
            } else if let url = entry.destination, let item = entry.item {
                HStack(spacing: 20) {
                    Button {
                        openURL(url) { accepted in if !accepted { failed = true } }
                    } label: {
                        Label("进店点餐", systemImage: "arrow.up.right")
                            .font(.subheadline.bold()).frame(minHeight: 44)
                    }.accessibilityIdentifier("shop.order." + entry.id)
                    Button("找附近外卖") { search = MealDeliveryRequest(item: item, city: city) }
                        .font(.subheadline).frame(minHeight: 44).foregroundStyle(Ink.muted)
                        .accessibilityIdentifier("shop.search." + entry.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 15)
    }
}

struct MealShopEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let food: String?
    let city: MealCity
    let saved: MealShop?
    @State private var name: String
    @State private var link: String
    @State private var selection = ""
    @State private var confirmingRemoval = false
    @State private var issue: String?

    init(food: String?, city: MealCity, saved: MealShop?) {
        self.food = food
        self.city = city
        self.saved = saved
        _name = State(initialValue: saved?.name ?? "")
        _link = State(initialValue: saved?.url ?? "")
    }

    private var available: [MealOption] {
        Menu.options.filter { item in
            item.allergens.isDisjoint(with: store.profile.exclusions) && item.price <= store.profile.mealBudget
            && store.data.mealShops?[city.rawValue]?[item.id] == nil
        }
    }

    var body: some View {
        let chosen = food ?? selection
        let item = Menu.options.first { $0.id == chosen }
        let destination = MealShop.link(inShareText: link)
        let shop = MealShop(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            url: destination?.absoluteString ?? "")
        Form {
            Section(city.rawValue) {
                if food == nil {
                    if available.isEmpty {
                        Text("没有可添加的菜。符合当前预算和忌口的菜可能已经存过店铺。")
                    } else {
                        Picker("关联菜品", selection: $selection) {
                            Text("选一道菜").tag("")
                            ForEach(Meal.allCases) { meal in
                                ForEach(available.filter { $0.meal == meal }) { option in
                                    Text(meal.rawValue + " · " + option.name).tag(option.id)
                                }
                            }
                        }.accessibilityIdentifier("shop.food")
                    }
                } else {
                    Text(item?.name ?? "这道菜已从菜单移除")
                }
            }
            if food != nil || !available.isEmpty {
                Section {
                    TextField("门店名称（含分店名）", text: $name).accessibilityIdentifier("shop.name")
                    TextField("粘贴外卖分享文案或点餐链接", text: $link, axis: .vertical)
                        .lineLimit(2...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("shop.link")
                    if let host = destination?.host {
                        Text("链接指向 \(host)").font(.footnote).foregroundStyle(Ink.muted)
                    } else if !link.isEmpty {
                        Text("请保留一个完整的 HTTPS 门店或菜品链接。").font(.footnote).foregroundStyle(Ink.warning)
                    }
                } footer: {
                    Text("仅保存店名和链接。请勿粘贴含收货地址、订单或账号信息的链接。")
                }
            }
            if let issue { Text(issue).foregroundStyle(Ink.warning) }
            if saved != nil {
                Button("移除我的链接", role: .destructive) { confirmingRemoval = true }
                    .accessibilityIdentifier("shop.remove")
            }
        }
        .navigationTitle(saved == nil ? "添加常点店铺" : "编辑店铺")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { update(shop, foodID: chosen) }
                    .disabled(item == nil || shop.destination == nil || shop == saved ||
                              (food == nil && !available.contains(where: { $0.id == chosen })))
                    .accessibilityIdentifier("shop.save")
            }
        }
        .confirmationDialog("从\(city.rawValue)移除「\(saved?.name ?? "")」的链接？",
                            isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("确认移除", role: .destructive) { update(nil, foodID: chosen) }
        } message: { Text("只移除这道菜的链接，其他城市和用餐记录不变。") }
    }

    private func update(_ shop: MealShop?, foodID: String) {
        if store.replaceMealShop(shop, food: foodID, city: city, replacing: saved) { dismiss() }
        else { issue = store.storageError ?? "店铺信息有变化，请重新打开后再核对链接。" }
    }
}
