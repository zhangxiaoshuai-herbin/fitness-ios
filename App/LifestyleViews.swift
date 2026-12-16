import SwiftUI
import PhotosUI
import UIKit

private enum MealSheet: Identifiable {
    case diary(Meal, Date, saved: String?, suggestion: String?)
    case list(Meal, Date)
    case settings
    case shop(MealOption, MealCity)
    case delivery(MealDeliveryRequest)

    var id: String {
        switch self {
        case let .diary(meal, _, _, _): "diary." + meal.rawValue
        case let .list(meal, _): "list." + meal.rawValue
        case .settings: "settings"
        case let .shop(item, city): city.rawValue + item.id
        case let .delivery(request): "delivery." + request.id
        }
    }
}

struct MealsView: View {
    @Binding var mealFocus: Meal?
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = MealPageSelection()
    @State private var now = Date.now
    @State private var sheet: MealSheet?
    @State private var shopError = false
    @Environment(\.openURL) private var openURL

    private var day: Date { selection.pinnedDay ?? now }
    private var slot: Meal { selection.slot(at: now, remaining: store.remainingMeals(at: now)) }
    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: now) }
    private var isPast: Bool { Calendar.current.compare(day, to: now, toGranularity: .day) == .orderedAscending }

    var body: some View {
        Screen {
            dateStrip
            tabs
            mealContent(slot, on: day)
        }
        .onAppear { enter() }
        .onChange(of: mealFocus) { _, target in if target != nil { enter() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refresh() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                refresh()
            }
        }
        .navigationTitle(isToday ? "今天吃什么" : (isPast ? "用餐记录" : "提前选餐"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("偏好") { sheet = .settings }
            }
        }
        .sheet(item: $sheet, onDismiss: refresh) { route in
            NavigationStack { editor(route) }
        }
        .alert("没能打开店铺", isPresented: $shopError) {
            Button("关闭", role: .cancel) {}
        } message: {
            Text("检查店铺链接，或在外卖平台搜索这道菜。")
        }
    }

    private func enter() {
        let date = Date.now
        now = date
        selection.enter(at: date, focus: mealFocus)
        mealFocus = nil
    }

    private func refresh() {
        let date = Date.now
        selection.refresh(at: date)
        now = date
    }

    private var dateStrip: some View {
        HStack(spacing: 8) {
            DatePicker("用餐日期", selection: Binding(
                get: { day }, set: { date in
                    refresh()
                    selection.selectDay(date, now: now)
                }
            ), displayedComponents: .date)
            .labelsHidden().fixedSize()
            if !isToday {
                Button("回今天") { enter() }.frame(minHeight: 44)
            }
            Spacer(minLength: 0)
            let count = Meal.allCases.filter { store.eatenMeal($0, date: day) != nil }.count
            if isToday || isPast {
                Text("已记 \(count)/3 餐").font(.subheadline.monospacedDigit()).foregroundStyle(Ink.muted)
            } else {
                Text(Weekday.on(day).label).foregroundStyle(Ink.muted)
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(Meal.allCases) { meal in
                let active = slot == meal
                let recorded = store.eatenMeal(meal, date: day) != nil
                Button {
                    selection.selectMeal(meal)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: recorded ? "checkmark.circle.fill" : meal.icon)
                            .font(.subheadline).accessibilityHidden(true)
                        Text(meal.rawValue).font(.headline)
                    }
                    .foregroundStyle(active ? Ink.background : (recorded ? Ink.accent : Ink.text))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(active ? Ink.accent : Ink.surface, in: RoundedRectangle(cornerRadius: 13))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(meal.rawValue)
                .accessibilityValue(recorded ? "已记" : "")
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("mealTab." + meal.rawValue)
            }
        }
    }

    @ViewBuilder
    private func mealContent(_ meal: Meal, on date: Date) -> some View {
        switch store.mealDisplay(meal, on: date, now: now) {
        case let .recorded(text):
            actualCard(meal, date: date, text: text)
            if isToday, let next = store.remainingMeals(at: now).first, next != meal {
                Button { selection.selectMeal(next) } label: {
                    ChoiceRow(title: next.rawValue + "吃什么",
                              subtitle: store.selectedMeal(next, date: now)?.name ?? "看看今天的选择",
                              icon: next.icon)
                }.buttonStyle(.plain)
            }
        case .unrecorded:
            actualCard(meal, date: date, text: nil)
        case let .suggestion(item):
            if let item {
                mealTicket(item, date: date)
                if isToday { recordButton(meal, date: date, suggestion: item.name) }
                if isToday { shops(item) }
                Text("按示例分量估算主食材的蛋白质。实际用料、过敏原和价格以门店为准。")
                    .font(.footnote).foregroundStyle(Ink.muted)
                Link("营养数据来源 · USDA FoodData Central", destination: Menu.nutritionReference)
                    .font(.footnote)
            } else {
                Panel {
                    Text("暂时没找到合适的" + meal.rawValue).font(.headline)
                    Text("单餐预算 ¥\(store.profile.mealBudget)，已排除你勾选的食材。可以在右上角调整偏好。")
                        .foregroundStyle(Ink.muted)
                }
                if isToday { recordButton(meal, date: date, suggestion: nil) }
            }
        }
    }

    private func recordButton(_ meal: Meal, date: Date, suggestion: String?) -> some View {
        Button {
            selection.selectMeal(meal)
            sheet = .diary(meal, date, saved: nil, suggestion: suggestion)
        } label: {
            Label("记录实际用餐", systemImage: "square.and.pencil")
        }
        .buttonStyle(ActionButton(prominent: false))
        .accessibilityIdentifier("mealDiary." + meal.rawValue)
    }

    private func actualCard(_ meal: Meal, date: Date, text: String?) -> some View {
        Panel {
            Label(meal.rawValue + (text == nil ? " · 还没记" : " · 已记录"),
                  systemImage: text == nil ? meal.icon : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
            if let text {
                Text(text).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("meal.actual")
                Button("修改这餐") {
                    selection.selectMeal(meal)
                    sheet = .diary(meal, date, saved: text, suggestion: nil)
                }.buttonStyle(ActionButton(prominent: false))
                    .accessibilityIdentifier("mealDiary." + meal.rawValue)
            } else {
                Text("想起来吃了什么，随时可以补上。").foregroundStyle(Ink.muted)
                recordButton(meal, date: date, suggestion: nil)
            }
        }
    }

    private func mealTicket(_ item: MealOption, date: Date) -> some View {
        let meal = item.meal
        let high = store.profile.highCarbDays.contains(Weekday.on(date))
        let training = store.trainingBeforeMeal(meal, on: date)
        let count = store.mealChoices(meal, date: date).count
        let paperInk = Color(red: 0.18, green: 0.17, blue: 0.13)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text((training == nil ? "" : "练后") + meal.rawValue + (high ? "  ·  高碳日" : ""))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("示例 ¥\(item.price)").font(.subheadline.monospacedDigit())
            }
            HStack(spacing: 8) {
                Text(item.name).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("meal.suggestion")
                Image("MealBowl").resizable().scaledToFit().frame(width: 76, height: 58)
                    .rotationEffect(.degrees(-6)).accessibilityHidden(true)
            }
            Text(item.ingredients).font(.body).fixedSize(horizontal: false, vertical: true)
            Text(item.protein.label).font(.subheadline.bold())
                .accessibilityIdentifier("meal.protein")
            if !item.allergens.isEmpty {
                Text("含 " + item.allergens.sorted().joined(separator: "、")).font(.subheadline)
                    .foregroundStyle(Color(red: 0.53, green: 0.22, blue: 0.07))
            }
            if let training, let finish = training.finishedAt {
                Text(finish.formatted(date: .omitted, time: .shortened) + " 练完了" + training.name)
                    .font(.subheadline)
            }
            if count > 1 {
                Rectangle().fill(paperInk.opacity(0.25)).frame(height: 1)
                Button {
                    selection.selectMeal(meal)
                    sheet = .list(meal, date)
                } label: {
                    HStack {
                        Label("换一份", systemImage: "arrow.triangle.2.circlepath").bold()
                        Spacer()
                        Text("还有 \(count - 1) 份").font(.subheadline)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("meal.choose")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(paperInk)
        .background(Color(red: 0.94, green: 0.904, blue: 0.824), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func shops(_ item: MealOption) -> some View {
        HStack {
            Text("外卖").font(.headline)
            Spacer()
            ForEach(MealCity.allCases, id: \.self) { city in
                Button {
                    store.chooseMealCity(city)
                } label: {
                    if store.data.mealCity == city {
                        Label(city.rawValue, systemImage: "checkmark")
                    } else { Text(city.rawValue) }
                }.frame(minHeight: 44)
            }
        }
        if let city = store.data.mealCity {
            let match = MealShops.match(food: item.id, city: city, personal: store.data.mealShops)
            if let match, let url = match.shop.destination {
                Button("去" + match.shop.name + "点餐") {
                    openURL(url) { accepted in if !accepted { shopError = true } }
                }.buttonStyle(ActionButton())
                Text((match.personal ? "我的店铺链接" : "门店菜单") + " · " + (url.host ?? ""))
                    .font(.footnote).foregroundStyle(Ink.muted)
            } else {
                Button("找附近外卖") { sheet = .delivery(MealDeliveryRequest(item: item, city: city)) }
                    .buttonStyle(ActionButton())
            }
            Button(match == nil ? "添加常点店铺" : "管理店铺链接") { sheet = .shop(item, city) }
                .frame(minHeight: 44)
        } else {
            Text("选好城市，就能为这道菜保存常点的店。").font(.subheadline).foregroundStyle(Ink.muted)
        }
    }

    @ViewBuilder
    private func editor(_ route: MealSheet) -> some View {
        switch route {
        case let .diary(meal, date, saved, suggestion):
            EatenMealEditor(meal: meal, day: date, saved: saved, suggestion: suggestion)
        case let .list(meal, date):
            MealOptionsView(meal: meal, day: date)
        case .settings: DietSettings(profile: store.profile)
        case let .delivery(request): MealDeliveryView(request: request)
        case let .shop(item, city):
            MealShopEditor(item: item, city: city, saved: store.data.mealShops?[city.rawValue]?[item.id])
        }
    }
}

private struct MealOptionsView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    let day: Date
    @State private var error: String?

    var body: some View {
        let selected = store.selectedMeal(meal, date: day)?.id
        Screen {
            if let error { Text(error).foregroundStyle(Ink.warning) }
            ForEach(store.mealChoices(meal, date: day)) { option in
                Button {
                    if store.chooseMeal(option.id, for: meal, date: day) { dismiss() }
                    else { error = store.storageError ?? "这餐的日期或记录有变化，请返回重新查看。" }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(option.name).font(.headline)
                            if selected == option.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.accent) }
                            Spacer()
                            Text("约 ¥\(option.price)").font(.subheadline)
                        }
                        Text(option.protein.label).font(.subheadline).foregroundStyle(Ink.muted)
                        if !option.allergens.isEmpty {
                            Text("含 " + option.allergens.sorted().joined(separator: "、"))
                                .font(.footnote).foregroundStyle(Ink.warning)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("mealOption." + option.id)
                Divider()
            }
        }
        .navigationTitle("换一份" + meal.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }
}

private struct EatenMealEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    let day: Date
    let saved: String?
    let suggestion: String?
    @State private var text: String
    @State private var confirmingRemoval = false
    @State private var message: String?
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 96

    private var canSave: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 120
    }

    init(meal: Meal, day: Date, saved: String?, suggestion: String?) {
        self.meal = meal
        self.day = day
        self.saved = saved
        self.suggestion = suggestion
        _text = State(initialValue: saved ?? "")
    }

    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(day.formatted(date: .long, time: .omitted)).foregroundStyle(Ink.muted)
                    Spacer()
                    Text("\(text.count) / 120 字")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(text.count > 120 ? Ink.warning : Ink.muted)
                }
                TextEditor(text: $text)
                    .font(.body).frame(height: editorHeight)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("实际吃了什么")
                    .accessibilityIdentifier("meal.actualField")
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("实际吃了什么").foregroundStyle(Ink.muted)
                                .padding(.horizontal, 5).padding(.vertical, 8)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .padding(8)
                    .background(Ink.surface, in: RoundedRectangle(cornerRadius: 12))
            }
            if let suggestion, text.isEmpty {
                Button("填入推荐餐名 · " + suggestion) { text = suggestion }
                    .frame(minHeight: 44).accessibilityIdentifier("meal.useSuggestion")
            }
            if text.count > 120 { Text("最多可写 120 个字").foregroundStyle(Ink.warning) }
            if saved != nil {
                Button("删除这餐记录", role: .destructive) { confirmingRemoval = true }
                    .frame(minHeight: 44)
            }
            if let message { Text(message).foregroundStyle(Ink.warning) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("保存用餐记录") { save(text) }
                .buttonStyle(ActionButton())
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.45)
                .accessibilityIdentifier("meal.save")
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Ink.background)
        }
        .navigationTitle("记录" + meal.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        .confirmationDialog("删除这餐记录？", isPresented: $confirmingRemoval) {
            Button("删除记录", role: .destructive) { save(nil) }
        }
    }

    private func save(_ value: String?) {
        guard store.eatenMeal(meal, date: day) == saved else {
            message = "这餐的记录已变动，请重新打开核对。"
            return
        }
        if store.recordMeal(meal, date: day, description: value) { dismiss() }
        else { message = store.storageError ?? "请检查日期和用餐内容。" }
    }
}

