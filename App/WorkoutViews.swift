import SwiftUI

struct WorkoutView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt = Date.now
    @State private var exerciseIndex = 0
    @State private var manualName = ""
    @State private var reps = 8
    @State private var weight = ""
    @State private var records: [SetRecord] = []
    @State private var saved: WorkoutLog?
    @State private var askToLeave = false
    @State private var showCapture = false
    let session: TrainingSession
    let withinPlan: Bool

    var body: some View {
        Screen {
            Panel {
                Text(session.name).font(.title2.bold())
                Label("手动记录", systemImage: "pencil").foregroundStyle(Ink.muted)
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
                Stepper("本组 \(reps) 次", value: $reps, in: 1...100)
                TextField("重量（kg，选填）", text: $weight)
                    .keyboardType(.decimalPad)
                Button("记录一组") {
                    records.append(SetRecord(exercise: exerciseName, reps: reps, kilograms: MeasurementInput.value(weight)))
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
                .disabled(records.isEmpty).opacity(records.isEmpty ? 0.5 : 1)
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("训练中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!records.isEmpty)
        .toolbar {
            if !records.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("退出") { askToLeave = true }
                }
            }
        }
        .confirmationDialog("放弃本次尚未保存的训练？", isPresented: $askToLeave, titleVisibility: .visible) {
            Button("放弃记录", role: .destructive) { dismiss() }
            Button("继续训练", role: .cancel) {}
        }
        .sheet(isPresented: $showCapture) { NavigationStack { CaptureView() } }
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
        !exerciseName.isEmpty && !MeasurementInput.invalid(weight, range: 0...1000)
    }

    private func loadExercise() {
        if let exercise {
            reps = exercise.reps
            weight = exercise.kilograms.map { $0.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never)) } ?? ""
        }
    }

    private func finish() {
        guard saved == nil, !records.isEmpty else { return }
        let belongsToCurrentPlan = withinPlan &&
            store.plan.session(on: startedAt, today: startedAt)?.id == session.id
        let log = WorkoutLog(date: startedAt, name: session.name, sets: records,
                             withinPlan: belongsToCurrentPlan)
        if store.record(log) { saved = log }
    }
}

struct ReportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showShare = false
    let log: WorkoutLog
    var presented = false

    var body: some View {
        Screen {
            Panel {
                Text(log.name).font(.title2.bold())
                Text(TodayView.dateLabel(log.date)).font(.subheadline).foregroundStyle(Ink.muted)
                HStack(spacing: 21) {
                    metric(log.sets.count, "完成组数")
                    metric(log.repetitions, "完成次数")
                }
                Label("这份报告来自手动记录。", systemImage: "pencil")
                    .font(.footnote).foregroundStyle(Ink.muted)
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
    guard let kg = record.kilograms else { return "\(record.reps) 次" }
    return "\(record.reps) 次 · " + kg.formatted(.number.precision(.fractionLength(0...2))) + " kg"
}

struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Screen {
            ForEach(CaptureSource.allCases) { source in
                NavigationLink {
                    CaptureDetails(source: source)
                } label: {
                    Panel {
                        ChoiceRow(title: source.rawValue, subtitle: subtitle(source), icon: source.icon)
                    }
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle("训练拍摄")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
    }

    private func subtitle(_ source: CaptureSource) -> String {
        switch source {
        case .phone: "本机录像与训练者跟踪待接入"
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
                EmptyMessage(title: "本机拍摄待接入", message: "这版可先在训练页手动记组和查看报告。", icon: source.icon)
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
