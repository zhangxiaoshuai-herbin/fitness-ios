import SwiftUI
import PhotosUI
import UIKit

struct MealsView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var showSettings = false
    @State private var day = Date.now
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
            Text("示例菜单，价格用于演示。实际配料和过敏原以店铺说明为准。")
                .font(.footnote).foregroundStyle(Ink.muted)
            ForEach(Meal.allCases) { meal in
                Panel {
                    Label(meal.rawValue, systemImage: meal.icon).font(.subheadline).foregroundStyle(Ink.muted)
                    if let item = store.selectedMeal(meal, date: day) {
                        Text(item.name).font(.title2.bold())
                        Text(item.ingredients).foregroundStyle(Ink.muted)
                        if let training = store.trainingBeforeMeal(meal, on: day), let finish = training.finishedAt {
                            Text("\(finish.formatted(date: .omitted, time: .shortened)) 完成\(training.name) · \(training.summary)")
                                .font(.subheadline)
                            Text("练后这餐 · " + item.pairing).font(.footnote)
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
                }
            }
        }
        .navigationTitle("今天吃什么")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("偏好") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) { NavigationStack { DietSettings(profile: store.profile) } }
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
        Form {
            Section(city.rawValue + " · " + item.name) {
                TextField("门店名称（含分店名）", text: $name)
                TextField("粘贴门店或菜品的 HTTPS 点餐链接", text: $link)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            }
            let shop = MealShop(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                url: link.trimmingCharacters(in: .whitespacesAndNewlines))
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
        .confirmationDialog("删除这条训练记录和关联的本机训练卡？", isPresented: Binding(
            get: { deleteID != nil },
            set: { if !$0 { deleteID = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) { if let deleteID { store.removeWorkout(deleteID) } }
            Button("取消", role: .cancel) {}
        }
    }
}

private struct PrivacyView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    var body: some View {
        Screen {
            Panel {
                Text("你的训练资料存在哪里").font(.headline)
                Text("身体资料、训练计划、心得、照片与静音录像存放在这台 iPhone 的应用目录中。录像分析使用设备上的 Apple Vision。")
                Text("点选训练者后，应用只统计选中目标的可见动作。原始录像会保留镜头拍到的画面，包括可能入镜的旁人。")
            }
            Panel {
                Text("照片与分享").font(.headline)
                Text("从系统相册选图后，应用保存一份缩小的照片副本。本机手记里的「发到社区」可以预览和编辑所选图文。确认发布后，有社区访问权限的人可以查看昵称和图文。也可以通过系统分享面板自行选择接收方。")
            }
            Panel {
                Text("管理社区数据").font(.headline)
                Text("在社区数据页面，可查看并删除已发布的图文、点赞、举报和屏蔽列表。")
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
                Text("可在训练历史、录像库和心得菜单中逐项删除。清空会同时重置计划、身体资料和饮食偏好。")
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
