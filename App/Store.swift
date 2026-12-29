import AVFoundation
import Foundation
import SwiftUI

struct AppData: Codable {
    var didDismissOnboarding = false
    var profile: Athlete?
    var plan = Plan()
    var logs: [WorkoutLog] = []
    var workoutDraft: WorkoutDraft?
    var restSeconds: Int?
    var posts: [Post] = []
    var clips: [TrainingClip]?
    var pendingPhoneClips: [TrainingClip]?
    var mealSelections: [String: String] = [:]
    var mealDiary: [String: String]?
    var mealCity: MealCity?
    var mealShops: MealShopDirectory?
    var personalMovements: [LibraryMovement]?
    // Private cues belong to the person, never to a shared log or post.
    var movementReminders: [MovementReminder]?
    var weeklySchedules: [String: WeeklySchedule]?

    mutating func recordWeeklySchedule(on date: Date) {
        let key = WeeklySchedule.key(for: date)
        let completed = logs.first { $0.withinPlan && Calendar.current.isDate($0.date, inSameDayAs: date) }?.name
        guard let schedule = WeeklySchedule.recording(plan, on: date, completedToday: completed,
                                                      previous: weeklySchedules?[key]) else { return }
        weeklySchedules = (weeklySchedules ?? [:]).merging([key: schedule]) { _, updated in updated }
    }
}

@MainActor
final class FitnessStore: ObservableObject {
    typealias AnalysisOperation = (@escaping @Sendable (Double) async -> Void) async throws -> MotionReview
    private struct PendingAnalysis {
        let id: UUID
        let operation: AnalysisOperation
    }
    @Published private(set) var data = AppData()
    @Published var storageError: String?
    @Published private(set) var analyzingClip: UUID?
    @Published private(set) var analysisPace = AnalysisPace()
    @Published private(set) var latestReportWait: ReportWait?
    var analysisProgress: Double { analysisPace.fraction }
    @Published private(set) var analysisFailures: [UUID: String] = [:]
    @Published private var analysisQueue: [PendingAnalysis] = []
    private var analysisRun: Task<Void, Never>?
    private var analysisToken: UUID?
    let analysisActivity = AnalysisActivity()
    private let stateURL: URL
    private var canWrite = true
    @Published private(set) var busyPhoneClips: Set<UUID> = []
    // Never include a training photo, appearance or lock in AppData or the queue.
    @Published private(set) var trainingLock: TrainingPhotoLock?

    @discardableResult
    func setTrainingLock(_ lock: TrainingPhotoLock?, for workoutID: UUID) -> Bool {
        guard data.workoutDraft?.id == workoutID,
              lock == nil || lock?.workoutID == workoutID else { return false }
        trainingLock = lock
        return true
    }