private struct MealDeliveryRequest: Identifiable {
    let item: MealOption
    let city: MealCity
    var id: String { city.rawValue + item.id }
}

private struct MealDeliveryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var couldNotOpen = false
    let request: MealDeliveryRequest

    var body: some View {
        let keyword = MealShops.deliveryKeyword(for: request.item)
        Screen {
            Panel {
                Text(request.item.name).font(.title2.bold())
                Text(request.item.ingredients).foregroundStyle(Ink.muted)
                Text(request.item.protein.label).font(.subheadline.weight(.semibold))
                Label("搜索词", systemImage: "magnifyingglass")
                Text(keyword).textSelection(.enabled).font(.headline)
                Text("在美团外卖确认 \(request.city.rawValue) 的收货地址，再搜索并查看可配送的门店。").font(.subheadline)
            }
            Button("复制搜索词并打开美团外卖") {
                UIPasteboard.general.string = keyword
                copied = true
                openURL(MealShops.deliveryPage) { accepted in couldNotOpen = !accepted }
            }.buttonStyle(ActionButton())
            if copied {
                Text(couldNotOpen ? "已复制。可在美团外卖 App 粘贴搜索。" : "已复制，打开后粘贴到搜索框。")
                    .font(.footnote)
            }
            if !request.item.allergens.isEmpty {
                Text("这份搭配含 " + request.item.allergens.sorted().joined(separator: "、") + "。实际菜品和配料请向门店确认。")
                    .font(.footnote).foregroundStyle(Ink.warning)
            }
        }
        .navigationTitle("找附近外卖")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
    }
}

