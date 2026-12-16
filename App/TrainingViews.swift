import SwiftUI

struct TrainingView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var showCapture = false
    @State private var showGuide = false

    var body: some View {
        Screen {
            Panel {
                Text("我的计划").font(.title2.bold())
                if store.plan.mode == .fixed {
                    ForEach(Weekday.allCases) { day in
                        if let session = store.plan.fixed[day] {
                            HStack {
                                Text(day.label).foregroundStyle(Ink.muted)
                                Spacer()
                                Text(session.name).font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                } else {
                    Text("按顺序轮转").foregroundStyle(Ink.muted)
                    ForEach(store.plan.rotation.indices, id: \.self) { index in
                        Text("\(index + 1). " + store.plan.rotation[index].name)
                    }
                    if !store.plan.rotation.isEmpty {
                        Text("下一节 · " + store.plan.rotation[max(0, store.plan.cursor) % store.plan.rotation.count].name)
                            .font(.subheadline).foregroundStyle(Ink.accent)
                    }
                }
                NavigationLink {
                    PlanEditor(draft: store.plan)
                } label: { Text("编辑训练计划") }.buttonStyle(ActionButton())
                Button("按每周几练生成计划") { showGuide = true }
                    .buttonStyle(ActionButton(prominent: false))
                    .accessibilityIdentifier("training.generate")
            }
            NavigationLink {
                WeeklyTrainingReviewView()
            } label: {
                Panel { ChoiceRow(title: "每周复盘", subtitle: "看本周完成情况，回顾往周训练", icon: "calendar.badge.checkmark") }
            }.buttonStyle(.plain)
            NavigationLink {
                WorkoutView(session: TrainingSession(name: "自由训练"), withinPlan: false)
            } label: {
                Panel {
                    ChoiceRow(title: store.data.workoutDraft == nil ? "自由训练" : "继续上次训练",
                              subtitle: store.data.workoutDraft?.session.name ?? "手动记录动作、组次和重量", icon: "list.clipboard")
                }
            }.buttonStyle(.plain).accessibilityIdentifier("training.openWorkout")
            Button {
                showCapture = true
            } label: {
                Panel { ChoiceRow(title: "训练拍摄", subtitle: "查看三种拍摄入口", icon: "viewfinder") }
            }.buttonStyle(.plain)
        }
        .navigationTitle("训练")
        .sheet(isPresented: $showCapture) { NavigationStack { CaptureView(workoutID: store.data.workoutDraft?.id) } }
        .sheet(isPresented: $showGuide) {
            NavigationStack { WeeklyPreferences(profile: store.profile, plan: store.plan) }
        }
        .onChange(of: store.plan) { _, plan in
            if !plan.isEmpty { showGuide = false }
        }
    }
}

private struct WeeklyTrainingReviewView: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var offset = 0

    var body: some View {
        let calendar = Calendar.current
        let today = Date.now
        let monday = WeeklyTrainingReview.monday(containing: today)
        let week = calendar.date(byAdding: .day, value: offset * 7, to: monday) ?? monday
        let archived = store.data.weeklySchedules ?? [:]
        let firstRecord = (store.data.logs.map(\.date) + archived.values.map(\.start)).min() ?? today
        let firstWeek = WeeklyTrainingReview.monday(containing: firstRecord)
        let review = WeeklyTrainingReview(week: week, today: today, logs: store.data.logs, plan: store.plan,
                                          schedule: archived[WeeklySchedule.key(for: week)])
        Screen {
            Panel {
                HStack {
                    Button("上一周") { offset -= 1 }.disabled(week <= firstWeek)
                    Spacer()
                    if let last = review.days.last {
                        Text(week.formatted(.dateTime.month().day()) + " 至 " + last.date.formatted(.dateTime.month().day()))
                            .font(.subheadline.bold())
                    }
                    Spacer()
                    Button("下一周") { offset += 1 }.disabled(offset == 0)
                }.frame(minHeight: 44)
                Text("已练 \(review.trainingDays) 天 · 共 \(review.sessions) 场").font(.title2.bold())
                if review.includesSchedule && review.plannedDays > 0 {
                    Text("完成计划 \(review.completedPlanDays) / \(review.plannedDays) 天").font(.subheadline)
                }
                if let recordedFrom = review.scheduleRecordedFrom {
                    Text("计划从 " + recordedFrom.formatted(.dateTime.month().day()) + " 起留档")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            ForEach(review.days) { day in
                Panel {
                    Text(TodayView.dateLabel(day.date)).font(.headline)
                    if let planned = day.planned {
                        let status = day.completedPlan ? "完成计划" :
                            day.date < calendar.startOfDay(for: today) ? "未记录计划训练" : "待完成"
                        Text(planned + " · " + status).font(.subheadline)
                            .foregroundStyle(day.completedPlan ? Ink.accent : Ink.muted)
                    }
                    if day.logs.isEmpty && day.planned == nil { Text("暂无训练记录").foregroundStyle(Ink.muted) }
                    ForEach(day.logs) { log in
                        NavigationLink {
                            ReportView(log: log)
                        } label: {
                            let label = log.withinPlan ? "计划内" : "自由训练"
                            ChoiceRow(title: log.name, subtitle: label + (log.summary.isEmpty ? "" : " · " + log.summary),
                                      icon: "chart.bar.xaxis")
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("每周复盘")
        .onAppear { store.archiveCurrentWeek() }
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TrainingAvailability: View {
    let profile: Athlete
    @Binding var days: Set<Weekday>
    @Binding var split: WeekSplit
    var guided = true

    private var options: [WeekSplit] {
        WeekSplit.allCases.filter { WeekSplit.validated($0, for: profile, days: days) == $0 }
    }

    var body: some View {
        Panel {
            Picker("每周可练", selection: Binding(get: { days.count }, set: { count in
                if count != days.count { days = WeekSplit.preset(count) }
            })) {
                if days.isEmpty { Text("请选择").tag(0) }
                ForEach(1...7, id: \.self) { count in Text("\(count) 天").tag(count) }
            }.accessibilityIdentifier("plan.frequency")
            WeekPicker(days: $days)
            if days.isEmpty {
                Text("至少选择一天，再预览安排。").font(.footnote).foregroundStyle(Ink.warning)
            } else if guided {
                let effective = WeekSplit.validated(split, for: profile, days: days)
                if options.count > 1 {
                    Picker("训练分化", selection: Binding(get: { effective }, set: { split = $0 })) {
                        ForEach(options) { style in Text(style.rawValue).tag(style) }
                    }.accessibilityIdentifier("plan.split")
                }
                Text(Plan.suggested(profile: profile, days: days, split: effective).loadSummary)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("plan.loadSummary")
                if effective == .pushPullLegs {
                    Text(days.count == 5 ? "两天上下肢，三天分练推、拉、腿。" : "推、拉、腿各练两次。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                } else if days.count >= 5 {
                    Text("有训练经验且使用哑铃或健身房器械时，可选择五天或六天的推拉腿分化。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                } else {
                    Text("点星期可换日期，轻松活动也占用可练日。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            } else {
                Text("这些日期会在固定计划里标注，也可用于轮转。").font(.footnote).foregroundStyle(Ink.muted)
            }
        }.onChange(of: options) { _, available in
            if !available.contains(split) { split = .balanced }
        }
    }
}

struct WeeklyPreferences: View {
    @State var profile: Athlete
    @State private var days: Set<Weekday>
    @State private var split: WeekSplit
    init(profile: Athlete, plan: Plan) {
        _profile = State(initialValue: profile)
        let current = plan.mode == .fixed && !plan.fixed.isEmpty ? Set(plan.fixed.keys) : plan.rotationDays
        _days = State(initialValue: current)
        _split = State(initialValue: WeekSplit.validated(plan.suggestedSplit ?? .balanced, for: profile, days: current))
    }
    var body: some View {
        Screen {
            Panel {
                Picker("训练目标", selection: $profile.goal) {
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
            TrainingAvailability(profile: profile, days: $days, split: $split)
            NavigationLink {
                SuggestedWeek(profile: profile, days: days, split: split, onboarding: false)
            } label: { Text("预览一周安排") }
            .buttonStyle(ActionButton()).disabled(days.isEmpty)
            .accessibilityIdentifier("training.preview")
        }.navigationTitle("生成训练计划")
    }
}

struct SuggestedWeek: View {
    @EnvironmentObject private var store: FitnessStore
    let profile: Athlete
    let onboarding: Bool
    @State private var week: Plan
    init(profile: Athlete, days: Set<Weekday>, split: WeekSplit, onboarding: Bool) {
        self.profile = profile
        self.onboarding = onboarding
        _week = State(initialValue: .suggested(profile: profile, days: days, split: split))
    }
    var body: some View {
        Screen {
            Panel {
                Text(week.loadSummary).font(.headline).foregroundStyle(Ink.accent)
                Text("\(profile.equipment.rawValue) · \(profile.goal.rawValue) · 每次可用 \(profile.minutes) 分钟")
                    .font(.subheadline)
                Text("适合健康成人的起始模板。点训练日调整动作和组次，强度按实际恢复情况调整。")
                    .font(.footnote).foregroundStyle(Ink.muted)
                if let url = URL(string: "https://acsm.org/resistance-training-guidelines-update-2026/") {
                    Link("参考依据 · ACSM 抗阻训练建议", destination: url).font(.footnote)
                }
            }
            ForEach(Weekday.allCases) { day in
                if let session = week.fixed[day] {
                    NavigationLink {
                        SessionEditor(session: session) { week.fixed[day] = $0 }
                    } label: {
                        Panel {
                            HStack {
                                Text(day.label + " · " + session.name).font(.headline)
                                if profile.highCarbDays.contains(day) {
                                    Text("高碳日").font(.caption.bold()).foregroundStyle(Ink.warning)
                                }
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(Ink.accent)
                            }
                            ForEach(session.exercises) { item in
                                Text("\(item.name) · \(item.sets) 组 × \(item.reps) \(item.unit)").font(.subheadline)
                            }
                        }
                    }.buttonStyle(.plain)
                } else { Text(day.label + " · 休息").foregroundStyle(Ink.muted) }
            }
            if !onboarding && !store.plan.isEmpty {
                Text("采用后会替换当前计划和顺延安排，已完成的记录会保留。").font(.footnote)
            }
            Button("采用此计划") {
                store.completeOnboarding(profile: profile, plan: week)
            }.buttonStyle(ActionButton()).accessibilityIdentifier("training.adopt")
        }.navigationTitle("预览一周安排")
    }
}

struct PlanEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Plan
    let initialProfile: Athlete?

    init(draft: Plan, initialProfile: Athlete? = nil) {
        _draft = State(initialValue: draft)
        self.initialProfile = initialProfile
    }

    var body: some View {
        Screen {
            Panel {
                Picker("日历排法", selection: $draft.mode) {
                    ForEach(PlanMode.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Text(draft.mode == .fixed ? "给星期几安排训练。留空就是休息日。" : "完成一节后进入下一节。没练的日子保留当前顺序。")
                    .font(.subheadline).foregroundStyle(Ink.muted)
            }
            if draft.mode == .fixed {
                ForEach(Weekday.allCases) { day in
                    Panel {
                        let current = draft.fixed[day]
                        NavigationLink {
                            SessionEditor(session: current ?? TrainingSession(name: "")) {
                                draft.fixed[day] = $0
                            }
                        } label: {
                            ChoiceRow(title: day.label, subtitle: current?.name ?? (initialProfile != nil && draft.rotationDays.contains(day) ? "已选可练日 · 添加训练" : "休息 · 点击添加"), icon: "calendar")
                        }.buttonStyle(.plain)
                        if current != nil {
                            SwiftUI.Menu("调整训练日") {
                                ForEach(Weekday.allCases.filter { $0 != day }) { target in
                                    let title = draft.fixed[target].map { "与" + target.label + "「" + $0.name + "」互换" }
                                        ?? "移到" + target.label
                                    Button(title) { draft.moveTrainingDay(from: day, to: target) }
                                }
                                Divider()
                                Button("设为休息日", role: .destructive) { draft.fixed.removeValue(forKey: day) }
                            }
                            .accessibilityIdentifier("plan.adjust." + day.symbol)
                        }
                    }
                }
            } else {
                Panel {
                    Text("哪些日子方便训练").font(.headline)
                    WeekPicker(days: $draft.rotationDays)
                }
                ForEach(draft.rotation) { session in
                    Panel {
                        NavigationLink {
                            SessionEditor(session: session) { updateRotation($0) }
                        } label: {
                            ChoiceRow(title: session.name, subtitle: "\(session.exercises.count) 个动作", icon: "arrow.triangle.2.circlepath")
                        }.buttonStyle(.plain)
                        HStack(spacing: 20) {
                            Button("上移") { move(session.id, by: -1) }.disabled(draft.rotation.first?.id == session.id)
                            Button("下移") { move(session.id, by: 1) }.disabled(draft.rotation.last?.id == session.id)
                            Spacer()
                            Button("删除", role: .destructive) {
                                draft.rotation.removeAll { $0.id == session.id }
                            }
                        }.font(.subheadline)
                    }
                }
                NavigationLink {
                    SessionEditor(session: TrainingSession(name: "")) { draft.rotation.append($0) }
                } label: { Text("添加轮转训练日") }.buttonStyle(ActionButton(prominent: false))
            }
            Button("保存计划", action: save).buttonStyle(ActionButton())
                .disabled(!isValid).opacity(isValid ? 1 : 0.5)
        }
        .navigationTitle("编辑训练计划")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isValid: Bool {
        draft.mode == .fixed ? !draft.fixed.isEmpty : (!draft.rotation.isEmpty && !draft.rotationDays.isEmpty)
    }

    private func updateRotation(_ session: TrainingSession) {
        guard let index = draft.rotation.firstIndex(where: { $0.id == session.id }) else { return }
        draft.rotation[index] = session
    }

    private func move(_ id: UUID, by delta: Int) {
        guard let index = draft.rotation.firstIndex(where: { $0.id == id }),
              draft.rotation.indices.contains(index + delta) else { return }
        draft.rotation.swapAt(index, index + delta)
    }

    private func save() {
        if let initialProfile {
            store.completeOnboarding(profile: initialProfile, plan: draft)
        } else {
            var updated = draft
            updated.preserveProgress(from: store.plan)
            if store.savePlan(updated) { dismiss() }
        }
    }
}

struct SessionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var session: TrainingSession
    @State private var newExercise = ""
    @State private var showMovements = false
    let onSave: (TrainingSession) -> Void

    var body: some View {
        Screen {
            Panel {
                Text("训练日名称").font(.headline)
                TextField("例如 胸＋三头", text: $session.name)
            }
            ForEach($session.exercises) { $exercise in
                Panel {
                    TextField("动作名称", text: $exercise.name).font(.headline)
                    Stepper("\(exercise.sets) 组", value: $exercise.sets, in: 1...15)
                    Picker("记录单位", selection: Binding(get: { exercise.unit }, set: { unit in
                        exercise.timed = unit != "次"
                        exercise.timeUnit = unit
                        if exercise.timed == true { exercise.kilograms = nil }
                    })) { ForEach(["次","秒","分钟"], id: \.self) { Text($0).tag($0) } }
                    Stepper("每组 \(exercise.reps) \(exercise.unit)", value: $exercise.reps, in: 1...3600)
                    if exercise.timed != true { HStack {
                        Text("计划重量（kg）").font(.subheadline)
                        Spacer()
                        TextField("可选", value: $exercise.kilograms, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    } }
                    Button("移除动作", role: .destructive) {
                        let id = exercise.id
                        session.exercises.removeAll { $0.id == id }
                    }.font(.footnote)
                }
            }
            Panel {
                Button("从动作库添加") { showMovements = true }
                TextField("添加动作，例如 卧推", text: $newExercise)
                    .onSubmit(addExercise)
                Button("添加动作", action: addExercise)
                    .disabled(newExercise.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Button("保存训练日") {
                session.name = session.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !newExercise.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { addExercise() }
                onSave(session)
                dismiss()
            }.buttonStyle(ActionButton())
                .disabled(session.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          session.exercises.contains { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              ($0.kilograms.map { !$0.isFinite || $0 < 0 } ?? false) })
        }
        .navigationTitle("训练日")
        .sheet(isPresented: $showMovements) {
            MovementPicker(actionTitle: "加入训练日") { session.exercises.append($0.exercise) }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addExercise() {
        let value = newExercise.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        session.exercises.append(Exercise(name: value))
        newExercise = ""
    }
}
