import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selection: MainTab
    @Binding var mealFocus: Meal?
    @State private var dates = DiarySelection()
    @State private var showCapture = false
    @State private var showGuide = false
    @State private var showWorkout = false
    @State private var launchSession = TrainingSession(name: "自由训练")
    @State private var launchWithinPlan = false
    @State private var result: String?
    @State private var details: TrainingSession?

    private var today: Date { dates.today }
    private var isToday: Bool { Calendar.current.isDate(dates.selected, inSameDayAs: today) }

    var body: some View {
        let archive = store.data.weeklySchedules?[WeeklySchedule.key(for: today)]
        let week = WeeklyTrainingReview(week: today, today: today, logs: store.data.logs, plan: store.plan, schedule: archive)
        let day = week.days.first { Calendar.current.isDate($0.date, inSameDayAs: dates.selected) }
        Screen {
            VStack(alignment: .leading, spacing: 13) {
                header(week)
                weekStrip(week, archive: archive)
                if let day { workoutCard(for: day, archive: archive) }
            }
            if isToday {
                TimelineView(.everyMinute) { context in
                    mealCard(at: context.date)
                }
                DiaryNotes(openCommunity: { selection = .community })
                if let log = store.data.logs.first, !Calendar.current.isDate(log.date, inSameDayAs: today) {
                    NavigationLink {
                        ReportView(log: log)
                    } label: {
                        ChoiceRow(title: "最近一次训练", subtitle: log.name + " · " + store.reportSummary(log), icon: "chart.bar.xaxis")
                    }.buttonStyle(.plain)
                }
            } else {
                Button("回到今天") { dates.selected = today }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showWorkout) {
            WorkoutView(session: launchSession, withinPlan: launchWithinPlan)
        }
        .sheet(isPresented: $showCapture) { NavigationStack { CaptureView(workoutID: store.data.workoutDraft?.id) } }
        .sheet(isPresented: $showGuide) {
            NavigationStack { WeeklyPreferences(profile: store.profile, plan: store.plan) }
        }
        .sheet(item: $details) { session in
            NavigationStack {
                List(session.exercises) { exercise in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(exercise.name).font(.headline)
                        let load = exercise.kilograms.map { " · " + $0.formatted() + " kg" } ?? ""
                        Text("\(exercise.sets) 组 × \(exercise.reps) \(exercise.unit)" + load)
                            .font(.subheadline).foregroundStyle(Ink.muted)
                    }
                }
                .navigationTitle(session.name).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { details = nil } } }
            }.presentationDetents([.medium, .large])
        }
        .onChange(of: store.plan) { _, plan in if !plan.isEmpty { showGuide = false } }
        .alert("训练安排", isPresented: Binding(
            get: { result != nil },
            set: { if !$0 { result = nil } }
        )) { Button("好") { result = nil } } message: { Text(result ?? "") }
        .onAppear { refreshDay() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshDay() }
    }

    private func refreshDay() {
        let now = Date.now
        dates.refresh(at: now)
        store.archiveCurrentWeek(on: now)
    }

    private func header(_ week: WeeklyTrainingReview) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.shortDate(dates.selected) + "  " + Weekday.on(dates.selected).label)
                    .font(.subheadline).foregroundStyle(Ink.muted)
                Text(isToday ? "今天" : "本周安排")
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            Text("本周已练 \(week.trainingDays) 天").font(.subheadline.weight(.medium)).foregroundStyle(Ink.muted)
            if isToday {
                Button { showCapture = true } label: {
                    Image(systemName: "camera.viewfinder").font(.title2)
                        .foregroundStyle(Ink.text).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("选择拍摄方式").accessibilityIdentifier("today.camera")
            }
        }
    }

    private func weekStrip(_ week: WeeklyTrainingReview, archive: WeeklySchedule?) -> some View {
        let calendar = Calendar.current
        return HStack(spacing: 0) {
            ForEach(week.days) { day in
                let date = day.date
                let selected = calendar.isDate(date, inSameDayAs: dates.selected)
                let planned = day.planned != nil && (archive != nil || date >= calendar.startOfDay(for: today))
                let mark = day.logs.isEmpty ? (planned ? Ink.muted : Color.clear) : Ink.accent
                Button { dates.selected = date } label: {
                    VStack(spacing: 4) {
                        Text(Weekday.on(date).symbol).font(.caption)
                            .foregroundStyle(selected ? Ink.accent : Ink.muted)
                        Text("\(calendar.component(.day, from: date))")
                            .font(.headline.monospacedDigit())
                            .frame(height: 35)
                            .background {
                                if selected {
                                    Image("DayLoop").resizable().scaledToFit()
                                        .frame(width: 41, height: 35).rotationEffect(.degrees(-6))
                                }
                            }
                        Circle().fill(mark).frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .contentShape(Rectangle())
                    .foregroundStyle(selected ? Ink.accent : Ink.text)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.dateLabel(date))
                .accessibilityValue(day.logs.isEmpty ? (planned ? "有计划" : "") : "已练 \(day.logs.count) 场")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("today.day." + Weekday.on(date).symbol)
            }
        }.dynamicTypeSize(...DynamicTypeSize.xLarge).padding(.horizontal, -5)
    }

    @ViewBuilder
    private func workoutCard(for day: WeeklyTrainingReview.Day, archive: WeeklySchedule?) -> some View {
        let state = DiaryDay(day: day, today: today, plan: store.plan, draft: store.data.workoutDraft)
        let high = store.profile.highCarbDays.contains(Weekday.on(day.date))
        switch state {
        case .first:
            DiaryHero {
                if high { highCarb }
                Text("每周练几天？").font(.largeTitle.bold())
                Text("选几天有空的日子，先排一周看看。").font(.subheadline)
                actions {
                    Button("帮我排课") { showGuide = true }
                        .buttonStyle(DiaryButton()).accessibilityIdentifier("today.planFirst")
                    freeWorkout
                }
            }
        case .rest:
            restCard(high: high)
        case .active(let draft):
            DiaryHero(picture: "note-gym") {
                HStack {
                    Text(Calendar.current.isDate(draft.startedAt, inSameDayAs: today) ? "训练中" : Self.shortDate(draft.startedAt) + " 开始")
                    if high { highCarb }
                }.font(.subheadline)
                Text(draft.session.name).font(.title.bold())
                let saved = store.clips.filter { $0.workoutID == draft.id }.count
                let pending = store.pendingPhoneClips(for: draft.id).count
                let status = saved > 0 ? "已存 \(saved) 段录像" : (pending > 0 ? "\(pending) 段录像待恢复" : "")
                let prefix = draft.sets.isEmpty && !status.isEmpty ? "" : draft.diaryProgress
                Text([prefix, status].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).accessibilityIdentifier("today.progress")
                actions {
                    Button("继续上次训练") { openWorkout(draft.session, withinPlan: draft.withinPlan) }
                        .buttonStyle(DiaryButton()).accessibilityIdentifier("workout.resume")
                    if store.canMoveEmptyWorkoutToToday(draft.id, now: today) {
                        Button("改为今天开练") {
                            guard Calendar.current.isDateInToday(today) else { refreshDay(); return }
                            guard let updated = store.moveEmptyWorkoutToToday(draft.id) else { return }
                            openWorkout(updated.session, withinPlan: updated.withinPlan)
                        }
                        .font(.subheadline.weight(.medium)).buttonStyle(.plain).frame(minHeight: 44)
                        .accessibilityHint("保留动作和目标，训练记到今天")
                        .accessibilityIdentifier("today.moveEmptyWorkout")
                    }
                }
            }
        case .planned(let session):
            plannedCard(session, high: high)
        case .finished(let log):
            DiaryHero(picture: "note-track") {
                HStack {
                    Label("今天练完了", systemImage: "checkmark")
                    if high { highCarb }
                }.font(.subheadline)
                Text(log.name).font(.title.bold())
                Text(store.reportSummary(log)).font(.subheadline.weight(.medium))
                actions {
                    NavigationLink { ReportView(log: log) } label: { Text("查看训练报告") }
                        .buttonStyle(DiaryButton()).accessibilityIdentifier("today.sessionReport")
                    freeWorkout
                }
            }
        case .past:
            if !day.completedPlan, archive != nil, let title = day.planned {
                Text("原计划 · " + title).font(.headline)
            }
            if high { highCarb }
            if day.logs.isEmpty { Text("当天没有训练记录").foregroundStyle(Ink.muted) }
        case .unscheduled:
            if high { highCarb }
            Text(store.plan.isEmpty ? "还没安排训练" : "休息日").font(.title2.bold())
            Button("查看训练计划") { selection = .training }.frame(minHeight: 44)
        }
        ForEach(otherReports(day.logs, state: state)) { log in
            NavigationLink {
                ReportView(log: log)
            } label: {
                ChoiceRow(title: log.name, subtitle: log.date.formatted(date: .omitted, time: .shortened)
                          + " · " + store.reportSummary(log), icon: "chart.bar.xaxis")
            }.buttonStyle(.plain)
                .accessibilityHint("查看训练报告")
                .accessibilityIdentifier("today.sessionReport")
        }
    }

    private func otherReports(_ logs: [WorkoutLog], state: DiaryDay) -> [WorkoutLog] {
        if case .finished(let featured) = state { return logs.filter { $0.id != featured.id } }
        return logs
    }

    private var highCarb: some View {
        Text("高碳日").font(.caption.bold()).foregroundStyle(Ink.warning)
    }

    private var freeWorkout: some View {
        Button {
            openWorkout(TrainingSession(name: "自由训练"), withinPlan: false)
        } label: {
            Label("自由训练", systemImage: "play.fill").font(.subheadline.weight(.medium))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("today.freeWorkout")
    }

    private func actions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 20))
        return layout { content() }.padding(.top, 5)
    }

    private func restCard(high: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 9) {
                    if high { highCarb }
                    Text("休息日").font(.title.bold()).accessibilityIdentifier("today.restTitle")
                    Text("今天没排训练，给自己放个假。").font(.subheadline).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    Image("RestCat").resizable().scaledToFit()
                        .frame(maxWidth: 170, maxHeight: 138).rotationEffect(.degrees(4)).accessibilityHidden(true)
                }
            }
            Button("开始自由训练") { openWorkout(TrainingSession(name: "自由训练"), withinPlan: false) }
                .buttonStyle(DiaryButton(color: Color(red: 0.91, green: 0.86, blue: 0.73)))
                .accessibilityIdentifier("today.freeWorkout")
        }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.215, green: 0.245, blue: 0.19), in: RoundedRectangle(cornerRadius: 21))
    }

    private func plannedCard(_ session: TrainingSession, high: Bool) -> some View {
        DiaryHero {
            HStack {
                Text(isToday ? "今天练" : Self.dateLabel(dates.selected))
                if high { highCarb }
            }.font(.subheadline)
            Text(session.name).font(.title.bold())
            if !session.exercises.isEmpty {
                Button { details = session } label: {
                    let names = session.exercises.prefix(2).map(\.name).joined(separator: "、")
                    HStack(spacing: 4) {
                        Text(names + (session.exercises.count > 2 ? " 等 \(session.exercises.count) 个动作" : ""))
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right").font(.caption)
                    }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("查看全部动作与组次").accessibilityIdentifier("today.planDetails")
            }
            if isToday {
                actions {
                    Button("开始训练") { openWorkout(session, withinPlan: true) }
                        .buttonStyle(DiaryButton()).accessibilityIdentifier("today.start")
                    Button { postpone() } label: {
                        Text("顺延这节").font(.subheadline.weight(.medium))
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("today.postpone")
                }
            }
        }
    }

    private func postpone() {
        guard Calendar.current.isDateInToday(today) else { refreshDay(); return }
        var newPlan = store.plan
        if let moved = newPlan.postpone(from: today), store.savePlan(newPlan) {
            result = "已调整到" + Self.dateLabel(moved)
        } else if store.storageError == nil {
            result = "接下来两周没有空闲训练日，请在计划里调整。"
        }
    }

    private func openWorkout(_ session: TrainingSession, withinPlan: Bool) {
        guard Calendar.current.isDateInToday(today) else { refreshDay(); return }
        launchSession = session
        launchWithinPlan = withinPlan
        showWorkout = true
    }

    private func mealCard(at date: Date) -> some View {
        let next = store.remainingMeals(at: date).first
        let option = next.flatMap { store.selectedMeal($0, date: date) }
        let after = next.map { store.trainingBeforeMeal($0, on: date) != nil } ?? false
        return Button {
            mealFocus = next ?? .dinner
            selection = .food
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if let meal = next {
                        Text(after ? "练后这餐 · " + meal.rawValue : meal.rawValue + "吃什么")
                            .font(.caption.weight(.semibold))
                        Text(option?.name ?? "换个饮食偏好试试").font(.headline)
                        if let option { Text(option.protein.label).font(.footnote) }
                    } else {
                        Text("晚餐已记录").font(.caption.weight(.semibold))
                        Text(store.eatenMeal(.dinner, date: date) ?? "查看用餐记录").font(.headline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                if !typeSize.isAccessibilitySize {
                    Image("MealBowl").resizable().scaledToFit().frame(width: 92, height: 72)
                        .rotationEffect(.degrees(-5)).accessibilityHidden(true)
                }
            }
            .foregroundStyle(Color(red: 0.24, green: 0.20, blue: 0.14))
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color(red: 0.925, green: 0.89, blue: 0.81), in: RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityHint(next == nil ? "查看用餐记录" : "打开饮食")
        .accessibilityIdentifier("today.meal")
    }

    private static func shortDate(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    static func dateLabel(_ date: Date) -> String {
        shortDate(date) + " · " + Weekday.on(date).label
    }
}
