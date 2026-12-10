import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var store: FitnessStore
    let session: TrainingSession
    let withinPlan: Bool
    @State private var opened: WorkoutDraft?

    var body: some View {
        Group {
            if let opened { WorkoutRecorder(draft: opened) }
            else {
                Button("打开训练记录") { opened = store.openWorkout(session, withinPlan: withinPlan) }
            }
        }.onAppear {
            if opened == nil { opened = store.openWorkout(session, withinPlan: withinPlan) }
        }
    }
}

private struct WorkoutRecorder: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let draft: WorkoutDraft
    private var workoutID: UUID { draft.id }
    private var session: TrainingSession {
        guard let current = store.data.workoutDraft, current.id == draft.id else { return draft.session }
        return current.session
    }
    private var records: [SetRecord] { store.data.workoutDraft?.id == draft.id ? (store.data.workoutDraft?.sets ?? []) : [] }
    @State private var exerciseIndex = 0
    @State private var manualName = ""
    @State private var reps = 8
    @State private var manualUnit = "次"
    @State private var showMovements = false
    @State private var weight = ""
    @State private var initialized = false
    @State private var saved: WorkoutLog?
    @State private var askToLeave = false
    @State private var showCapture = false
    private var recordedClips: Int { store.clips.filter { $0.workoutID == workoutID }.count }
    private var isActive: Bool { store.data.workoutDraft?.id == workoutID }
    private var canFinish: Bool { isActive && (!records.isEmpty || recordedClips > 0) }

    var body: some View {
        Screen {
            Panel {
                Text(session.name).font(.title2.bold())
                if recordedClips > 0 {
                    NavigationLink {
                        ClipLibrary(workoutID: workoutID)
                    } label: {
                        Label("查看或分析本次录像 · \(recordedClips) 段", systemImage: "film")
                    }.foregroundStyle(Ink.accent)
                } else {
                    Label("可手动记组，也可直接拍摄训练", systemImage: "dumbbell").foregroundStyle(Ink.muted)
                }
                if let exercise {
                    Text("本动作已记 \(records.filter { $0.exercise == exercise.name }.count) 组 / 计划 \(exercise.sets) 组")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                }
            }
            Panel {
                if session.exercises.isEmpty {
                    Button("从动作库选择") { showMovements = true }
                    TextField("动作名称", text: $manualName)
                } else {
                    Picker("当前动作", selection: $exerciseIndex) {
                        ForEach(session.exercises.indices, id: \.self) { index in
                            Text(session.exercises[index].name).tag(index)
                        }
                    }
                    .onChange(of: exerciseIndex) { _, _ in loadExercise() }
                    Button("从动作库添加") { showMovements = true }
                }
                if exercise == nil {
                    Picker("记录单位", selection: $manualUnit) {
                        ForEach(["次","秒","分钟"], id: \.self) { Text($0).tag($0) }
                    }
                }
                if let previous = previousSet {
                    Button("沿用上次同动作 · " + recordLabel(previous)) {
                        reps = previous.reps
                        weight = previous.kilograms.map { String($0) } ?? ""
                    }
                }
                Stepper("本组 \(reps) \(unit)", value: $reps, in: 1...3600)
                if !isTimed {
                    TextField("重量（kg，选填）", text: $weight).keyboardType(.decimalPad)
                    Picker("组间休息", selection: Binding(get: { store.data.restSeconds ?? 90 }, set: { store.setRestSeconds($0) })) {
                        Text("关闭").tag(0)
                        ForEach([30,60,90,120,180], id: \.self) { Text("\($0) 秒").tag($0) }
                    }
                }
                Button("记录一组") {
                    store.addSet(SetRecord(exercise: exerciseName, reps: reps,
                                           kilograms: isTimed ? nil : MeasurementInput.value(weight), timed: isTimed, timeUnit: unit),
                                 to: workoutID, exerciseIndex: exerciseIndex)
                }.buttonStyle(ActionButton())
                    .disabled(!canRecord).opacity(canRecord ? 1 : 0.5)
            }
            if isActive, let end = store.data.workoutDraft?.restEndsAt, end > .now {
                RestCountdown(end: end) {
                    store.skipRest(in: workoutID)
                }
                .id(end)
            }
            if !records.isEmpty {
                Panel {
                    Text("已完成 \(records.count) 组").font(.headline)
                    ForEach(records.reversed()) { record in
                        HStack {
                            Text(record.exercise)
                            Spacer()
                            Text(recordLabel(record))
                                .foregroundStyle(Ink.muted).monospacedDigit()
                        }.font(.subheadline)
                    }
                    Button("撤销上一组") { store.undoSet(in: workoutID) }
                        .font(.subheadline)
                }
            }
            Button("选择拍摄方式") { showCapture = true }
                .buttonStyle(ActionButton(prominent: false))
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("训练中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("结束训练", action: finish)
                    .accessibilityLabel("结束并查看报告")
                    .accessibilityIdentifier("workout.finish")
                    .disabled(!canFinish)
            }
            ToolbarItem(placement: .topBarLeading) {
                Button("返回") {
                    if !isActive { dismiss() }
                    else if canFinish { askToLeave = true }
                    else if store.discardWorkout(workoutID) { dismiss() }
                }
            }
        }
        .confirmationDialog("离开本次训练？", isPresented: $askToLeave, titleVisibility: .visible) {
            Button("保留进度并返回") { dismiss() }
            Button("放弃本次训练", role: .destructive) { if store.discardWorkout(workoutID) { dismiss() } }
            Button("继续训练", role: .cancel) {}
        } message: {
            Text(recordedClips > 0 ? "保留后可从首页继续。放弃会清除本次组数，已保存的录像仍在录像库。" : "已记录的组数可以留到下次继续。")
        }
        .sheet(isPresented: $showCapture) { NavigationStack { CaptureView(workoutID: workoutID) } }
        .sheet(isPresented: $showMovements) {
            MovementPicker(actionTitle: "记录这个动作") { move in
                if !session.exercises.isEmpty {
                    if let index = store.selectMovement(move, in: workoutID) {
                        exerciseIndex = index
                        loadExercise()
                    }
                    return
                }
                manualName = move.name
                manualUnit = move.unit
                reps = move.startingAmount
                weight = ""
            }
        }
        .sheet(item: $saved, onDismiss: { dismiss() }) { log in
            NavigationStack {
                ReportView(log: log, presented: true)
            }
        }
        .onAppear {
            guard let current = store.data.workoutDraft, current.id == draft.id else {
                if saved == nil { dismiss() }
                return
            }
            guard !initialized else { return }
            initialized = true
            exerciseIndex = current.exerciseIndex
            loadExercise()
            if session.exercises.isEmpty, let last = current.sets.last {
                manualName = last.exercise; manualUnit = last.unit
                reps = last.reps
                weight = last.kilograms.map { String($0) } ?? ""
            }
        }
    }

    private var exercise: Exercise? {
        session.exercises.indices.contains(exerciseIndex) ? session.exercises[exerciseIndex] : nil
    }

    private var exerciseName: String {
        (exercise?.name ?? manualName).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canRecord: Bool {
        isActive && !exerciseName.isEmpty && (isTimed || !MeasurementInput.invalid(weight, range: 0...1000))
    }
    private var unit: String { exercise?.unit ?? manualUnit }
    private var isTimed: Bool { unit != "次" }
    private var previousSet: SetRecord? {
        guard !exerciseName.isEmpty else { return nil }
        let name = LibraryMovement.recordName(exerciseName)
        let matches: (SetRecord) -> Bool = { LibraryMovement.recordName($0.exercise) == name && $0.unit == unit }
        guard let log = store.data.logs.first(where: { $0.sets.contains(where: matches) }) else { return nil }
        let previous = log.sets.filter(matches)
        return previous[min(records.filter(matches).count, previous.count - 1)]
    }

    private func loadExercise() {
        if let exercise {
            reps = exercise.reps
            weight = exercise.kilograms.map { $0.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never)) } ?? ""
        }
    }

    private func finish() {
        guard saved == nil, canFinish else { return }
        saved = store.finishWorkout(workoutID)
    }
}