private struct MealShopEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let item: MealOption
    let city: MealCity
    let saved: MealShop?
    @State private var name: String
    @State private var link: String

    init(item: MealOption, city: MealCity, saved: MealShop?) {
        self.item = item
        self.city = city
        self.saved = saved
        _name = State(initialValue: saved?.name ?? "")
        _link = State(initialValue: saved?.url ?? "")
    }

    var body: some View {
        let destination = MealShop.link(inShareText: link)
        Form {
            Section(city.rawValue + " · " + item.name) {
                TextField("门店名称（含分店名）", text: $name)
                TextField("粘贴外卖分享文案或点餐链接", text: $link, axis: .vertical)
                    .lineLimit(2...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                if let host = destination?.host {
                    Text("将打开 \(host)").font(.footnote).foregroundStyle(Ink.muted)
                } else if !link.isEmpty {
                    Text("请保留一个完整的 HTTPS 门店或菜品链接。").font(.footnote).foregroundStyle(Ink.warning)
                }
            }
            let shop = MealShop(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                url: destination?.absoluteString ?? "")
            Button("保存店铺链接") { if store.setMealShop(shop, food: item.id, city: city) { dismiss() } }
                .disabled(shop.destination == nil)
            if saved != nil {
                Button("移除我的链接", role: .destructive) { if store.setMealShop(nil, food: item.id, city: city) { dismiss() } }
            }
            if let error = store.storageError { Text(error).foregroundStyle(Ink.warning) }
        }.navigationTitle("常点店铺")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
    }
}