    init(stateURL: URL = URL.applicationSupportDirectory.appending(path: "PrivateFitness/training-state.json")) {
        self.stateURL = stateURL
        do {
            do {
                data = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: stateURL))
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                // Never infer a fresh install from fileExists returning false. The index
                // can be unavailable while protected media are still on this device.
                if try !managedMedia(folderName: "Clips", ext: "mov").isEmpty ||
                    !managedMedia(folderName: "PostPhotos", ext: "jpg").isEmpty {
                    canWrite = false
                    storageError = "找不到训练记录文件。已保留本机录像和照片，暂时不能保存新记录。请解锁设备后重新打开应用。"
                }
                return
            }
            cleanUnusedPhotos()
            cleanUnusedClips()
        } catch {
            canWrite = false
            storageError = "未能读取现有记录。原文件已保留，请尝试重新打开应用。"
        }
    }

    var profile: Athlete { data.profile ?? Athlete() }
    var plan: Plan { data.plan }
    var movements: [LibraryMovement] {
        let personal = data.personalMovements ?? []
        let names = Set(personal.map { LibraryMovement.nameKey($0.name) })
        return personal + LibraryMovement.all.filter { !names.contains(LibraryMovement.nameKey($0.name)) }
    }

    func addPersonalMovement(_ move: LibraryMovement) -> String? {
        let key = LibraryMovement.nameKey(move.name)
        guard !key.isEmpty, move.name.count <= 48 else { return "动作名称请填写 1 至 48 个字。" }
        guard move.cue.count <= 160 else { return "动作提示最多 160 个字。" }
        guard LibraryMovement.units.contains(move.unit), LibraryMovement.areas.contains(move.area),
              LibraryMovement.equipment.contains(move.gear) else { return "请选择部位、器械和记录单位。" }
        guard !movements.contains(where: { LibraryMovement.nameKey($0.name) == key }) else {
            return "动作库已有同名动作，可返回搜索并使用。"
        }
        guard mutate({ $0.personalMovements = [move] + ($0.personalMovements ?? []) }) else { return storageError }
        return nil
    }

    @discardableResult
    func selectWorkoutExercise(at index: Int, in workoutID: UUID) -> Bool {
        guard let draft = data.workoutDraft, draft.id == workoutID,
              draft.session.exercises.indices.contains(index) else { return false }
        if draft.exerciseIndex == index { return true }
        return mutate { $0.workoutDraft?.exerciseIndex = index }
    }

    func selectMovement(_ move: LibraryMovement, in workoutID: UUID) -> Int? {
        guard var draft = data.workoutDraft, draft.id == workoutID else { return nil }
        if let i = draft.session.exercises.firstIndex(where: { $0.name == move.name && $0.unit == move.unit }) {
            draft.exerciseIndex = i
        } else {
            draft.exerciseIndex = draft.session.exercises.count
            draft.session.exercises.append(move.exercise)
        }
        return mutate { $0.workoutDraft = draft } ? draft.exerciseIndex : nil
    }

    func completeOnboarding(profile: Athlete, plan: Plan) {
        mutate { model in
            model.didDismissOnboarding = true
            model.profile = profile
            model.plan = plan
            model.recordWeeklySchedule(on: .now)
        }
    }

    func skipOnboarding() { mutate { $0.didDismissOnboarding = true } }

    func resetLocalData() -> Bool {
        guard mutate({ $0 = AppData() }) else { return false }
        latestReportWait = nil
        busyPhoneClips.removeAll()
        StationBrowser.clearSession()
        analysisQueue.removeAll()
        if let analyzingClip { cancelAnalysis(for: analyzingClip) }
        analysisFailures.removeAll()
        cleanUnusedPhotos()
        cleanUnusedClips()
        return true
    }

    @discardableResult
    func saveProfile(_ profile: Athlete) -> Bool { mutate { $0.profile = profile } }

    func updateDiet(_ profile: Athlete) -> Bool {
        mutate { model in
            var saved = model.profile ?? Athlete()
            saved.highCarbDays = profile.highCarbDays
            saved.exclusions = profile.exclusions
            saved.mealBudget = profile.mealBudget
            model.profile = saved
        }
    }
    func savePlan(_ plan: Plan, on date: Date = .now) -> Bool {
        mutate {
            $0.recordWeeklySchedule(on: date)
            $0.plan = plan
            $0.recordWeeklySchedule(on: date)
        }
    }

    func archiveCurrentWeek(on date: Date = .now) {
        let key = WeeklySchedule.key(for: date)
        guard data.weeklySchedules?[key] == nil, !plan.isEmpty else { return }
        mutate { $0.recordWeeklySchedule(on: date) }
    }

    func openWorkout(_ session: TrainingSession, withinPlan: Bool) -> WorkoutDraft? {
        if let current = data.workoutDraft { return current }
        return newWorkout(session, withinPlan: withinPlan, referenceDate: nil)
    }

    func canMoveEmptyWorkoutToToday(_ id: UUID, now: Date = .now) -> Bool {
        guard let draft = data.workoutDraft, draft.id == id,
              draft.startedAt < Calendar.current.startOfDay(for: now), draft.sets.isEmpty else { return false }
        return !clips.contains { $0.workoutID == id } && pendingPhoneClips(for: id).isEmpty
    }

    func moveEmptyWorkoutToToday(_ id: UUID, now: Date = .now) -> WorkoutDraft? {
        // Recheck the live draft: a queued camera save may have finished since the card appeared.
        guard canMoveEmptyWorkoutToToday(id, now: now), let draft = data.workoutDraft else { return nil }
        let planned = draft.withinPlan && draft.referenceDate == nil &&
            plan.session(on: now, today: now)?.id == draft.session.id &&
            !data.logs.contains { $0.withinPlan && Calendar.current.isDate($0.date, inSameDayAs: now) }
        let updated = WorkoutDraft(id: id, startedAt: now, session: draft.session, withinPlan: planned,
                                   exerciseIndex: draft.exerciseIndex, plannedExercises: draft.plannedExercises,
                                   referenceDate: draft.referenceDate)
        return mutate {
            $0.workoutDraft = updated
            $0.recordWeeklySchedule(on: now)
        } ? updated : nil
    }

    func repeatWorkout(_ id: UUID) -> WorkoutDraft? {
        guard data.workoutDraft == nil, let source = data.logs.first(where: { $0.id == id }),
              let session = source.repeatSession else { return nil }
        return newWorkout(session, withinPlan: false, referenceDate: source.date)
    }

    func startUnrecorded(_ id: UUID, expecting preview: TrainingSession) -> WorkoutDraft? {
        guard data.workoutDraft == nil, let source = data.logs.first(where: { $0.id == id }),
              let session = source.unrecordedSession, session == preview else { return nil }
        return newWorkout(session, withinPlan: false, referenceDate: source.date)
    }

    private func newWorkout(_ session: TrainingSession, withinPlan: Bool, referenceDate: Date?) -> WorkoutDraft? {
        let draft = WorkoutDraft(id: UUID(), startedAt: .now, session: session, withinPlan: withinPlan,
                                 plannedExercises: withinPlan || referenceDate != nil ? session.exercises : nil,
                                 referenceDate: referenceDate)
        return mutate {
            $0.recordWeeklySchedule(on: draft.startedAt)
            $0.workoutDraft = draft
        } ? draft : nil
    }

    @discardableResult
    func addSet(_ record: SetRecord, to id: UUID, exerciseIndex: Int, now: Date = .now) -> Bool {
        guard data.workoutDraft?.id == id else { return false }
        return mutate {
            $0.workoutDraft?.sets.append(record)
            $0.workoutDraft?.exerciseIndex = exerciseIndex
            let seconds = $0.restSeconds ?? 90
            $0.workoutDraft?.restEndsAt = seconds > 0 && record.unit == "次" ? now.addingTimeInterval(Double(seconds)) : nil
        }
    }

    @discardableResult
    func undoSet(in id: UUID) -> Bool {
        guard let draft = data.workoutDraft, draft.id == id, !draft.sets.isEmpty else { return false }
        return mutate {
            _ = $0.workoutDraft?.sets.removeLast()
            $0.workoutDraft?.restEndsAt = nil
        }
    }

    func setRestSeconds(_ seconds: Int, now: Date = .now) {
        guard seconds >= 0 else { return }
        _ = mutate { model in
            let previousSeconds = model.restSeconds ?? 90
            model.restSeconds = seconds
            guard seconds > 0, let end = model.workoutDraft?.restEndsAt, end > now else {
                model.workoutDraft?.restEndsAt = nil
                return
            }
            let adjustedEnd = end.addingTimeInterval(Double(seconds) - Double(previousSeconds))
            model.workoutDraft?.restEndsAt = adjustedEnd > now ? adjustedEnd : nil
        }
    }

    @discardableResult
    func adjustCurrentRest(in id: UUID, by seconds: Int, now: Date = .now) -> Bool {
        guard let draft = data.workoutDraft, draft.id == id,
              let end = draft.restEndsAt, end > now, [-15, 15].contains(seconds) else { return false }
        let adjusted = end.addingTimeInterval(Double(seconds))
        return mutate { $0.workoutDraft?.restEndsAt = adjusted > now ? adjusted : nil }
    }

    func skipRest(in id: UUID) {
        guard data.workoutDraft?.id == id else { return }
        _ = mutate { $0.workoutDraft?.restEndsAt = nil }
    }

    func discardWorkout(_ id: UUID) -> Bool {
        guard data.workoutDraft?.id == id else { return false }
        return mutate { $0.workoutDraft = nil }
    }

    func finishWorkout(_ id: UUID, now: Date = .now) -> WorkoutLog? {
        let started = ProcessInfo.processInfo.systemUptime
        if let existing = data.logs.first(where: { $0.id == id }) { return existing }
        guard let draft = data.workoutDraft, draft.id == id else { return nil }
        let count = clips.filter { $0.workoutID == id }.count
        guard !draft.sets.isEmpty || count > 0 else { return nil }
        let planned = draft.withinPlan && plan.session(on: draft.startedAt, today: draft.startedAt)?.id == draft.session.id
        let log = WorkoutLog(id: id, date: draft.startedAt, name: draft.session.name, sets: draft.sets,
                             withinPlan: planned, capturedClips: count, finishedAt: now, remainingMeals: remainingMeals(at: now),
                             plannedExercises: draft.plannedExercises, referenceDate: draft.referenceDate)
        let saved = mutate {
            $0.logs.insert(log, at: 0)
            $0.workoutDraft = nil
            if planned { $0.plan.advance(on: log.date) }
            $0.recordWeeklySchedule(on: now)
        }
        guard saved else { return nil }
        let committed = ProcessInfo.processInfo.systemUptime
        latestReportWait = ReportWait(workout: id, start: started, saved: committed, report: videoReport(for: id))
        return log
    }

    func markRecapReady(for id: UUID) {
        guard latestReportWait?.workout == id, latestReportWait?.summary == nil else { return }
        latestReportWait?.showSummary(at: ProcessInfo.processInfo.systemUptime)
    }

    private func stopMeasuringVideo(_ id: UUID, saved: Bool = false) {
        guard latestReportWait?.videos[id] == .waiting else { return }
        latestReportWait?.finishVideo(id, at: saved ? ProcessInfo.processInfo.systemUptime : nil)
    }

    func correctSet(_ previous: SetRecord, in workoutID: UUID, amount: Int, kilograms: Double?,
                    duringWorkout: Bool = false) -> Bool {
        guard (1...3600).contains(amount),
              kilograms.map({ previous.unit == "次" && (0...1000).contains($0) }) ?? true else { return false }
        let replacement = SetRecord(id: previous.id, exercise: previous.exercise, reps: amount,
                                    kilograms: kilograms, timed: previous.timed, timeUnit: previous.timeUnit,
                                    videoClipID: previous.videoClipID)
        if duringWorkout {
            guard var draft = data.workoutDraft, draft.id == workoutID,
                  let index = draft.sets.firstIndex(of: previous) else { return false }
            draft.sets[index] = replacement
            return mutate { $0.workoutDraft = draft }
        }
        guard let index = data.logs.firstIndex(where: { $0.id == workoutID }),
              let setIndex = data.logs[index].sets.firstIndex(of: previous) else { return false }
        var log = data.logs[index]
        log.sets[setIndex] = replacement
        return updateSavedWorkout(log, at: index)
    }

    private func updateSavedWorkout(_ log: WorkoutLog, at index: Int,
                                    verifying: (clipIndex: Int, count: Int)? = nil) -> Bool {
        return mutate { model in
            if let verifying { model.clips?[verifying.clipIndex].confirmedRepetitions = verifying.count }
            model.logs[index] = log
            for i in model.posts.indices where model.posts[i].workout?.id == log.id {
                model.posts[i].workout = log
            }
        }
    }

    func removeWorkout(_ id: UUID, includingRecordings: Bool = false) {
        let recordings = includingRecordings ? Set((clips + (data.pendingPhoneClips ?? [])).filter { $0.workoutID == id }.map(\.id)) : []
        guard mutate({ model in
            model.logs.removeAll { $0.id == id }
            for index in model.posts.indices where model.posts[index].workout?.id == id {
                model.posts[index].workout = nil
            }
            if !recordings.isEmpty {
                model.clips?.removeAll { recordings.contains($0.id) }
                model.pendingPhoneClips?.removeAll { recordings.contains($0.id) }
            }
        }) else { return }
        if latestReportWait?.workout == id { latestReportWait = nil }
        cleanupRemovedClips(recordings)
    }

    func addPost(text: String, workout: WorkoutLog? = nil, photo: Data? = nil) -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!body.isEmpty || photo != nil), body.count <= 600 else { return false }
        guard canWrite else { storageError = "现有记录暂时无法读取，请重新打开应用后再保存。"; return false }
        let post = Post(date: .now, text: body, workout: workout, hasPhoto: photo != nil)
        if let photo {
            do {
                let folder = photoURL(for: post).deletingLastPathComponent()
                try prepareDirectory(folder)
                try photo.write(to: photoURL(for: post), options: [.atomic, .completeFileProtection])
            } catch {
                storageError = "照片保存失败。请检查设备可用空间。"
                return false
            }
        }
        let saved = mutate { $0.posts.insert(post, at: 0) }
        if !saved, photo != nil { try? FileManager.default.removeItem(at: photoURL(for: post)) }
        return saved
    }

    func photoURL(for post: Post) -> URL {
        stateURL.deletingLastPathComponent().appending(path: "PostPhotos").appending(path: post.id.uuidString + ".jpg")
    }

    var clips: [TrainingClip] { data.clips ?? [] }

    func pendingPhoneClips(for workoutID: UUID?) -> [TrainingClip] {
        (data.pendingPhoneClips ?? []).filter { workoutID == nil || $0.workoutID == workoutID }
    }

    func clipURL(_ clip: TrainingClip) -> URL {
        stateURL.deletingLastPathComponent().appending(path: "Clips").appending(path: clip.id.uuidString + ".mov")
    }

    func reservePhoneClip(station: String, workoutID: UUID?, manualMovement: String? = nil) -> URL? {
        guard canWrite else { storageError = "现有记录暂时无法读取，请重新打开应用后再拍摄。"; return nil }
        // A sheet can outlive a draft. Already reserved movies still belong
        // to their original workout and can finish after its report is saved.
        if let workoutID, data.workoutDraft?.id != workoutID {
            storageError = "这次训练已经结束。请关闭拍摄页，从当前训练或首页重新打开相机。"
            return nil
        }
        let clip = TrainingClip(station: station, workoutID: workoutID, source: .phone,
                                manualMovement: station == ImportedExercise.other.station ? manualMovement : nil)
        let url = clipURL(clip)
        let folder = url.deletingLastPathComponent()
        do {
            try prepareDirectory(folder)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: folder.path)
        } catch {
            storageError = "无法创建录像文件夹，请解锁设备并检查可用空间。"
            return nil
        }
        guard mutate({ $0.pendingPhoneClips = ($0.pendingPhoneClips ?? []) + [clip] }) else { return nil }
        busyPhoneClips.insert(clip.id)
        return url
    }

    func finishPhoneClip(at url: URL, preview: ClipPreviewReader? = nil) async -> TrainingClip? {
        guard let clip = data.pendingPhoneClips?.first(where: { clipURL($0) == url }) else {
            if canWrite { cleanUnusedClips() }
            return nil
        }
        guard busyPhoneClips.remove(clip.id) != nil else { return nil }
        let same = preview?.matches(url: url, station: clip.station) == true
        return await recoverPhoneClip(clip, preview: same ? preview : nil) ? clip : nil
    }

    func recoverPendingPhoneClips() async {
        for clip in data.pendingPhoneClips ?? [] {
            if Task.isCancelled { return }
            _ = await recoverPhoneClip(clip)
        }
    }

    func recoverPhoneClip(_ clip: TrainingClip) async -> Bool {
        await recoverPhoneClip(clip, preview: nil)
    }

    private func recoverPhoneClip(_ clip: TrainingClip, preview: ClipPreviewReader?) async -> Bool {
        guard data.pendingPhoneClips?.contains(clip) == true,
              busyPhoneClips.insert(clip.id).inserted else { return false }
        defer { busyPhoneClips.remove(clip.id) }
        let url = clipURL(clip)
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if (attributes[.size] as? NSNumber)?.int64Value == 0 { removeClip(clip); return false }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // The app may have closed after the reservation and before the first camera frame.
            removeClip(clip)
            return false
        } catch { return false }
        do {
            let repaired = try await PhoneRecordingFile.readableCopyIfNeeded(of: url, preview: preview)
            defer { if let repaired { try? FileManager.default.removeItem(at: repaired) } }
            guard !Task.isCancelled, data.pendingPhoneClips?.contains(clip) == true else { return false }
            if let repaired { _ = try FileManager.default.replaceItemAt(url, withItemAt: repaired) }
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            return commitRecording(clip)
        } catch {
            return false
        }
    }

    private func commitRecording(_ clip: TrainingClip) -> Bool {
        guard data.pendingPhoneClips?.contains(clip) == true,
              !clips.contains(where: { $0.id == clip.id }) else { return false }
        return mutate { model in
            model.pendingPhoneClips?.removeAll { $0.id == clip.id }
            model.clips = [clip] + (model.clips ?? [])
            if let index = model.logs.firstIndex(where: { $0.id == clip.workoutID }) {
                let previous = model.logs[index].capturedClips ?? 0
                model.logs[index].capturedClips = max(previous + 1, model.clips?.filter { $0.workoutID == clip.workoutID }.count ?? 0)
                for i in model.posts.indices where model.posts[i].workout?.id == clip.workoutID {
                    model.posts[i].workout = model.logs[index]
                }
            }
        }
    }

    enum ClipDestination: Equatable {
        case existing(UUID)
        case planned(UUID)
        case free
    }

    func canAttachClip(_ clip: TrainingClip) -> Bool {
        if let owner = clip.workoutID,
           data.workoutDraft?.id == owner || data.logs.contains(where: { $0.id == owner }) { return false }
        // A retained recording may outlive its discarded draft or deleted report.
        // Never let the same video serve two independently recorded sets.
        return data.workoutDraft?.sets.contains(where: { $0.videoClipID == clip.id }) != true
            && !data.logs.contains { $0.sets.contains { $0.videoClipID == clip.id } }
    }

    func availableSessionForClip(on date: Date) -> TrainingSession? {
        guard data.workoutDraft == nil,
              !data.logs.contains(where: { $0.withinPlan && Calendar.current.isDate($0.date, inSameDayAs: date) })
        else { return nil }
        return plan.session(on: date, today: date)
    }

    /// Keep the existing clip ID, on-disk movie, selected person and review.
    /// Persist its new owner and any newly created draft in a single write.
    func attachClip(_ clipID: UUID, to destination: ClipDestination, now: Date = .now) -> Bool {
        guard let index = clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let clip = clips[index]
        guard canAttachClip(clip), FileManager.default.fileExists(atPath: clipURL(clip).path) else { return false }
        let draft: WorkoutDraft
        switch destination {
        case .existing(let id):
            guard let current = data.workoutDraft, current.id == id else { return false }
            draft = current
        case .planned(let id):
            guard let session = availableSessionForClip(on: now), session.id == id else { return false }
            draft = WorkoutDraft(id: UUID(), startedAt: now, session: session, withinPlan: true,
                                 plannedExercises: session.exercises)
        case .free:
            guard data.workoutDraft == nil else { return false }
            draft = WorkoutDraft(id: UUID(), startedAt: now, session: TrainingSession(name: "自由训练"), withinPlan: false)
        }
        return mutate { model in
            if model.workoutDraft == nil { model.recordWeeklySchedule(on: now) }
            model.workoutDraft = draft
            model.clips?[index].workoutID = draft.id
        }
    }

    func saveClip(file: URL, station: String, workoutID: UUID?) -> Bool {
        let clip = TrainingClip(station: station, workoutID: workoutID, source: .phone)
        return stageRecording(file: file, clip: clip) && commitRecording(clip)
    }

    // Return the exact, committed recording so callers can present it after a
    // file picker or station disappears, even if a different clip saves next.
    func saveImportedClip(file: URL, station: String, workoutID: UUID?, source: CaptureSource,
                          manualMovement: String? = nil) async -> TrainingClip? {
        guard let clip = await stageImportedClip(file: file, station: station, workoutID: workoutID,
                                                source: source, manualMovement: manualMovement)
        else { return nil }
        guard commitRecording(clip) else {
            storageError = "静音录像已保留。请到「本机录像」恢复这段，暂时不要重复导入。"
            return nil
        }
        return clip
    }

    // Only the silent export may enter the library, including its recovery queue.
    func stageImportedClip(file: URL, station: String, workoutID: UUID?, source: CaptureSource,
                           manualMovement: String? = nil) async -> TrainingClip? {
        guard source != .phone, file.isFileURL, !Task.isCancelled else { return nil }
        do {
            try await PhoneRecordingFile.requireSilentVideo(at: file)
        } catch {
            storageError = "无法确认静音录像，请重新导入原始视频。"
            return nil
        }
        guard !Task.isCancelled else { return nil }
        if let workoutID, data.workoutDraft?.id != workoutID {
            storageError = "这次训练已结束。请从录像库入口重新保存这段录像。"
            return nil
        }
        let clip = TrainingClip(station: station, workoutID: workoutID, source: source,
                                manualMovement: station == ImportedExercise.other.station ? manualMovement : nil)
        return stageRecording(file: file, clip: clip) ? clip : nil
    }

    // Persist the ticket before moving the file. A crash or failed second state
    // write leaves the original clip ID, source, owner and file recoverable.
    private func stageRecording(file: URL, clip: TrainingClip) -> Bool {
        guard canWrite else { storageError = "现有记录暂时无法读取，请重新打开应用后再保存。"; return false }
        let destination = clipURL(clip)
        do {
            try prepareDirectory(destination.deletingLastPathComponent())
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
        } catch {
            storageError = "训练录像保存失败，请检查本机可用空间。"
            return false
        }
        guard mutate({ $0.pendingPhoneClips = ($0.pendingPhoneClips ?? []) + [clip] }) else { return false }
        do {
            try FileManager.default.moveItem(at: file, to: destination)
            return true
        } catch {
            // Do not delete the caller's only copy or someone else's destination.
            mutate { $0.pendingPhoneClips?.removeAll { $0.id == clip.id } }
            storageError = "训练录像保存失败，请检查本机可用空间。"
            return false
        }
    }

    func removeClip(_ clip: TrainingClip) {
        if mutate({ model in
            model.clips?.removeAll { $0.id == clip.id }
            model.pendingPhoneClips?.removeAll { $0.id == clip.id }
        }) {
            cleanupRemovedClips([clip.id])
        }
    }

    private func cleanupRemovedClips(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        latestReportWait?.remove(ids)
        busyPhoneClips.subtract(ids)
        analysisQueue.removeAll { ids.contains($0.id) }
        if let analyzingClip, ids.contains(analyzingClip) { cancelAnalysis(for: analyzingClip) }
        for id in ids { analysisFailures.removeValue(forKey: id) }
        cleanUnusedClips()
    }

    @discardableResult
    func startAnalysis(for id: UUID, operation: @escaping AnalysisOperation) -> Task<Void, Never>? {
        guard analyzingClip == nil, let original = clips.first(where: { $0.id == id }) else { return nil }
        let token = UUID()
        analysisToken = token
        analysisPace = AnalysisPace()
        analysisFailures[id] = nil
        analyzingClip = id
        analysisRun = Task {
            defer {
                if analysisToken == token {
                    // Failed and stale jobs never produce a successful wait sample.
                    stopMeasuringVideo(id)
                    analysisToken = nil
                    analyzingClip = nil
                    analysisPace = AnalysisPace()
                    analysisRun = nil
                    startNextAnalysis()
                }
            }
            do {
                try Task.checkCancellation()
                try await analysisActivity.checkpoint()
                let progress: @Sendable (Double) async -> Void = { fraction in
                    await self.recordAnalysisProgress(fraction, token: token)
                }
                let interruptions = analysisActivity.interruptions
                let result: MotionReview
                do {
                    result = try await operation(progress)
                } catch {
                    // The system can invalidate a decoder or ML request as we
                    // leave the foreground. Reopen once, revalidating the seed.
                    guard !(error is ClipSelectionLost), !Task.isCancelled, analysisToken == token,
                          analysisActivity.interruptions != interruptions,
                          clips.contains(where: { $0.id == id && $0.pendingAnalysis != nil }) else { throw error }
                    try await analysisActivity.checkpoint()
                    analysisPace = AnalysisPace()
                    result = try await operation(progress)
                }
                try await analysisActivity.checkpoint()
                guard !Task.isCancelled, analysisToken == token else { return }
                guard let current = clips.first(where: { $0.id == id }),
                      current.review == original.review, current.pendingAnalysis == original.pendingAnalysis
                else { return }
                let review: MotionReview
                if let selection = original.pendingAnalysis, selection.resumeAfter != nil {
                    guard let combined = original.review?.continuing(with: result, selection: selection) else {
                        throw ClipSelectionLost()
                    }
                    review = combined
                } else {
                    review = result
                }
                if !saveReview(review, for: id) { analysisFailures[id] = storageError ?? "分析结果保存失败，请重试。" }
            } catch {
                if !Task.isCancelled, analysisToken == token {
                    if let index = clips.firstIndex(where: { $0.id == id }) {
                        let failure: ClipAnalysisFailure
                        if error is ClipSelectionLost {
                            failure = .choosePerson
                        } else if ClipAnalysisFailure.isPoseUnavailable(error) {
                            failure = .poseUnavailable(clips[index].pendingAnalysis)
                        } else {
                            failure = .processing(clips[index].pendingAnalysis)
                        }
                        if !mutate({
                            $0.clips?[index].analysisFailure = failure
                            $0.clips?[index].pendingAnalysis = nil
                        }) { analysisFailures[id] = storageError ?? failure.message }
                    }
                }
            }
        }
        return analysisRun
    }

    private func recordAnalysisProgress(_ fraction: Double, token: UUID) async {
        guard analysisToken == token else { return }
        do { try await analysisActivity.checkpoint() } catch { return }
        guard analysisToken == token else { return }
        analysisPace.record(fraction, at: ProcessInfo.processInfo.systemUptime)
    }

    func queuedAnalysisPosition(for id: UUID) -> Int? {
        analysisQueue.firstIndex(where: { $0.id == id }).map { $0 + 1 }
    }

    @discardableResult
    func enqueueAnalysis(for id: UUID, selection: ClipAnalysisSelection) -> Bool {
        // The queue in memory can be empty after a relaunch or memory warning.
        // Only cancellation may discard a saved subject before the job resumes.
        guard analyzingClip != id, queuedAnalysisPosition(for: id) == nil,
              let index = clips.firstIndex(where: { $0.id == id && $0.canAnalyze }),
              clips[index].pendingAnalysis == nil,
              selection.resumeAfter == nil || clips[index].review?.acceptsContinuation(selection) == true,
              mutate({
                  $0.clips?[index].pendingAnalysis = selection
                  $0.clips?[index].analysisFailure = nil
              }) else { return false }
        return enqueueSavedAnalysis(for: clips[index], selection: selection)
    }

    @discardableResult
    func retryAnalysis(for id: UUID) -> Bool {
        guard var selection = clips.first(where: { $0.id == id })?.analysisFailure?.retrySelection else { return false }
        selection.queuedAt = .now
        return enqueueAnalysis(for: id, selection: selection)
    }

    func pauseAnalysesForBackground() {
        latestReportWait?.interrupt()
        analysisActivity.pause()
        analysisPace.resetEstimate()
    }

    func resumePendingAnalyses() {
        analysisActivity.resume()
        startNextAnalysis()
        let pending = clips.compactMap { clip in clip.pendingAnalysis.map { (clip, $0) } }
            .sorted { $0.1.queuedAt < $1.1.queuedAt }
        for (clip, selection) in pending where clip.canAnalyze {
            _ = enqueueSavedAnalysis(for: clip, selection: selection)
        }
    }

    func suspendPendingAnalyses() {
        let pending = Set(clips.filter { $0.pendingAnalysis != nil }.map(\.id))
        for id in pending { stopMeasuringVideo(id) }
        analysisQueue.removeAll { pending.contains($0.id) }
        if let analyzingClip, pending.contains(analyzingClip) { stopRunningAnalysis() }
    }

    private func enqueueSavedAnalysis(for clip: TrainingClip, selection: ClipAnalysisSelection) -> Bool {
        let url = clipURL(clip)
        let activity = analysisActivity
        return enqueueAnalysis(for: clip.id) { progress in
            // A resumed queue must validate the anchor and the physical file again.
            if selection.resumeAfter != nil && clip.review?.acceptsContinuation(selection) != true {
                throw ClipSelectionLost()
            }
            return try await ClipAnalysisWorker().analyze(url: url, station: clip.station,
                selection: selection, activity: activity, progress: progress)
        }
    }

    @discardableResult
    func enqueueAnalysis(for id: UUID, operation: @escaping AnalysisOperation) -> Bool {
        guard analyzingClip != id, queuedAnalysisPosition(for: id) == nil,
              clips.contains(where: { $0.id == id }) else { return false }
        if analyzingClip == nil && !analysisActivity.isPaused { return startAnalysis(for: id, operation: operation) != nil }
        analysisFailures[id] = nil
        analysisQueue.append(PendingAnalysis(id: id, operation: operation))
        return true
    }

    private func startNextAnalysis() {
        guard !analysisActivity.isPaused else { return }
        while analyzingClip == nil && !analysisQueue.isEmpty {
            let next = analysisQueue.removeFirst()
            if startAnalysis(for: next.id, operation: next.operation) != nil { return }
        }
    }

    func cancelAnalysis(for id: UUID) {
        guard clearPendingAnalysis(for: id) else { return }
        stopMeasuringVideo(id)
        analysisQueue.removeAll { $0.id == id }
        guard analyzingClip == id else { return }
        stopRunningAnalysis()
        startNextAnalysis()
    }

    private func stopRunningAnalysis() {
        analysisRun?.cancel()
        analysisRun = nil
        analysisToken = nil
        analysisPace = AnalysisPace()
        analyzingClip = nil
    }

    private func clearPendingAnalysis(for id: UUID) -> Bool {
        guard let index = clips.firstIndex(where: { $0.id == id && $0.pendingAnalysis != nil }) else { return true }
        return mutate { $0.clips?[index].pendingAnalysis = nil }
    }

    func analysisLabel(for clip: TrainingClip) -> String {
        if analyzingClip == clip.id { return "正在分析 · " + analysisPace.percent }
        if let position = queuedAnalysisPosition(for: clip.id) { return "等候分析 · 排在第 \(position) 段" }
        if clip.pendingAnalysis != nil && analysisFailures[clip.id] == nil { return "已保存分析起点 · 等待恢复" }
        if let failure = analysisFailures[clip.id] ?? clip.analysisFailure?.message { return failure }
        if let count = clip.confirmedRepetitions { return "本人核对 · \(count) 次" }
        if clip.canAnalyze {
            return clip.countingHeadline ?? (clip.isLegPress ? "回看核对，或尝试侧拍计次" : "点选训练者，分析本段动作")
        }
        return clip.recordedExerciseName == nil ? "回看整段录像" : "回看并核对次数"
    }

    func saveReview(_ review: MotionReview, for id: UUID) -> Bool {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return false }
        let saved = mutate {
            $0.clips?[index].review = review
            $0.clips?[index].pendingAnalysis = nil
            $0.clips?[index].analysisFailure = nil
        }
        stopMeasuringVideo(id, saved: saved)
        return saved
    }

    func confirmRepetitions(_ count: Int?, for id: UUID) -> Bool {
        guard count.map({ (0...999).contains($0) }) ?? true,
              let index = clips.firstIndex(where: { $0.id == id }) else { return false }
        return mutate { $0.clips?[index].confirmedRepetitions = count }
    }

    struct VideoSetContext: Equatable {
        let workoutID: UUID
        let exercise: String
        let clipID: UUID
        let records: [SetRecord]
        // A removed clip's ID is still useful provenance. Resolve availability
        // from the current library without mutating historical sets or posts.
        private let removedSources: Set<UUID>

        var linked: SetRecord? { records.first { $0.videoClipID == clipID } }

        func canReplace(_ record: SetRecord) -> Bool {
            guard records.contains(record) else { return false }
            if let linked { return record == linked }
            guard let source = record.videoClipID else { return true }
            return removedSources.contains(source)
        }

        var hasReplacementChoice: Bool { linked == nil && records.contains(where: canReplace) }

        init?(clip: TrainingClip, sets: [SetRecord], libraryIDs: Set<UUID>? = nil) {
            guard let workoutID = clip.workoutID, let exercise = clip.recordedExerciseName else { return nil }
            let key = LibraryMovement.nameKey(exercise)
            let matches = sets.filter { $0.unit == "次" && LibraryMovement.nameKey($0.exercise) == key }
            let links = sets.filter { $0.videoClipID == clip.id }
            // The editor and write path both address sets by ID. Refuse an
            // ambiguous target rather than updating several rows together.
            guard links.count <= 1, links.allSatisfy({ matches.contains($0) }),
                  Set(sets.map(\.id)).count == sets.count else { return nil }
            if let libraryIDs {
                let sources = sets.compactMap(\.videoClipID)
                let frequency = Dictionary(grouping: sources, by: { $0 })
                removedSources = Set(matches.compactMap(\.videoClipID).filter {
                    $0 != clip.id && !libraryIDs.contains($0) && frequency[$0]?.count == 1
                })
            } else {
                removedSources = []
            }
            self.workoutID = workoutID
            self.exercise = exercise
            self.clipID = clip.id
            self.records = matches
        }
    }

    func videoSets(for workoutID: UUID) -> [SetRecord]? {
        data.workoutDraft.flatMap { $0.id == workoutID ? $0.sets : nil }
            ?? data.logs.first { $0.id == workoutID }?.sets
    }

    func videoSetContext(for id: UUID) -> VideoSetContext? {
        guard let clip = clips.first(where: { $0.id == id }),
              let workoutID = clip.workoutID, let sets = videoSets(for: workoutID) else { return nil }
        // Protect live clips even if their file is temporarily unreadable or
        // they belong to another workout. Pending phone saves are live too.
        let libraryIDs = Set(clips.map(\.id)).union((data.pendingPhoneClips ?? []).map(\.id)).union(busyPhoneClips)
        return VideoSetContext(clip: clip, sets: sets, libraryIDs: libraryIDs)
    }

    // A draft save can never fall through to the finished-workout path.
    // Keep the exact review and candidate sets the user actually saw.
    struct DraftVideoSet: Equatable {
        let clip: TrainingClip
        let context: VideoSetContext
        let suggestion: Int?
    }

    func draftVideoSet(for item: WorkoutVideoReport.Item) -> DraftVideoSet? {
        let clip = item.clip
        guard clip.source == .phone, clip.canAnalyze, !clip.isLegPress,
              item.accounting == .unconfirmed, let review = item.currentReview,
              let id = clip.workoutID, data.workoutDraft?.id == id,
              !data.logs.contains(where: { $0.id == id }),
              let context = videoSetContext(for: clip.id), context.workoutID == id,
              context.linked == nil, !context.hasReplacementChoice else { return nil }
        // A user-selected excerpt must never be offered as the full set.
        // A verified stationary lead-in can be confirmed with one explicit
        // tap. Keep the original start, warning and replay window unchanged.
        let checkedStart = review.checkedSetup == true && review.requestedStart.map {
            $0 > 0 && $0 <= 9 && abs($0 - review.start) <= 0.1
        } == true
        let canSuggest = (item.suggestedCount != nil || checkedStart) &&
            review.requestedEnd == nil && review.stopReason == nil && !review.interrupted &&
            !review.hasTrackingGaps && review.hasUsableCoverage && !review.needsCoverageReview &&
            review.validCycles && (1...999).contains(review.completions.count) &&
            review.start >= 0 && review.end.isFinite &&
            review.visibleSamples <= review.samples && review.visibleSamples >= review.completions.count
        return DraftVideoSet(clip: clip, context: context, suggestion: canSuggest ? review.completions.count : nil)
    }

    // A visible suggestion for consecutive sets, never a default for a
    // review from the library, a later workout, or an unrelated live set.
    func previousVideoWeight(for offer: DraftVideoSet, after id: UUID?) -> Double? {
        let current = offer.clip
        guard let id, offer.suggestion != nil, current.source == .phone,
              let station = GymStation(rawValue: current.station), station == .rack || station == .bench || station == .cable,
              let draft = data.workoutDraft, draft.id == current.workoutID,
              let last = draft.sets.last, last.videoClipID == id, offer.context.records.last == last,
              let kg = last.kilograms, kg > 0, kg <= 1000, (kg * 100).rounded() / 100 == kg,
              clips.first == current, let prior = clips.dropFirst().first,
              prior.id == id, prior.id != current.id, prior.date <= current.date,
              prior.source == .phone, prior.station == current.station,
              prior.workoutID == draft.id, prior.confirmedRepetitions == last.reps,
              prior.pendingAnalysis == nil, prior.analysisFailure == nil,
              draft.sets.filter({ $0.videoClipID == id }).count == 1,
              clips.filter({ $0.id == id }).count == 1 else { return nil }
        return kg
    }

    func confirmDraftVideoSet(_ offer: DraftVideoSet, after id: UUID?, displayedWeight: Double?) -> Bool {
        guard let count = offer.suggestion,
              previousVideoWeight(for: offer, after: id) == displayedWeight else { return false }
        return saveDraftVideoSet(offer, count: count, kilograms: displayedWeight)
    }

    func saveDraftVideoSet(_ offer: DraftVideoSet, count: Int, kilograms: Double? = nil) -> Bool {
        let snapshot = offer.clip
        guard (1...999).contains(count), kilograms.map({ (0...1000).contains($0) }) ?? true,
              let item = videoReportItem(for: snapshot.id), draftVideoSet(for: item) == offer,
              let index = clips.firstIndex(of: snapshot), clips.filter({ $0.id == snapshot.id }).count == 1,
              FileManager.default.isReadableFile(atPath: clipURL(snapshot).path) else { return false }
        let record = SetRecord(exercise: offer.context.exercise, reps: count,
                               kilograms: kilograms, videoClipID: snapshot.id)
        // This records a completed set, possibly viewed after another set.
        // Leave the current exercise and running rest timer untouched.
        return mutate {
            $0.clips?[index].confirmedRepetitions = count
            $0.workoutDraft?.sets.append(record)
        }
    }

    // Only a reviewed full phone recording in a finished workout may skip
    // the separate count and set editors. Keep ambiguous links in the editor.
    func quickSetContext(for item: WorkoutVideoReport.Item) -> VideoSetContext? {
        let clip = item.clip
        guard clip.source == .phone, item.suggestedCount != nil,
              let review = item.currentReview, review.validCycles,
              review.start >= 0, review.end.isFinite, (review.requestedStart ?? 0) == 0,
              review.visibleSamples <= review.samples, review.visibleSamples >= review.completions.count,
              let workout = clip.workoutID, data.workoutDraft?.id != workout,
              data.logs.contains(where: { $0.id == workout }),
              let context = videoSetContext(for: clip.id), context.workoutID == workout,
              context.linked == nil, !context.hasReplacementChoice else { return nil }
        return context
    }

    // One explicit tap, one atomic write. Even a stale button must not
    // save after a reanalysis, a manual edit, removal or a previous tap.
    func saveQuickSet(_ snapshot: TrainingClip, expecting context: VideoSetContext) -> Bool {
        guard let item = videoReportItem(for: snapshot.id), item.clip == snapshot,
              let count = item.suggestedCount, quickSetContext(for: item) == context,
              let clipIndex = clips.firstIndex(of: snapshot),
              clips.lazy.filter({ $0.id == snapshot.id }).count == 1,
              FileManager.default.isReadableFile(atPath: clipURL(snapshot).path),
              let index = data.logs.firstIndex(where: { $0.id == context.workoutID }) else { return false }
        var log = data.logs[index]
        log.sets.append(SetRecord(exercise: context.exercise, reps: count, kilograms: nil, videoClipID: snapshot.id))
        return updateSavedWorkout(log, at: index, verifying: (clipIndex, count))
    }

    func saveVideoSet(for id: UUID, count: Int, replacing previous: SetRecord?, kilograms: Double?,
                      expecting snapshot: VideoSetContext? = nil) -> Bool {
        guard (1...999).contains(count), clips.first(where: { $0.id == id })?.confirmedRepetitions == count,
              let context = videoSetContext(for: id), snapshot == nil || snapshot == context,
              kilograms.map({ (0...1000).contains($0) }) ?? true else { return false }
        let record: SetRecord
        if let previous {
            guard context.canReplace(previous) else { return false }
            // Replacing a historical source requires an explicit choice from
            // the editor that already saw it as removed, never a stale save.
            if let source = previous.videoClipID, source != id, snapshot == nil { return false }
            record = SetRecord(id: previous.id, exercise: previous.exercise, reps: count,
                               kilograms: previous.kilograms, timed: previous.timed,
                               timeUnit: previous.timeUnit, videoClipID: id)
        } else {
            guard context.linked == nil else { return false }
            record = SetRecord(exercise: context.exercise, reps: count, kilograms: kilograms, videoClipID: id)
        }
        return writeVideoSet(record, replacing: previous, in: context)
    }

    // Clearing a zero-count discrepancy must never erase a manually logged set.
    func unlinkZeroCountSet(in context: VideoSetContext) -> Bool {
        guard clips.first(where: { $0.id == context.clipID })?.confirmedRepetitions == 0,
              videoSetContext(for: context.clipID) == context, let previous = context.linked else { return false }
        var record = previous
        record.videoClipID = nil
        return writeVideoSet(record, replacing: previous, in: context)
    }

    private func writeVideoSet(_ record: SetRecord, replacing previous: SetRecord?, in context: VideoSetContext) -> Bool {
        func updated(_ records: [SetRecord]) -> [SetRecord] {
            guard let previous else { return records + [record] }
            return records.map { $0.id == previous.id ? record : $0 }
        }
        if let draft = data.workoutDraft, draft.id == context.workoutID {
            return mutate { $0.workoutDraft?.sets = updated(draft.sets) }
        }
        guard let index = data.logs.firstIndex(where: { $0.id == context.workoutID }) else { return false }
        var log = data.logs[index]
        log.sets = updated(log.sets)
        return updateSavedWorkout(log, at: index)
    }

    private func cleanUnusedClips() {
        cleanMedia(folderName: "Clips", ext: "mov", keeping: Set((clips + (data.pendingPhoneClips ?? [])).map(\.id)))
    }

    private func cleanUnusedPhotos() {
        let photos = data.posts.filter { $0.hasPhoto == true }
        cleanMedia(folderName: "PostPhotos", ext: "jpg", keeping: Set(photos.map(\.id)))
    }

    private func managedMedia(folderName: String, ext: String) throws -> [(UUID, URL)] {
        let folder = stateURL.deletingLastPathComponent().appending(path: folderName)
        do {
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            return files.compactMap { file in
                guard file.pathExtension == ext, let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent)
                else { return nil }
                return (id, file)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
    }

    private func cleanMedia(folderName: String, ext: String, keeping ids: Set<UUID>) {
        guard canWrite else { return }
        do {
            for (id, file) in try managedMedia(folderName: folderName, ext: ext) where !ids.contains(id) {
                try FileManager.default.removeItem(at: file)
            }
        } catch {
            storageError = "部分媒体文件未能清理。请解锁设备后重新打开应用，应用会重试。"
        }
    }

    func removePost(_ id: UUID) {
        guard let post = data.posts.first(where: { $0.id == id }),
              mutate({ $0.posts.removeAll { $0.id == id } }) else { return }
        if post.hasPhoto == true {
            do { try FileManager.default.removeItem(at: photoURL(for: post)) }
            catch { storageError = "心得已删除，照片文件暂时未能清理。" }
        }
    }

    func chooseMealCity(_ city: MealCity) {
        mutate { $0.mealCity = city }
    }

    func setMealShop(_ shop: MealShop?, food: String, city: MealCity) -> Bool {
        replaceMealShop(shop, food: food, city: city, replacing: data.mealShops?[city.rawValue]?[food])
    }

    func replaceMealShop(_ shop: MealShop?, food: String, city: MealCity, replacing original: MealShop?) -> Bool {
        guard data.mealShops?[city.rawValue]?[food] == original else { return false }
        if let shop {
            guard shop.destination != nil, Menu.options.contains(where: { $0.id == food }) else { return false }
        } else if original == nil {
            return Menu.options.contains(where: { $0.id == food })
        }
        return mutate { model in
            var directory = model.mealShops ?? [:]
            directory[city.rawValue, default: [:]][food] = shop
            if directory[city.rawValue]?.isEmpty == true { directory.removeValue(forKey: city.rawValue) }
            model.mealShops = directory.isEmpty ? nil : directory
        }
    }

    func remainingMeals(at date: Date) -> [Meal] {
        let current = Meal.current(at: date)
        return Meal.allCases.drop(while: { $0 != current }).filter { eatenMeal($0, date: date) == nil }
    }

    func trainingBeforeMeal(_ meal: Meal, on date: Date) -> WorkoutLog? {
        data.logs.first { log in
            guard let finish = log.finishedAt else { return false }
            guard Calendar.current.isDate(finish, inSameDayAs: date) else { return false }
            if let remaining = log.remainingMeals { return remaining.first == meal }
            return Meal.current(at: finish) == meal
        }
    }

    func mealChoices(_ meal: Meal, date: Date) -> [MealOption] {
        let recent = MealHistory.recency(before: date) { self.eatenMeal(meal, date: $0) }
        return Menu.ranked(meal, profile: profile, date: date,
                           afterWorkout: trainingBeforeMeal(meal, on: date) != nil, recent: recent) { item in
            guard let city = data.mealCity else { return false }
            return MealShops.match(food: item.id, city: city, personal: data.mealShops) != nil
        }
    }

    func selectedMeal(_ meal: Meal, date: Date) -> MealOption? {
        let choices = mealChoices(meal, date: date)
        let selection = data.mealSelections[mealKey(meal, date)]
        return choices.first { $0.id == selection } ?? choices.first
    }

    @discardableResult
    func chooseMeal(_ foodID: String, for meal: Meal, date: Date) -> Bool {
        guard Calendar.current.startOfDay(for: date) >= Calendar.current.startOfDay(for: .now),
              eatenMeal(meal, date: date) == nil,
              mealChoices(meal, date: date).contains(where: { $0.id == foodID }) else { return false }
        return mutate { $0.mealSelections[mealKey(meal, date)] = foodID }
    }

    func switchMeal(_ meal: Meal, date: Date) {
        let choices = mealChoices(meal, date: date)
        guard choices.count > 1 else { return }
        let current = choices.firstIndex { $0.id == selectedMeal(meal, date: date)?.id } ?? 0
        chooseMeal(choices[(current + 1) % choices.count].id, for: meal, date: date)
    }

    func eatenMeal(_ meal: Meal, date: Date) -> String? {
        data.mealDiary?[mealKey(meal, date)]
    }

    @discardableResult
    func recordMeal(_ meal: Meal, date: Date, description: String?) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard day <= Calendar.current.startOfDay(for: .now) else { return false }
        let text = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let text, text.isEmpty || text.count > 120 { return false }
        let key = mealKey(meal, date)
        return mutate { state in
            var entries = state.mealDiary ?? [:]
            entries[key] = text
            state.mealDiary = entries.isEmpty ? nil : entries
        }
    }

    func reminder(for action: TrainingReview.Action) -> String? {
        data.movementReminders?.first { $0.action == action }?.text
    }

    @discardableResult
    func saveReminder(_ text: String?, for action: TrainingReview.Action, replacing original: String?) -> Bool {
        guard !LibraryMovement.nameKey(action.name).isEmpty, LibraryMovement.units.contains(action.unit),
              reminder(for: action) == original else { return false }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !(1...MovementReminder.limit).contains(trimmed.count) { return false }
        return mutate { state in
            var entries = (state.movementReminders ?? []).filter { $0.action != action }
            if let trimmed { entries.append(MovementReminder(name: action.name, unit: action.unit, text: trimmed)) }
            state.movementReminders = entries.isEmpty ? nil : entries
        }
    }

    private func mealKey(_ meal: Meal, _ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)-\(meal.rawValue)"
    }

    @discardableResult
    private func mutate(_ update: (inout AppData) -> Void) -> Bool {
        guard canWrite else {
            storageError = "现有记录暂时无法读取，请重新打开应用后再保存。"
            return false
        }
        var next = data
        update(&next)
        do {
            try prepareDirectory(stateURL.deletingLastPathComponent())
            try JSONEncoder().encode(next).write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if let lock = trainingLock, next.workoutDraft?.id != lock.workoutID { trainingLock = nil }
            data = next
            storageError = nil
            return true
        } catch {
            storageError = "本机存储失败。请检查可用空间后重试。"
            return false
        }
    }

    private func prepareDirectory(_ url: URL) throws {
        var directory = url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }
}