private struct RestCountdown: View {
    let end: Date
    let skip: () -> Void
    @State private var expired = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let now = Date.now
        Group {
            if !expired && now < end {
                HStack {
                    Label("组间休息", systemImage: "timer")
                    Text(timerInterval: now...end, countsDown: true, showsHours: false)
                        .monospacedDigit()
                        .foregroundStyle(Ink.accent)
                    Spacer()
                    Button("跳过休息", action: skip)
                }
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            let remaining = end.timeIntervalSinceNow
            if remaining > 0 {
                do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            }
            expired = true
        }
    }
}

struct ReportView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var showShare = false
    let log: WorkoutLog
    var presented = false

    var body: some View {
        Screen {
            Panel {
                Text(log.name).font(.title2.bold())
                Text(TodayView.dateLabel(log.date)).font(.subheadline).foregroundStyle(Ink.muted)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading, spacing: 12) {
                    if !log.sets.isEmpty { metric(log.sets.count, "手记组数") }
                    if log.repetitions > 0 { metric(log.repetitions, "完成次数") }
                    if log.activityMinutes > 0 { metric(log.activityMinutes, "活动分钟") }
                    if log.activitySeconds > 0 { metric(log.activitySeconds, "活动秒数") }
                    if let count = log.capturedClips, count > 0 { metric(count, "录制片段") }
                }
                if !log.sets.isEmpty {
                    if log.weightedVolume > 0 {
                        Text("已填负重的训练容量 · \(log.weightedVolume.formatted()) kg").font(.subheadline)
                    }
                    Label("组次和重量来自手动记录。", systemImage: "pencil")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            ForEach(exercises, id: \.self) { exercise in
                Panel {
                    Text(exercise).font(.headline)
                    let entries = log.sets.filter { $0.exercise == exercise }
                    ForEach(entries.indices, id: \.self) { index in
                        let record = entries[index]
                        HStack {
                            Text("第 \(index + 1) 组")
                            Spacer()
                            Text(recordLabel(record)).foregroundStyle(Ink.muted).monospacedDigit()
                        }
                    }
                }
            }
            let clips = store.clips.filter { $0.workoutID == log.id }
            if !clips.isEmpty {
                Panel {
                    Text("录像分析").font(.headline)
                    ForEach(clips) { clip in
                        NavigationLink {
                            ClipAnalysisView(clip: clip)
                        } label: {
                            ChoiceRow(title: clip.station, subtitle: store.analysisLabel(for: clip),
                                      icon: "figure.strengthtraining.traditional")
                        }.buttonStyle(.plain)
                    }
                }
                NavigationLink { ClipLibrary(workoutID: log.id) } label: { Text("回看本次录像") }
                    .buttonStyle(ActionButton(prominent: false))
            }
            Button("写训练心得") { showShare = true }.buttonStyle(ActionButton())
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("训练报告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if presented { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .sheet(isPresented: $showShare) { NavigationStack { PostEditor(workout: log) } }
    }

    private var exercises: [String] {
        log.sets.reduce(into: [String]()) { names, record in
            if !names.contains(record.exercise) { names.append(record.exercise) }
        }
    }

    private func metric(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(value)").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .monospacedDigit().foregroundStyle(Ink.accent)
            Text(label).font(.subheadline).foregroundStyle(Ink.muted)
        }.accessibilityElement(children: .combine)
    }
}

private func recordLabel(_ record: SetRecord) -> String {
    if record.timed == true { return "\(record.reps) \(record.unit)" }
    guard let kg = record.kilograms else { return "\(record.reps) 次" }
    return "\(record.reps) 次 · " + kg.formatted(.number.precision(.fractionLength(0...2))) + " kg"
}

struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss
    var workoutID: UUID?

    var body: some View {
        Screen {
            ForEach(CaptureSource.allCases) { source in
                NavigationLink {
                    if source == .phone { PhoneCaptureView(workoutID: workoutID) }
                    else { CaptureDetails(source: source) }
                } label: {
                    Panel {
                        ChoiceRow(title: source.rawValue, subtitle: subtitle(source), icon: source.icon)
                    }
                }.buttonStyle(.plain)
            }
            NavigationLink { ClipLibrary() } label: { Text("本机录像") }
                .buttonStyle(ActionButton(prominent: false))
        }
        .navigationTitle("训练拍摄")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
    }

    private func subtitle(_ source: CaptureSource) -> String {
        switch source {
        case .phone: "按器械虚线校准，在本机录下训练"
        case .gym: "工位扫码与临时绑定待联调"
        case .owned: "设备配对与录像同步待联调"
        }
    }
}

struct CaptureDetails: View {
    let source: CaptureSource

    var body: some View {
        Screen {
            switch source {
            case .phone:
                PhoneCaptureView(workoutID: nil)
            case .gym:
                EmptyMessage(title: "合作工位待联调", message: "将来可扫器械旁屏幕上的二维码，临时使用共享相机。", icon: source.icon)
            case .owned:
                EmptyMessage(title: "自购设备待联调", message: "将来可在首次配对后，从这里连接自己的训练相机。", icon: source.icon)
            }
        }
        .navigationTitle(source.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}
