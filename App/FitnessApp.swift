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
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_SHOPS"] == "1",
               !FileManager.default.fileExists(atPath: file.path) {
                // Only seed the isolated account once. Relaunch must read the edited directory.
                let shops: MealShopDirectory = [
                    MealCity.harbin.rawValue: [
                        "tofu": MealShop(name: "松花小馆（示例）", url: "https://harbin.example/tofu"),
                        "chicken": MealShop(name: "北街鸡腿饭（示例）", url: "https://harbin.example/chicken")
                    ],
                    MealCity.beijing.rawValue: [
                        "tofu": MealShop(name: "槐树小馆（示例）", url: "https://beijing.example/tofu")
                    ]
                ]
                let data = AppData(didDismissOnboarding: true, profile: Athlete(exclusions: ["大豆"]),
                                   mealCity: .harbin, mealShops: shops)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
                let diary = FitnessStore(stateURL: file)
                let today = Date.now
                diary.recordMeal(.breakfast, date: today, description: "鸡蛋、小米粥")
                diary.recordMeal(.lunch, date: today, description: "鸡腿杂粮饭")
                diary.recordMeal(.dinner, date: today, description: "牛肉面、青菜")
            }
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_PLANNED_TODAY"] == "1",
               !FileManager.default.fileExists(atPath: file.path) {
                // Seed one session relative to the simulator's local day. A relaunch must
                // read the user's edits from the isolated file, never recreate the plan.
                let first = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_CAPTURE_SQUAT"] == "1" ? "杠铃背蹲" : "徒手深蹲"
                let session = TrainingSession(name: "全身力量", exercises: [
                    Exercise(name: first), Exercise(name: "俯卧撑"), Exercise(name: "单臂哑铃划船")
                ])
                let plan = Plan(fixed: [Weekday.on(.now): session])
                let data = AppData(didDismissOnboarding: true, plan: plan)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
            }
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_RECAP"] == "1",
               !FileManager.default.fileExists(atPath: file.path) {
                let now = Date.now
                let goals = [Exercise(name: "杠铃卧推", sets: 3, reps: 8, kilograms: 40),
                             Exercise(name: "坐姿划船", sets: 2, reps: 10, kilograms: 35),
                             Exercise(name: "平板支撑", sets: 1, reps: 40, timed: true, timeUnit: "秒")]
                let sets = [SetRecord(exercise: "杠铃卧推", reps: 8, kilograms: 40),
                            SetRecord(exercise: "杠铃卧推", reps: 7, kilograms: 40),
                            SetRecord(exercise: "坐姿划船", reps: 10, kilograms: nil),
                            SetRecord(exercise: "平板支撑", reps: 40, kilograms: nil, timed: true, timeUnit: "秒")]
                let log = WorkoutLog(date: now.addingTimeInterval(-2520), name: "上肢力量", sets: sets,
                                     withinPlan: true, finishedAt: now, plannedExercises: goals)
                let previous = WorkoutLog(date: now.addingTimeInterval(-260000), name: "上肢力量",
                                          sets: [7, 6].map { SetRecord(exercise: "杠铃卧推", reps: $0, kilograms: 40) },
                                          withinPlan: true)
                let data = AppData(didDismissOnboarding: true, logs: [log, previous])
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
            }
            if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_REPORT"] == "1",
               !FileManager.default.fileExists(atPath: file.path) {
                // Synthetic metadata only, scoped to an isolated simulator test account.
                var log = WorkoutLog(id: UUID(), date: .now, name: "录像核对测试", sets: [],
                                     withinPlan: false, capturedClips: 3)
                var clips = [8, 9, nil].map { count in
                    TrainingClip(station: GymStation.legPress.rawValue, workoutID: log.id, confirmedRepetitions: count)
                }
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_SUGGESTION"] == "1",
                   let source = Bundle.main.url(forResource: "squat-observed", withExtension: "mp4") {
                    var oldest = TrainingClip(station: GymStation.rack.rawValue, workoutID: log.id)
                    oldest.review = MotionReview(start: 0.041, end: 9.8743, completions: [3.2493, 6.3743, 9.2493],
                                                 visibleSamples: 80, samples: 80, interrupted: false)
                    let folder = file.deletingLastPathComponent().appending(path: "Clips")
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try? FileManager.default.copyItem(at: source, to: folder.appending(path: oldest.id.uuidString + ".mov"))
                    clips[2] = oldest
                }
                log.sets = clips.compactMap { item in
                    guard let reps = item.confirmedRepetitions, let name = item.recordedExerciseName else { return nil }
                    return SetRecord(exercise: name, reps: reps, kilograms: 40, videoClipID: item.id)
                }
                let data = AppData(didDismissOnboarding: true, logs: [log], clips: clips)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(data).write(to: file, options: .atomic)
            }
            let unassigned = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_UNASSIGNED_CLIP"] == "1"
            let sideView = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_LEG_PRESS"] == "1"
            let locating = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_LOCATE"] == "1"
            let sample = locating ? "bench-occluded" : (sideView ? "legpress-observed" : "squat-observed")
            if unassigned || sideView || locating || ProcessInfo.processInfo.environment["FITNESS_UI_TEST_WINDOW"] == "1",
               !FileManager.default.fileExists(atPath: file.path),
               let source = Bundle.main.url(forResource: sample, withExtension: "mp4") {
                var logs: [WorkoutLog] = unassigned ? [] : [
                    WorkoutLog(id: UUID(), date: .now, name: "录像选段测试", sets: [], withinPlan: false, capturedClips: 1)
                ]
                let station: GymStation = locating ? .bench : (sideView ? .legPress : .rack)
                var clip = TrainingClip(station: station.rawValue, workoutID: logs.first?.id,
                                        source: unassigned ? .phone : nil)
                if !unassigned, ProcessInfo.processInfo.environment["FITNESS_UI_TEST_STOP"] == "1" {
                    // Simulated stop on the existing single-person fixture. The
                    // real crossing and identity checks run in RecordedMotionTests.
                    let cycle = ObservedCycle(start: 1.1243, bent: 1.4993, end: 3.2493)
                    clip.review = MotionReview(start: 0.041, end: 3.8743, completions: [cycle.end],
                        visibleSamples: 31, samples: 31, interrupted: true, cycles: [cycle],
                        stopReason: .uncertainMatch, requestedEnd: 9.75)
                } else if !unassigned, ProcessInfo.processInfo.environment["FITNESS_UI_TEST_TEMPO"] == "1" {
                    // Actual squat-observed frames from macOS Vision job 153655623863.
                    // Simulator UI tests replay these samples without running the pose model.
                    let cycles = [
                        ObservedCycle(start: 1.1243, bent: 1.4993, end: 3.2493, bendFrame:
                            BendFrame(time: 2.249333, angle: 61.1536, points: [
                                CGPoint(x: 0.613950, y: 0.745155), CGPoint(x: 0.505133, y: 0.741838),
                                CGPoint(x: 0.564762, y: 0.941885)], requestedTime: 2.291)),
                        ObservedCycle(start: 4.3743, bent: 4.7493, end: 6.3743, bendFrame:
                            BendFrame(time: 5.249333, angle: 63.2044, points: [
                                CGPoint(x: 0.610662, y: 0.736673), CGPoint(x: 0.504166, y: 0.741561),
                                CGPoint(x: 0.564683, y: 0.941058)], requestedTime: 5.291)),
                        ObservedCycle(start: 7.4993, bent: 7.8743, end: 9.2493, bendFrame:
                            BendFrame(time: 8.249333, angle: 59.1286, points: [
                                CGPoint(x: 0.599348, y: 0.741169), CGPoint(x: 0.492535, y: 0.750457),
                                CGPoint(x: 0.563431, y: 0.939128)], requestedTime: 8.291))
                    ]
                    clip.review = MotionReview(start: 0.041, end: 9.8743, completions: cycles.map(\.end),
                                               visibleSamples: 80, samples: 80, interrupted: false, cycles: cycles)
                }
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_QUICK_SET"] == "1" {
                    clip.source = .phone
                }
                // Scripted cue exercises navigation only, not the quality of the movement.
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_CUE"] == "1" {
                    clip.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 1, time: 5.5)
                }
                if !logs.isEmpty, ProcessInfo.processInfo.environment["FITNESS_UI_TEST_REMINDER"] == "1",
                   let name = clip.recordedExerciseName {
                    clip.confirmedRepetitions = 3
                    logs[0].sets = [SetRecord(exercise: name, reps: 3, kilograms: 40, videoClipID: clip.id)]
                }
                var recorded = [clip]
                if !logs.isEmpty, ProcessInfo.processInfo.environment["FITNESS_UI_TEST_FOCUS"] == "1" {
                    // Same licensed file, different simulated observations. The first
                    // clip lies below the fold and the latest clip has no form cue.
                    recorded = (1...4).reversed().map { ordinal in
                        var part = clip
                        part.id = UUID()
                        part.date = clip.date.addingTimeInterval(Double(ordinal - 4) * 60)
                        if ordinal == 1 {
                            part.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 0, time: 2.5)
                        } else if ordinal == 3 {
                            part.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 1, time: 5.5)
                        } else { part.review?.sideViewCue = nil }
                        return part
                    }
                    logs[0] = WorkoutLog(id: logs[0].id, date: .now, name: "杠铃背蹲练习", sets: [],
                                         withinPlan: false, capturedClips: recorded.count)
                }
                var data = AppData(didDismissOnboarding: true, logs: logs, clips: recorded)
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_DRAFT_SET"] == "1", let id = logs.first?.id {
                    data.logs = []
                    data.workoutDraft = WorkoutDraft(id: id, startedAt: .now,
                        session: TrainingSession(name: "杠铃背蹲练习"), withinPlan: false)
                }
                let folder = file.deletingLastPathComponent().appending(path: "Clips")
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for part in recorded {
                    try? FileManager.default.copyItem(at: source, to: folder.appending(path: part.id.uuidString + ".mov"))
                }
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
        // Give the exit its own hit region. A safe-area inset still lets the
        // scroll view extend behind it even when the content starts lower.
        VStack(spacing: 0) {
            if path == nil { welcomeHeader }
            preferences
        }
        .background(Ink.background)
        .navigationTitle("训练偏好")
        .toolbar(path == nil ? .hidden : .visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var welcomeHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "dumbbell.fill")
                .font(.body.bold()).rotationEffect(.degrees(-17))
                .frame(width: 34, height: 34)
                .foregroundStyle(Ink.background)
                .background(Ink.accent, in: RoundedRectangle(cornerRadius: 11))
            Text("健身日历").font(.headline)
            Spacer()
            Button(action: onSkip) {
                Text("先逛逛")
                    .font(.subheadline).foregroundStyle(Ink.muted)
                    .frame(minWidth: 64, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 540)
        .padding(.horizontal, 20)
        .padding(.top, 10).padding(.bottom, 9)
        .frame(maxWidth: .infinity)
        .background(Ink.background)
    }

    private var preferences: some View {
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
                Color.clear.aspectRatio(1.14, contentMode: .fit)
                    .background { DiaryPhoto(name: "note-log") }
                    .overlay {
                        LinearGradient(colors: [.clear, .black.opacity(0.08), .black.opacity(0.80)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("这周，").font(.title2.weight(.medium))
                            Text("哪几天有空练？").font(.largeTitle.bold())
                        }.padding(21).foregroundStyle(.white)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 9) {
                    Text("安排你的第一周").font(.title2.bold())
                    Text("选好日子和器械，先看看每天练什么。动作、重量和组数都能自己改。")
                        .font(.subheadline).foregroundStyle(Ink.muted).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.top, 5)
                Button("帮我安排") { path = .guided }
                    .buttonStyle(ActionButton())
                Button { path = .own } label: {
                    HStack {
                        Image(systemName: "square.and.pencil")
                        Text("我有自己的计划")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.font(.headline).frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.horizontal, 8)
            }
        }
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
