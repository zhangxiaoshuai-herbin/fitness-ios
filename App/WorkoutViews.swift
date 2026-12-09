import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt = Date.now
    @State private var workoutID = UUID()
    @State private var exerciseIndex = 0
    @State private var manualName = ""
    @State private var reps = 8
    @State private var manualTimed = false
    @State private var weight = ""
    @State private var records: [SetRecord] = []
    @State private var saved: WorkoutLog?
    @State private var askToLeave = false
    @State private var showCapture = false
    let session: TrainingSession
    let withinPlan: Bool
    private var recordedClips: Int { store.clips.filter { $0.workoutID == workoutID }.count }
    private var canFinish: Bool { !records.isEmpty || recordedClips > 0 }

    var body: some View {
        Screen {
            Panel {
                Text(session.name).font(.title2.bold())
                if recordedClips > 0 {
                    Label("已录制 \(recordedClips) 段，可结束训练查看报告", systemImage: "film").foregroundStyle(Ink.accent)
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
                    TextField("动作名称", text: $manualName)
                } else {
                    Picker("当前动作", selection: $exerciseIndex) {
                        ForEach(session.exercises.indices, id: \.self) { index in
                            Text(session.exercises[index].name).tag(index)
                        }
                    }
                    .onChange(of: exerciseIndex) { _, _ in loadExercise() }
                }
                if exercise == nil { Toggle("按分钟记录", isOn: $manualTimed) }
                Stepper("本组 \(reps) \(isTimed ? "分钟" : "次")", value: $reps, in: 1...100)
                if !isTimed {
                    TextField("重量（kg，选填）", text: $weight).keyboardType(.decimalPad)
                }
                Button("记录一组") {
                    records.append(SetRecord(exercise: exerciseName, reps: reps,
                                             kilograms: isTimed ? nil : MeasurementInput.value(weight), timed: isTimed))
                }.buttonStyle(ActionButton())
                    .disabled(!canRecord).opacity(canRecord ? 1 : 0.5)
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
                    Button("撤销上一组") { _ = records.popLast() }
                        .font(.subheadline)
                }
            }
            Button("选择拍摄方式") { showCapture = true }
                .buttonStyle(ActionButton(prominent: false))
            Button("结束并查看报告", action: finish).buttonStyle(ActionButton())
                .disabled(!canFinish).opacity(canFinish ? 1 : 0.5)
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("训练中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(canFinish)
        .toolbar {
            if canFinish {
                ToolbarItem(placement: .topBarLeading) {
                    Button("退出") { askToLeave = true }
                }
            }
        }
        .confirmationDialog(recordedClips > 0 ? "放弃本次报告？已保存的录像仍可在录像库回看。" : "放弃本次尚未保存的训练？", isPresented: $askToLeave, titleVisibility: .visible) {
            Button("放弃记录", role: .destructive) { dismiss() }
            Button("继续训练", role: .cancel) {}
        }
        .sheet(isPresented: $showCapture) { NavigationStack { CaptureView(workoutID: workoutID) } }
        .sheet(item: $saved, onDismiss: { dismiss() }) { log in
            NavigationStack {
                ReportView(log: log, presented: true)
            }
        }
        .onAppear { if records.isEmpty { loadExercise() } }
    }

    private var exercise: Exercise? {
        session.exercises.indices.contains(exerciseIndex) ? session.exercises[exerciseIndex] : nil
    }

    private var exerciseName: String {
        (exercise?.name ?? manualName).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canRecord: Bool {
        !exerciseName.isEmpty && (isTimed || !MeasurementInput.invalid(weight, range: 0...1000))
    }
    private var isTimed: Bool { exercise.map { $0.timed == true } ?? manualTimed }

    private func loadExercise() {
        if let exercise {
            reps = exercise.reps
            weight = exercise.kilograms.map { $0.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never)) } ?? ""
        }
    }

    private func finish() {
        guard saved == nil, canFinish else { return }
        let belongsToCurrentPlan = withinPlan &&
            store.plan.session(on: startedAt, today: startedAt)?.id == session.id
        let log = WorkoutLog(id: workoutID, date: startedAt, name: session.name, sets: records,
                             withinPlan: belongsToCurrentPlan, capturedClips: recordedClips)
        if store.record(log) { saved = log }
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
                    if let count = log.capturedClips, count > 0 { metric(count, "录制片段") }
                }
                if !log.sets.isEmpty {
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
                            ChoiceRow(title: clip.station, subtitle: clip.review?.headline ?? "点选训练者，分析本段动作",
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
    if record.timed == true { return "\(record.reps) 分钟" }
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
