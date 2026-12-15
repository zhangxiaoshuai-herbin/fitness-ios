import SwiftUI

enum MainTab: Hashable {
    case today, training, food, community, profile
}

@main
struct FitnessApp: App {
    @StateObject private var store: FitnessStore

    init() {
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_ID"], let id = UUID(uuidString: value) {
            let file = URL.applicationSupportDirectory.appending(path: "FitnessUITests/" + id.uuidString + "/state.json")
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_REPORT"] == "1",
               !FileManager.default.fileExists(atPath: file.path) {
                // Synthetic metadata only, scoped to an isolated simulator test account.
                let log = WorkoutLog(id: UUID(), date: .now, name: "录像核对测试", sets: [],
                                     withinPlan: false, capturedClips: 3)
                let clips = [8, 9, nil].map { count in
                    TrainingClip(station: GymStation.legPress.rawValue, workoutID: log.id, confirmedRepetitions: count)
                }
                let data = AppData(didDismissOnboarding: true, logs: [log], clips: clips)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
            }
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_WINDOW"] == "1",
               !FileManager.default.fileExists(atPath: file.path),
               let source = Bundle.main.url(forResource: "squat-observed", withExtension: "mp4") {
                let log = WorkoutLog(id: UUID(), date: .now, name: "录像选段测试", sets: [],
                                     withinPlan: false, capturedClips: 1)
                var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: log.id)
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_TEMPO"] == "1" {
                    // Rounded macOS Vision timestamps for this fixture, run 49540880165.
                    // The simulator tests playback separately from the native model.
                    let cycles = [
                        ObservedCycle(start: 1.1243, bent: 1.4993, end: 3.2493),
                        ObservedCycle(start: 4.3743, bent: 4.7493, end: 6.3743),
                        ObservedCycle(start: 7.4993, bent: 7.8743, end: 9.2493)
                    ]
                    clip.review = MotionReview(start: 0.041, end: 9.8743, completions: cycles.map(\.end),
                                               visibleSamples: 80, samples: 80, interrupted: false, cycles: cycles)
                }
                let data = AppData(didDismissOnboarding: true, logs: [log], clips: [clip])
                let folder = file.deletingLastPathComponent().appending(path: "Clips")
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: source, to: folder.appending(path: clip.id.uuidString + ".mov"))
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
            }
            _store = StateObject(wrappedValue: FitnessStore(stateURL: file))
            return
        }
        #endif
        _store = StateObject(wrappedValue: FitnessStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: "zh-Hans-CN"))
                .tint(Ink.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = MainTab.today
    @State private var mealFocus: Meal?

    var body: some View {
        ZStack {
            Ink.background.ignoresSafeArea()
            if !store.data.didDismissOnboarding {
                NavigationStack {
                    OnboardingView {
                        store.skipOnboarding()
                    }
                }
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack { TodayView(selection: $selectedTab, mealFocus: $mealFocus) }
                        .tabItem { Label("今天", systemImage: "calendar") }.tag(MainTab.today)
                    NavigationStack { TrainingView() }
                        .tabItem { Label("训练", systemImage: "dumbbell") }.tag(MainTab.training)
                    NavigationStack { MealsView(mealFocus: $mealFocus) }
                        .tabItem { Label("饮食", systemImage: "fork.knife") }.tag(MainTab.food)
                    NavigationStack { CommunityView() }
                        .tabItem { Label("社区", systemImage: "person.2") }.tag(MainTab.community)
                    NavigationStack { ProfileView() }
                        .tabItem { Label("我的", systemImage: "person.crop.circle") }.tag(MainTab.profile)
                }
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await store.recoverPendingPhoneClips() }
        }
        .onAppear {
            store.archiveCurrentWeek()
            if scenePhase == .active { store.resumePendingAnalyses() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.archiveCurrentWeek()
                store.resumePendingAnalyses()
            } else if phase == .background {
                store.pauseAnalysesForBackground()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            // Under pressure release the paused Vision/AVFoundation buffers.
            if store.analysisActivity.isPaused { store.suspendPendingAnalyses() }
        }
        .alert("本机存储", isPresented: Binding(
            get: { store.storageError != nil },
            set: { if !$0 { store.storageError = nil } }
        )) {
            Button("好") { store.storageError = nil }
        } message: {
            Text(store.storageError ?? "")
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var path: Flow?
    @State private var profile = Athlete()
    @State private var days: Set<Weekday> = [.monday, .wednesday, .friday]
    @State private var split: WeekSplit = .balanced
    @State private var height = ""
    @State private var weight = ""
    let onSkip: () -> Void

    private enum Flow { case guided, own }

    var body: some View {
        Screen {
            if let path {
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
                TrainingAvailability(profile: profile, days: $days, split: $split, guided: path == .guided)
                Panel {
                    Text("身体资料").font(.headline)
                    TextField("身高（cm，选填）", text: $height).keyboardType(.decimalPad)
                    Divider()
                    TextField("体重（kg，选填）", text: $weight).keyboardType(.decimalPad)
                    if invalidBodyData {
                        Text("请输入有效身高和体重，或暂时留空。").font(.footnote).foregroundStyle(Ink.warning)
                    }
                }
                Panel {
                    DisclosureGroup("标记高碳日（选填）") {
                        Text("按你自己的饮食安排选择日期。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                            .padding(.vertical, 8)
                        WeekPicker(days: $profile.highCarbDays)
                    }
                }
                if path == .guided {
                    NavigationLink {
                        SuggestedWeek(profile: withMeasurements(), days: days, split: split, onboarding: true)
                    } label: { Text("预览我的训练周") }
                    .buttonStyle(ActionButton())
                    .disabled(days.isEmpty || invalidBodyData)
                    .opacity(days.isEmpty || invalidBodyData ? 0.5 : 1)
                } else {
                    NavigationLink {
                        PlanEditor(draft: Plan(rotationDays: days), initialProfile: withMeasurements())
                    } label: {
                        Text("录入我的计划")
                    }
                    .buttonStyle(ActionButton())
                    .disabled(invalidBodyData)
                }
                Button("返回选择") { self.path = nil }
                    .buttonStyle(ActionButton(prominent: false))
            } else {
                Text("安排你的第一周")
                    .font(.system(.largeTitle, design: .default, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Text("选择一种开始方式。之后可以随时调整训练和饮食安排。")
                    .foregroundStyle(Ink.muted)
                Button {
                    path = .guided
                } label: {
                    Panel {
                        ChoiceRow(title: "帮我安排", subtitle: "根据可用时间和器械生成训练日历", icon: "calendar.badge.plus")
                    }
                }.buttonStyle(.plain)
                Button {
                    path = .own
                } label: {
                    Panel {
                        ChoiceRow(title: "我有自己的计划", subtitle: "录入训练日，支持固定星期和轮转", icon: "square.and.pencil")
                    }
                }.buttonStyle(.plain)
                Button("先逛逛") { onSkip() }.buttonStyle(ActionButton(prominent: false))
            }
        }
        .navigationTitle(path == nil ? "开始" : "训练偏好")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var invalidBodyData: Bool {
        MeasurementInput.invalid(height, range: 80...250) || MeasurementInput.invalid(weight, range: 20...400)
    }

    private func withMeasurements() -> Athlete {
        var result = profile
        result.height = MeasurementInput.value(height)
        result.weight = MeasurementInput.value(weight)
        return result
    }
}

enum MeasurementInput {
    static func value(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }

    static func invalid(_ text: String, range: ClosedRange<Double>) -> Bool {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return false }
        guard let value = value(input) else { return true }
        return !range.contains(value)
    }
}