struct DietSettings: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State var profile: Athlete
    private let exclusions = ["鸡蛋", "乳制品", "大豆", "鱼"]

    var body: some View {
        Screen {
            Panel {
                Stepper("单餐预算 ¥\(profile.mealBudget)", value: $profile.mealBudget, in: 10...150, step: 5)
            }
            Panel {
                Text("高碳日 · 可选").font(.headline)
                Text("独立于训练计划，可以随时调整。").font(.subheadline).foregroundStyle(Ink.muted)
                WeekPicker(days: $profile.highCarbDays)
            }
            Panel {
                Text("需要避开的食材").font(.headline)
                ForEach(exclusions, id: \.self) { item in
                    Toggle(item, isOn: Binding(
                        get: { profile.exclusions.contains(item) },
                        set: { enabled in
                            if enabled { profile.exclusions.insert(item) } else { profile.exclusions.remove(item) }
                        }
                    ))
                }
            }
            Button("保存饮食偏好") {
                if store.updateDiet(profile) { dismiss() }
            }.buttonStyle(ActionButton())
        }
        .navigationTitle("饮食偏好")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CommunityView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var local = false
    @State private var composing = false
    @State private var sharing: Post?
    @State private var publishing: Post?
    @State private var deleteID: UUID?

    init(showLocal: Bool = false) {
        _local = State(initialValue: showLocal)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("社区内容", selection: $local) {
                Text("社区动态").tag(false)
                Text("本机手记").tag(true)
            }.pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 6)
            if local { journal } else { CommunityTimeline() }
        }
        .background(Ink.background)
        .navigationTitle("社区")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $publishing) { post in
            NavigationStack {
                CommunityTimeline(draft: CommunityDraft(post: post, photoURL: post.hasPhoto == true ? store.photoURL(for: post) : nil))
                    .navigationTitle("发布训练心得")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { publishing = nil } } }
            }
        }
    }

    private var journal: some View {
        Screen {
            Button("写一条训练心得") { composing = true }.buttonStyle(ActionButton())
            if store.data.posts.isEmpty {
                EmptyMessage(title: "还没有训练心得", message: "可以记录今天练了什么，或从训练报告附上一张训练卡。", icon: "text.bubble")
            }
            LazyVStack(spacing: 16) { ForEach(store.data.posts) { post in
                Panel {
                    HStack {
                        Text(TodayView.dateLabel(post.date)).font(.caption).foregroundStyle(Ink.muted)
                        Spacer()
                        SwiftUI.Menu {
                            Button("发到社区") { publishing = post }
                            Button("系统分享") { sharing = post }
                            Button("删除心得", role: .destructive) { deleteID = post.id }
                        } label: {
                            Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("心得选项")
                        }.accessibilityIdentifier("journal.options")
                    }
                    if post.hasPhoto == true { SavedJournalPhoto(url: store.photoURL(for: post)) }
                    if !post.text.isEmpty { Text(post.text).textSelection(.enabled) }
                    if let workout = post.workout {
                        Label(workout.name + " · " + workout.summary, systemImage: "dumbbell")
                            .font(.subheadline).foregroundStyle(Ink.accent)
                    }
                }
            } }
        }
        .sheet(isPresented: $composing) { NavigationStack { PostEditor() } }
        .sheet(item: $sharing) { post in
            JournalShare(post: post, photo: post.hasPhoto == true ? store.photoURL(for: post) : nil)
        }
        .confirmationDialog("删除这条本机心得？", isPresented: Binding(
            get: { deleteID != nil },
            set: { if !$0 { deleteID = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) { if let deleteID { store.removePost(deleteID) } }
            Button("取消", role: .cancel) {}
        }
    }
}

struct PostEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var selection: PhotosPickerItem?
    @State private var photo: JournalPhoto?
    @State private var photoPreview: UIImage?
    @State private var loading = false
    @State private var photoError: String?
    var workout: WorkoutLog?

    var body: some View {
        Screen {
            Panel {
                Text("今天练了什么？").font(.headline)
                TextEditor(text: $text)
                    .frame(minHeight: 115)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("训练心得")
                Text("\(text.count) / 600 字").font(.caption).foregroundStyle(Ink.muted)
                PhotosPicker(selection: $selection, matching: .images) {
                    Label(photo == nil ? "添加训练照片" : "更换照片", systemImage: "photo")
                }.frame(minHeight: 44)
                if loading { ProgressView("正在准备照片") }
                if let photoError { Text(photoError).font(.footnote).foregroundStyle(Ink.warning) }
                if let preview = photoPreview {
                    Image(uiImage: preview).resizable().scaledToFit().accessibilityLabel("待保存照片")
                    Button("移除照片") { photo = nil; photoPreview = nil; selection = nil }
                }
                if let workout {
                    Label("附上 " + workout.name + " 的训练卡", systemImage: "dumbbell")
                        .font(.subheadline).foregroundStyle(Ink.accent)
                }
            }
            Button("保存到本机") {
                if store.addPost(text: text, workout: workout, photo: photo?.jpeg) { dismiss() }
            }.buttonStyle(ActionButton())
                .disabled(loading || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil) || text.count > 600)
        }
        .navigationTitle("写心得")
        .task(id: selection) {
            photoError = nil
            guard let selection else { loading = false; return }
            loading = true
            do {
                let result = try await selection.loadTransferable(type: JournalPhoto.self)
                try Task.checkCancellation()
                guard let result else { throw CocoaError(.fileReadCorruptFile) }
                guard let preview = UIImage(data: result.jpeg) else { throw CocoaError(.fileReadCorruptFile) }
                photo = result
                photoPreview = preview
            } catch {
                guard !Task.isCancelled else { return }
                photoError = "照片读取失败，请重新选择。"
            }
            loading = false
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var showProfile = false
    @State private var showDiet = false
    @State private var showPrivacy = false
    @State private var deleteID: UUID?

    var body: some View {
        Screen {
            Panel {
                Text(store.profile.goal.rawValue).font(.title2.bold())
                Text(store.profile.experience.rawValue + " · " + store.profile.equipment.rawValue)
                    .foregroundStyle(Ink.muted)
                Button("编辑身体资料与训练偏好") { showProfile = true }
                    .buttonStyle(ActionButton(prominent: false))
                Button("饮食偏好") { showDiet = true }.frame(minHeight: 44)
                Button("隐私与本机数据") { showPrivacy = true }.frame(minHeight: 44)
            }
            Text("训练历史").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if store.data.logs.isEmpty {
                EmptyMessage(title: "还没有训练记录", message: "结束一次训练后，可以在这里回看报告。", icon: "clock.arrow.circlepath")
            }
            ForEach(store.data.logs) { log in
                Panel {
                    NavigationLink {
                        ReportView(log: log)
                    } label: {
                        ChoiceRow(title: log.name, subtitle: TodayView.dateLabel(log.date) + " · " + log.summary, icon: "chart.bar")
                    }.buttonStyle(.plain)
                    Button("删除记录", role: .destructive) { deleteID = log.id }
                        .font(.footnote).frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("我的")
        .sheet(isPresented: $showPrivacy) { NavigationStack { PrivacyView() } }
        .sheet(isPresented: $showDiet) { NavigationStack { DietSettings(profile: store.profile) } }
        .sheet(isPresented: $showProfile) { NavigationStack { ProfileEditor(profile: store.profile) } }
        .confirmationDialog("删除这次训练？", isPresented: Binding(
            get: { deleteID != nil },
            set: { if !$0 { deleteID = nil } }
        ), titleVisibility: .visible, presenting: deleteID) { id in
            if store.clips.contains(where: { $0.workoutID == id }) || !store.pendingPhoneClips(for: id).isEmpty {
                Button("删除记录并删除录像", role: .destructive) { store.removeWorkout(id, includingRecordings: true) }
                Button("删除记录，保留录像", role: .destructive) { store.removeWorkout(id) }
            } else {
                Button("删除训练记录", role: .destructive) { store.removeWorkout(id) }
            }
            Button("取消", role: .cancel) {}
        } message: { id in
            let count = store.clips.filter { $0.workoutID == id }.count + store.pendingPhoneClips(for: id).count
            Text(count > 0
                 ? "这次训练有 \(count) 段本机录像。保留的录像之后仍可从录像库打开。关联的本机训练卡会从手记中移除。"
                 : "关联的本机训练卡会从手记中移除，手记文字和照片会保留。")
        }
    }
}

private struct PrivacyView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    private func releaseLink(_ key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    var body: some View {
        Screen {
            if let privacy = releaseLink("FitnessPrivacyPolicyURL"), let support = releaseLink("FitnessSupportURL") {
                Panel {
                    Link("隐私政策", destination: privacy).frame(minHeight: 44)
                    Link("联系支持", destination: support).frame(minHeight: 44)
                }
            }
            Panel {
                Text("本机资料和录像").font(.headline)
                Text("身体资料和饮食偏好用于安排训练与推荐餐食。资料、计划、训练记录、本机手记、照片副本和静音录像保存在 App 的私有目录，并排除在 iCloud 备份之外。")
                Text("录像分析使用设备上的 Apple Vision 和 Core ML。点选训练者后，应用只统计选中目标的可见动作。")
                Text("原始录像会保留镜头拍到的画面，包括可能入镜的旁人。")
            }
            Panel {
                Text("设备连接和点餐").font(.headline)
                Text("扫码连接健身房工位或自己的拍摄设备时，试点服务使用登录身份和临时连接信息配对。摄像头画面在设备和手机之间传输，你选择保存后才会把录像写入本机。")
                Text("打开点餐入口会前往外卖平台或商家页面。定位授权、配送地址和订单由你在外部页面填写或管理。")
            }
            Panel {
                Text("照片、社区和分享").font(.headline)
                Text("从系统相册选图后，应用保存缩小的照片副本。社区使用 ChatGPT 登录。你确认发布后，所选昵称、图文和主动附上的训练卡将保存在社区服务中。有社区访问权限的人可以查看已发布内容。通过系统分享面板分享时，由你选择接收方。")
                Text("社区服务使用登录身份管理发布、点赞、举报和屏蔽记录。可在社区数据页面查看和删除这些数据。")
                NavigationLink {
                    CommunityTimeline(manageData: true)
                        .navigationTitle("社区数据")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("打开社区数据", systemImage: "lock")
                }
            }
            Panel {
                Text("管理本机数据").font(.headline)
                Text("\(store.data.logs.count) 次训练 · \(store.clips.count) 段录像 · \(store.data.posts.count) 条心得")
                Text("可在训练历史、录像库和心得菜单中逐项删除资料。从设备上删除 App 也会清除本机资料。清空会同时重置计划、身体资料和饮食偏好。已发到社区的内容可在社区数据页面管理。")
                Button("清空本机训练数据", role: .destructive) { confirming = true }
            }
        }.navigationTitle("隐私与本机数据")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
        .confirmationDialog("永久清空这台设备上的训练资料和录像？", isPresented: $confirming, titleVisibility: .visible) {
            Button("清空并重新开始", role: .destructive) { if store.resetLocalData() { dismiss() } }
            Button("保留数据", role: .cancel) {}
        }
    }
}

struct ProfileEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State var profile: Athlete
    @State private var height: String
    @State private var weight: String

    init(profile: Athlete) {
        _profile = State(initialValue: profile)
        _height = State(initialValue: profile.height.map { String($0) } ?? "")
        _weight = State(initialValue: profile.weight.map { String($0) } ?? "")
    }

    var body: some View {
        Screen {
            Panel {
                Picker("健身目标", selection: $profile.goal) {
                    ForEach(Goal.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("训练经验", selection: $profile.experience) {
                    ForEach(Experience.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("可用器械", selection: $profile.equipment) {
                    ForEach(Equipment.allCases) { Text($0.rawValue).tag($0) }
                }
                Stepper("每次约 \(profile.minutes) 分钟", value: $profile.minutes, in: 15...90, step: 5)
            }
            Panel {
                TextField("身高（cm，选填）", text: $height).keyboardType(.decimalPad)
                Divider()
                TextField("体重（kg，选填）", text: $weight).keyboardType(.decimalPad)
                Text("身体资料只保存在这台设备。").font(.footnote).foregroundStyle(Ink.muted)
                if invalidBodyData {
                    Text("请输入有效身高和体重，或暂时留空。").font(.footnote).foregroundStyle(Ink.warning)
                }
            }
            Button("保存资料") {
                profile.height = MeasurementInput.value(height)
                profile.weight = MeasurementInput.value(weight)
                if store.saveProfile(profile) { dismiss() }
            }.buttonStyle(ActionButton()).disabled(invalidBodyData)
        }
        .navigationTitle("训练偏好")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var invalidBodyData: Bool {
        MeasurementInput.invalid(height, range: 80...250) || MeasurementInput.invalid(weight, range: 20...400)
    }
}
