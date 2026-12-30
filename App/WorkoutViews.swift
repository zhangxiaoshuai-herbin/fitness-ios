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

struct WorkoutRecorder: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let draft: WorkoutDraft
    private var workoutID: UUID { draft.id }
    private var session: TrainingSession {
        guard let current = store.data.workoutDraft, current.id == draft.id else { return draft.session }
        return current.session
    }
    private var records: [SetRecord] { store.data.workoutDraft?.id == draft.id ? (store.data.workoutDraft?.sets ?? []) : [] }
    private var exerciseIndex: Int {
        guard let current = store.data.workoutDraft, current.id == workoutID else { return draft.exerciseIndex }
        return current.exerciseIndex
    }
    @State private var manualName = ""
    @State private var reps = 8
    @State private var manualUnit = "次"
    @State private var showMovements = false
    @State private var editingSet: SetRecord?
    @State private var weight = ""
    @State private var initialized = false
    @State private var saved: WorkoutLog?
    @State private var askToLeave = false
    @State private var showCapture = false
    private var recordedClips: Int { store.clips.filter { $0.workoutID == workoutID }.count }
    private var hasPendingClips: Bool { !store.pendingPhoneClips(for: workoutID).isEmpty }
    private var isActive: Bool { store.data.workoutDraft?.id == workoutID }
    private var canFinish: Bool { isActive && (!records.isEmpty || recordedClips > 0) }
    private var leaveMessage: String {
        if hasPendingClips { return "录像还在等待保存。保留进度后，恢复的录像仍会关联这次训练。" }
        if recordedClips > 0 { return "保留后可从首页继续。放弃会清除本次组数，已保存的录像仍在录像库。" }
        return records.isEmpty ? "保留后可从当前动作接着练。" : "已记录的组数可以留到下次继续。"
    }

    var body: some View {
        if let saved {
            ReportView(log: saved, presented: true)
                .navigationBarBackButtonHidden(true)
        } else {
            recorder
        }
    }

    private var recorder: some View {
        Screen {
            Panel {
                Text(session.name).font(.title2.bold())
                if recordedClips > 0 {
                    NavigationLink {
                        ClipLibrary(workoutID: workoutID)
                    } label: {
                        Label("查看或分析本次录像 · \(recordedClips) 段", systemImage: "film")
                    }.foregroundStyle(Ink.accent)
                } else if hasPendingClips {
                    NavigationLink("查看待保存录像") { ClipLibrary(workoutID: workoutID) }
                } else {
                    Label("可手动记组，也可直接拍摄训练", systemImage: "dumbbell").foregroundStyle(Ink.muted)
                }
                if let exercise {
                    let count = records.filter { $0.exercise == exercise.name && $0.unit == exercise.unit }.count
                    if let date = draft.referenceDate {
                        Text("参考 " + TodayView.dateLabel(date) + " · 本动作已记 \(count) 组")
                            .font(.subheadline).foregroundStyle(Ink.muted)
                    } else {
                        Text("本动作已记 \(count) 组 / 计划 \(exercise.sets) 组")
                            .font(.subheadline).foregroundStyle(Ink.muted)
                    }
                }
            }
            Panel {
                if session.exercises.isEmpty {
                    Button("从动作库选择") { showMovements = true }
                    TextField("动作名称", text: $manualName)
                } else {
                    Picker("当前动作", selection: Binding(
                        get: { exerciseIndex },
                        set: { store.selectWorkoutExercise(at: $0, in: workoutID) }
                    )) {
                        ForEach(session.exercises.indices, id: \.self) { index in
                            let option = session.exercises[index]
                            let dose = "\(option.sets) 组 × \(option.reps) \(option.unit)"
                            let load = option.kilograms.map { " · " + $0.formatted() + " kg" } ?? ""
                            Text(draft.referenceDate == nil ? option.name : "\(option.name) · \(dose)\(load)").tag(index)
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
                if !exerciseName.isEmpty {
                    let action = TrainingReview.Action(exerciseName, unit)
                    MovementReminderButton(action: action, placement: .workout).id(action)
                }
                let visits = TrainingReview.visits(for: exerciseName, unit: unit, before: draft.startedAt, in: store.data.logs)
                if let last = visits.first {
                    let sameSets = records.filter { $0.unit == unit && LibraryMovement.nameKey($0.exercise) == LibraryMovement.nameKey(exerciseName) }
                    let previous = last.sets[min(sameSets.count, last.sets.count - 1)]
                    Button("沿用上次同动作 · " + recordLabel(previous)) {
                        useSet(previous)
                    }
                    NavigationLink("查看动作历史（\(visits.count) 次）") {
                        MovementHistoryView(name: exerciseName, unit: unit, visits: visits, select: useSet)
                    }
                    .accessibilityIdentifier("workout.history")
                }
                Stepper("本组 \(reps) \(unit)", value: $reps, in: 1...3600)
                if !isTimed {
                    HStack(spacing: 10) {
                        Text("本组重量").fixedSize(horizontal: true, vertical: false)
                        TextField("选填", text: $weight)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .padding(.horizontal, 12)
                            .frame(minWidth: 78, minHeight: 44)
                            .background(Ink.background, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("重量（kg，选填）")
                            .accessibilityIdentifier("workout.weight")
                        Text("kg").foregroundStyle(Ink.muted)
                    }
                    if MeasurementInput.invalid(weight, range: 0...1000) {
                        Text("请填写 0 到 1000 kg 之间的数字，也可以留空。")
                            .font(.footnote).foregroundStyle(Ink.warning)
                    }
                    HStack {
                        Text("组间休息")
                        Spacer()
                        Picker("组间休息", selection: Binding(get: { store.data.restSeconds ?? 90 }, set: { store.setRestSeconds($0) })) {
                            Text("关闭").tag(0)
                            ForEach([30,60,90,120,180], id: \.self) { Text("\($0) 秒").tag($0) }
                        }
                        .labelsHidden()
                        .accessibilityIdentifier("workout.restSetting")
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
                RestCountdown(end: end, adjust: { seconds in
                    store.adjustCurrentRest(in: workoutID, by: seconds)
                }, skip: { store.skipRest(in: workoutID) })
                .id(end)
            }
            if !records.isEmpty {
                Panel {
                    Text("已完成 \(records.count) 组").font(.headline)
                    ForEach(Array(records.enumerated().reversed()), id: \.element.id) { index, record in
                        Button {
                            editingSet = record
                        } label: {
                            HStack {
                                Text("\(index + 1)").foregroundStyle(Ink.muted).monospacedDigit()
                                Text(record.exercise)
                                Spacer()
                                Text(recordLabel(record)).foregroundStyle(Ink.muted).monospacedDigit()
                                Image(systemName: "pencil").foregroundStyle(Ink.accent)
                            }
                            .font(.subheadline)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("更正第 \(index + 1) 组，\(record.exercise)，\(recordLabel(record))")
                        .accessibilityIdentifier("workout.correctSet")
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
                    else if canFinish || hasPendingClips || exerciseIndex != 0 { askToLeave = true }
                    else if store.discardWorkout(workoutID) { dismiss() }
                }
            }
        }
        .confirmationDialog("离开本次训练？", isPresented: $askToLeave, titleVisibility: .visible) {
            Button("保留进度并返回") { dismiss() }
            Button("放弃本次训练", role: .destructive) { if store.discardWorkout(workoutID) { dismiss() } }
            Button("继续训练", role: .cancel) {}
        } message: {
            Text(leaveMessage)
        }
        .onChange(of: records) { before, after in
            // Refresh an unchanged input only when its source set was corrected.
            guard before.count == after.count, draft.referenceDate == nil,
                  let newest = latestSet(name: exerciseName, unit: unit),
                  let old = before.first(where: { $0.id == newest.id }), old != newest,
                  reps == old.reps, !MeasurementInput.invalid(weight, range: 0...1000),
                  MeasurementInput.value(weight) == old.kilograms else { return }
            useSet(newest)
        }
        .sheet(item: $editingSet) { record in
            NavigationStack {
                SetCorrectionView(workoutID: workoutID, record: record, duringWorkout: true)
            }
        }
        .sheet(isPresented: $showCapture) {
            NavigationStack { CaptureView(workoutID: workoutID, exerciseName: exerciseName, exerciseUnit: unit) }
        }
        .sheet(isPresented: $showMovements) {
            MovementPicker(actionTitle: "记录这个动作") { move in
                if !session.exercises.isEmpty {
                    if store.selectMovement(move, in: workoutID) != nil { loadExercise() }
                    return
                }
                manualName = move.name
                manualUnit = move.unit
                reps = move.startingAmount
                weight = ""
                if let recent = latestSet(name: move.name, unit: move.unit) { useSet(recent) }
            }
        }
        .onAppear {
            guard let current = store.data.workoutDraft, current.id == draft.id else {
                if saved == nil { dismiss() }
                return
            }
            guard !initialized else { return }
            initialized = true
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
    private func useSet(_ previous: SetRecord) {
        reps = previous.reps
        weight = previous.kilograms.map { String($0) } ?? ""
    }

    private func latestSet(name: String, unit: String) -> SetRecord? {
        records.last { $0.unit == unit && LibraryMovement.nameKey($0.exercise) == LibraryMovement.nameKey(name) }
    }

    private func loadExercise() {
        if let exercise {
            // A repeated workout can contain distinct loads for the same movement.
            if draft.referenceDate == nil, let recent = latestSet(name: exercise.name, unit: exercise.unit) {
                useSet(recent)
                return
            }
            reps = exercise.reps
            weight = exercise.kilograms.map { $0.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never)) } ?? ""
        }
    }

    private func finish() {
        guard saved == nil, canFinish else { return }
        saved = store.finishWorkout(workoutID)
    }
}

private struct MovementHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let unit: String
    let visits: [TrainingReview.Visit]
    let select: ((SetRecord) -> Void)?

    var body: some View {
        List {
            if visits.count > 1 {
                Section { MovementTrendView(unit: unit, recent: Array(visits.prefix(8).reversed())) }
            }
            ForEach(visits) { visit in
                Section {
                    ForEach(Array(visit.sets.enumerated()), id: \.element.id) { index, record in
                        if let select {
                            Button {
                                select(record)
                                dismiss()
                            } label: {
                                setLine(index, record)
                            }
                            .accessibilityHint("将次数或时长及负重填入当前组")
                            .accessibilityIdentifier("history.useSet")
                        } else {
                            setLine(index, record)
                        }
                    }
                } header: {
                    Text("\(visit.date.formatted(date: .abbreviated, time: .shortened)) · \(visit.title)")
                }
            }
        }
        .navigationTitle(name + "历史")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func setLine(_ index: Int, _ record: SetRecord) -> some View {
        HStack {
            Text("第 \(index + 1) 组")
            Spacer()
            Text(recordLabel(record)).monospacedDigit()
            if select != nil { Image(systemName: "arrow.uturn.backward") }
        }
    }
}

private struct MovementTrendView: View {
    let unit: String
    let recent: [TrainingReview.Visit]
    @State private var showingWeight = false

    var body: some View {
        let unitLabel = showingWeight ? "kg" : unit
        let amountLabel = unit == "次" ? "总次数" : "总时长（\(unit)）"
        let values = recent.map { showingWeight ? $0.maximumRecordedWeight : Double($0.totalAmount) }
        let top = max(1, values.compactMap { $0 }.max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("最近 \(recent.count) 次").font(.headline)
            if unit == "次", recent.contains(where: { $0.maximumRecordedWeight != nil }) {
                Picker("统计项", selection: $showingWeight) {
                    Text(amountLabel).tag(false)
                    Text("单组最高负重").tag(true)
                }.pickerStyle(.segmented)
            } else {
                Text(amountLabel).font(.subheadline)
            }
            if let value = values.last ?? nil {
                Text("最近一次 \(formatted(value)) \(unitLabel)").font(.subheadline)
            } else {
                Text("最近一次未记重量").font(.subheadline).foregroundStyle(Ink.muted)
            }
            HStack(spacing: 5) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, visit in
                    let value = values[index]
                    VStack(spacing: 3) {
                        GeometryReader { proxy in
                            ZStack(alignment: .bottom) {
                                Rectangle().fill(Ink.muted.opacity(0.35)).frame(height: 1)
                                Capsule().fill(value == nil ? Ink.muted : Ink.accent)
                                    .frame(width: min(22, proxy.size.width * 0.74),
                                           height: value.map { max(2, proxy.size.height * CGFloat($0 / top)) } ?? 1)
                            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }.frame(height: 70)
                        Text(value.map(formatted) ?? "–").font(.caption2.monospacedDigit()).minimumScaleFactor(0.65)
                        Text(visit.date.formatted(.dateTime.month(.defaultDigits).day()))
                            .font(.caption2).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(Ink.muted)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(visit.date.formatted(date: .abbreviated, time: .shortened) +
                                        " · " + (value.map { formatted($0) + " " + unitLabel } ?? "未记重量"))
                }
            }
        }.padding(.vertical, 4)
    }

    private func formatted(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}

private struct RestCountdown: View {
    let end: Date
    let adjust: (Int) -> Void
    let skip: () -> Void
    @State private var expired = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let now = Date.now
        Group {
            if !expired && now < end {
                Panel {
                    HStack {
                        Label("组间休息", systemImage: "timer")
                        Spacer()
                        Text(timerInterval: now...end, countsDown: true, showsHours: false)
                            .font(.title2.bold()).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Ink.accent)
                    }
                    HStack {
                        Button("−15 秒") { adjust(-15) }.accessibilityIdentifier("workout.restLess")
                        Button("+15 秒") { adjust(15) }.accessibilityIdentifier("workout.restMore")
                        Spacer()
                        Button("跳过休息", action: skip).accessibilityIdentifier("workout.skipRest")
                    }.buttonStyle(.bordered).controlSize(.regular)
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
    @State private var correcting: SetRecord?
    @State private var repeating: WorkoutDraft?
    @State private var unrecorded: TrainingSession?
    @State private var cache = SessionReviewCache()
    @State private var details: SessionReviewCache.Snapshot?
    let log: WorkoutLog
    var presented = false
    private var currentLog: WorkoutLog { store.data.logs.first { $0.id == log.id } ?? log }

    var body: some View {
        let log = currentLog
        let videos = store.videoReport(for: log.id)
        let source = SessionReviewCache.Source(log: log, history: store.data.logs)
        Screen {
            SessionRecapCard(log: log, clips: videos.items.count)
                .onAppear {
                    if presented { store.markRecapReady(for: log.id) }
                }
            if let saved = log.capturedClips, saved > 0, videos.items.isEmpty, videos.unsaved == 0 {
                Text("本次录像已从本机移除。").font(.footnote).foregroundStyle(Ink.muted)
            }
            if !videos.items.isEmpty || videos.unsaved > 0 {
                WorkoutVideoPanel(workoutID: log.id, report: videos)
            }
            if let details, details.source == source {
                reportDetails(details, log: log)
            } else if !log.sets.isEmpty || log.plannedExercises?.isEmpty == false {
                ProgressView("正在对照训练记录…").font(.footnote)
            }
            if log.repeatSession != nil, store.data.logs.contains(where: { $0.id == log.id }) {
                Button(store.data.workoutDraft == nil ? "按这次再练" : "继续当前训练") {
                    repeating = store.data.workoutDraft ?? store.repeatWorkout(log.id)
                }.buttonStyle(ActionButton(prominent: false))
                    .accessibilityIdentifier("report.repeatWorkout")
            }
            Button("写训练心得") { showShare = true }
                .buttonStyle(ActionButton(prominent: !log.sets.isEmpty || videos.items.isEmpty))
            if let wait = store.latestReportWait, wait.workout == log.id, wait.summary != nil {
                ReportWaitDetails(wait: wait, videos: videos)
            }
        }
        .task(id: source) {
            guard details?.source != source, !Task.isCancelled else { return }
            let ready = await cache.snapshot(log: source.log, history: source.history)
            guard !Task.isCancelled else { return }
            details = ready
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("训练报告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if presented { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .sheet(isPresented: $showShare) { NavigationStack { PostEditor(workout: currentLog) } }
        .sheet(item: $correcting) { record in
            NavigationStack { SetCorrectionView(workoutID: log.id, record: record) }
        }
        .sheet(item: $unrecorded) { preview in
            NavigationStack { UnrecordedPreview(source: log.id, selection: preview) }
        }
        .sheet(item: $repeating) { draft in
            NavigationStack { WorkoutRecorder(draft: draft) }
        }
    }

    @ViewBuilder
    private func reportDetails(_ snapshot: SessionReviewCache.Snapshot, log: WorkoutLog) -> some View {
        let review = snapshot.review
        if review.planProgress.planned > 0 {
            SessionTargets(progress: review.planProgress, isReference: log.referenceDate != nil,
                           remaining: snapshot.remaining) { unrecorded = $0 }
        }
        if let next = review.next {
            VStack(alignment: .leading, spacing: 7) {
                Label("练后小记", systemImage: "pencil.line")
                    .font(.headline).foregroundStyle(Ink.accent)
                Text(next).font(.subheadline).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
        }
        ForEach(review.rows) { row in
            Panel {
                if store.reminder(for: row.id) == nil {
                    HStack {
                        Text(row.id.name).font(.headline)
                        Spacer(minLength: 8)
                        MovementReminderButton(action: row.id, placement: .report)
                    }
                } else {
                    Text(row.id.name).font(.headline)
                    MovementReminderButton(action: row.id, placement: .report)
                }
                if let target = row.target {
                    Text((log.referenceDate == nil ? "开练时的计划 · " : "参考记录 · ") + target.label(unit: row.id.unit))
                        .font(.subheadline)
                }
                Text("本次记录 · " + row.actual.label(unit: row.id.unit)).font(.subheadline)
                if let progress = row.progress {
                    Text(progress.label).font(.footnote).foregroundStyle(Ink.muted)
                }
                if let previous = row.prior, let date = row.priorDate {
                    Text("上次（" + TodayView.dateLabel(date) + "）· " + previous.label(unit: row.id.unit))
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
                if let comparison = row.comparison {
                    Text(comparison).font(.subheadline.weight(.medium)).foregroundStyle(Ink.accent)
                        .accessibilityIdentifier("report.comparison")
                }
                let entries = snapshot.sets[row.id] ?? []
                ForEach(entries.indices, id: \.self) { index in
                    let record = entries[index]
                    HStack {
                        VStack(alignment: .leading) {
                            Text("第 \(index + 1) 组")
                            if record.videoClipID != nil {
                                Text("从录像记入").font(.caption).foregroundStyle(Ink.muted)
                            }
                        }
                        Spacer()
                        Text(recordLabel(record)).foregroundStyle(Ink.muted).monospacedDigit()
                        Button {
                            correcting = record
                        } label: {
                            Image(systemName: "pencil").frame(width: 44, height: 44)
                                .foregroundStyle(Ink.accent)
                        }.buttonStyle(.plain)
                            .accessibilityLabel("更正\(row.id.name)第 \(index + 1) 组")
                            .accessibilityIdentifier("report.correctSet")
                    }
                }
                if !entries.isEmpty {
                    NavigationLink {
                        MovementHistoryView(name: row.id.name, unit: row.id.unit,
                                            visits: TrainingReview.visits(for: row.id.name, unit: row.id.unit,
                                                                         before: .now, in: store.data.logs),
                                            select: nil)
                    } label: { Label("动作历史", systemImage: "chart.bar.xaxis") }
                        .accessibilityLabel("查看\(row.id.name)动作历史")
                }
            }
        }
    }
}

private struct SetCorrectionView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let workoutID: UUID
    let record: SetRecord
    @State private var amount: String
    @State private var weight: String
    @State private var error: String?

    let duringWorkout: Bool

    init(workoutID: UUID, record: SetRecord, duringWorkout: Bool = false) {
        self.duringWorkout = duringWorkout
        self.workoutID = workoutID
        self.record = record
        _amount = State(initialValue: String(record.reps))
        _weight = State(initialValue: record.kilograms.map { String($0) } ?? "")
    }

    var body: some View {
        let value = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines))
        let invalidWeight = record.unit == "次" && MeasurementInput.invalid(weight, range: 0...1000)
        Form {
            Section(record.exercise) {
                TextField(record.unit == "次" ? "次数" : "时长（\(record.unit)）", text: $amount)
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("report.correctAmount")
                if record.unit == "次" {
                    TextField("本组重量（kg，选填）", text: $weight).keyboardType(.decimalPad)
                        .accessibilityIdentifier("report.correctWeight")
                }
            }
            if let error { Text(error).foregroundStyle(Ink.warning) }
        }
        .navigationTitle("更正记组")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存更正") {
                    guard let value else { return }
                    let kilograms = record.unit == "次" ? MeasurementInput.value(weight) : nil
                    if store.correctSet(record, in: workoutID, amount: value, kilograms: kilograms, duringWorkout: duringWorkout) {
                        dismiss()
                    } else {
                        error = store.storageError ?? "这组记录已更新，请关闭后重新选择。"
                    }
                }.disabled((value.map { !(1...3600).contains($0) } ?? true) || invalidWeight)
            }
        }
    }
}

func recordLabel(_ record: SetRecord) -> String {
    if record.timed == true { return "\(record.reps) \(record.unit)" }
    guard let kg = record.kilograms else { return "\(record.reps) 次" }
    return "\(record.reps) 次 · " + kg.formatted(.number.precision(.fractionLength(0...2))) + " kg"
}

struct CaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    var workoutID: UUID?
    var exerciseName: String?

    var exerciseUnit = "次"
    @State private var standalonePhoto: TrainingPhotoLock?

    private var plan: CapturePlan {
        if let exerciseName { return CapturePlan(name: exerciseName, unit: exerciseUnit) }
        let draft = store.data.workoutDraft
        return CapturePlan(draft: draft?.id == workoutID ? draft : nil)
    }

    var body: some View {
        Screen {
            if let active = store.data.workoutDraft, active.id == workoutID {
                Text("录像会加入「" + active.session.name + "」").font(.subheadline).foregroundStyle(Ink.muted)
            } else {
                Text("录像先存到本机，拍完可以用它开始训练。").font(.subheadline).foregroundStyle(Ink.muted)
            }
            if let name = plan.name {
                Text(plan.suggestion == .other ? "\(name) · 仅录像，回到训练页手动记组" : "\(name) · 拍完后可点选本人计次")
                    .font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("capture.movement")
            }
            TrainingPhotoEntry(workoutID: workoutID, standalone: $standalonePhoto)
            ForEach(CaptureSource.allCases) { source in
                NavigationLink {
                    if source == .phone {
                        PhoneCaptureView(workoutID: workoutID, plan: plan, standalonePhoto: $standalonePhoto) { dismiss() }
                            .environment(\.capturePhoto, standalonePhoto)
                    } else {
                        ExternalCaptureView(source: source, workoutID: workoutID, plan: plan) { dismiss() }
                            .environment(\.capturePhoto, standalonePhoto)
                    }
                } label: {
                    Panel {
                        ChoiceRow(title: source.rawValue, subtitle: subtitle(source), icon: source.icon)
                    }
                }.buttonStyle(.plain)
                .accessibilityIdentifier("capture.source." + source.rawValue)
            }
            NavigationLink { ClipLibrary() } label: { Text("本机录像") }
                .buttonStyle(ActionButton(prominent: false))
        }
        .navigationTitle("训练拍摄")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
    }

    private func subtitle(_ source: CaptureSource) -> String {
        switch source {
        case .phone:
            if plan.name == nil { "自动找器械，也可以直接拍全身" }
            else if plan.suggestion == .other { "调平手机，按画面四角确认全身入镜" }
            else { "按器械虚线校准，在本机录下训练" }
        case .gym: "扫描器械旁的二维码，校准并接收本组录像"
        case .owned: "扫描兼容设备的连接码，或导入相机录像"
        }
    }
}
