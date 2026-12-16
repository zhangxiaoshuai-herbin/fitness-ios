import SwiftUI
import PhotosUI
import UIKit

struct MealsView: View {
    @Binding var mealFocus: Meal?
    @Environment(\.scenePhase) private var scenePhase
    @State private var previousToday = Date.now
    @State private var firstMeal: Meal?

    private var orderedMeals: [Meal] {
        guard let firstMeal, Calendar.current.isDateInToday(day) else { return Meal.allCases }
        return [firstMeal] + Meal.allCases.filter { $0 != firstMeal }
    }

    private func refreshDate() {
        let now = Date.now
        if diaryMeal == nil && Calendar.current.isDate(day, inSameDayAs: previousToday) {
            day = now
        }
        if !Calendar.current.isDate(previousToday, inSameDayAs: now) { firstMeal = nil }
        if diaryMeal == nil { previousToday = now }
    }

    @EnvironmentObject private var store: FitnessStore
    @State private var showSettings = false
    @State private var day = Date.now
    @State private var diaryMeal: Meal?
    @State private var editingShop: MealOption?
    @State private var delivery: MealDeliveryRequest?

    var body: some View {
        Screen {
            DatePicker("用餐日期", selection: $day, displayedComponents: .date)
            HStack {
                Text("用餐城市")
                Spacer()
                ForEach(MealCity.allCases, id: \.self) { city in
                    Button { store.chooseMealCity(city) } label: {
                        if store.data.mealCity == city {
                            Label(city.rawValue, systemImage: "checkmark")
                        } else { Text(city.rawValue) }
                    }.frame(minHeight: 44)
                }
            }
            if store.profile.highCarbDays.contains(Weekday.on(day)) {
                Label("高碳日", systemImage: "calendar").foregroundStyle(Ink.warning)
            }
            Text("分量和蛋白质按示例食材估算。实际配料、过敏原和价格请向门店确认。")
                .font(.footnote).foregroundStyle(Ink.muted)
            Link("营养数据来源 · USDA FoodData Central", destination: Menu.nutritionReference).font(.footnote)
            ForEach(orderedMeals) { meal in
                Panel {
                    Label(meal.rawValue, systemImage: meal.icon).font(.subheadline).foregroundStyle(Ink.muted)
                    if let item = store.selectedMeal(meal, date: day) {
                        Text(item.name).font(.title2.bold())
                        Text(item.ingredients).foregroundStyle(Ink.muted)
                        Label(item.protein.label, systemImage: "fork.knife")
                            .font(.subheadline.weight(.semibold))
                        if let training = store.trainingBeforeMeal(meal, on: day), let finish = training.finishedAt {
                            Text("练后这餐 · \(finish.formatted(date: .omitted, time: .shortened)) 完成\(training.name)")
                                .font(.subheadline)
                        }
                        if !item.allergens.isEmpty {
                            Text("含 " + item.allergens.sorted().joined(separator: "、"))
                                .font(.footnote).foregroundStyle(Ink.warning)
                        }
                        HStack {
                            Text("示例 ¥\(item.price)").font(.subheadline.weight(.semibold))
                            Spacer()
                            if store.mealChoices(meal, date: day).count > 1 {
                                Button("换一份") { store.switchMeal(meal, date: day) }
                                    .frame(minHeight: 44)
                            }
                        }
                        if let city = store.data.mealCity {
                            if let match = MealShops.match(food: item.id, city: city, personal: store.data.mealShops),
                               let url = match.shop.destination {
                                Text(city.rawValue + (match.personal ? " · 我的店铺链接" : " · 门店菜单")).font(.caption)
                                Link("去" + match.shop.name + "点餐", destination: url).buttonStyle(ActionButton())
                                Button("管理店铺链接") { editingShop = item }
                            } else {
                                Button("找附近外卖") { delivery = MealDeliveryRequest(item: item, city: city) }
                                    .buttonStyle(ActionButton())
                                Button("添加常点店铺") { editingShop = item }
                            }
                        } else {
                            Text("选择用餐城市后，可查看这道餐品的门店。").font(.footnote).foregroundStyle(Ink.muted)
                        }
                    } else {
                        Text("当前预算和偏好下暂无示例餐品")
                        Button("调整饮食偏好") { showSettings = true }.frame(minHeight: 44)
                    }
                    if Calendar.current.startOfDay(for: day) <= Calendar.current.startOfDay(for: .now) {
                        Divider()
                        Button {
                            diaryMeal = meal
                        } label: {
                            ChoiceRow(title: store.eatenMeal(meal, date: day) ?? "记录实际用餐",
                                      subtitle: store.eatenMeal(meal, date: day) == nil ? meal.rawValue : "已吃 · 点此修改",
                                      icon: "fork.knife")
                        }.buttonStyle(.plain).accessibilityIdentifier("mealDiary." + meal.rawValue)
                    }
                }
            }
        }
        .id(firstMeal)
        .onAppear {
            refreshDate()
            if let meal = mealFocus {
                day = .now
                firstMeal = meal
                mealFocus = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshDate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDate() }
        .navigationTitle("今天吃什么")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("偏好") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) { NavigationStack { DietSettings(profile: store.profile) } }
        .sheet(item: $diaryMeal, onDismiss: refreshDate) { meal in
            NavigationStack {
                EatenMealEditor(meal: meal, day: day, saved: store.eatenMeal(meal, date: day),
                                suggestion: store.selectedMeal(meal, date: day)?.name)
            }
        }
        .sheet(item: $delivery) { request in
            NavigationStack { MealDeliveryView(request: request) }
        }
        .sheet(item: $editingShop) { item in
            if let city = store.data.mealCity {
                NavigationStack { MealShopEditor(item: item, city: city, saved: store.data.mealShops?[city.rawValue]?[item.id]) }
            }
        }
    }
}

private struct EatenMealEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    let day: Date
    let saved: String?
    @State private var text: String
    @State private var confirmingRemoval = false
    @State private var message: String?

    init(meal: Meal, day: Date, saved: String?, suggestion: String?) {
        self.meal = meal
        self.day = day
        self.saved = saved
        _text = State(initialValue: saved ?? suggestion ?? "")
    }

    var body: some View {
        Screen {
            Text(day.formatted(date: .long, time: .omitted)).foregroundStyle(Ink.muted)
            TextField("实际吃了什么", text: $text, axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.roundedBorder)
            if text.count > 120 { Text("最多可写 120 个字").foregroundStyle(Ink.warning) }
            Button("保存用餐记录") { save(text) }.buttonStyle(ActionButton())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 120)
            if saved != nil { Button("删除这餐记录", role: .destructive) { confirmingRemoval = true } }
            if let message { Text(message).foregroundStyle(Ink.warning) }
        }
        .navigationTitle("记录" + meal.rawValue)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        .confirmationDialog("删除这餐记录？", isPresented: $confirmingRemoval) {
            Button("删除记录", role: .destructive) { save(nil) }
        }
    }

    private func save(_ value: String?) {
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
