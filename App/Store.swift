import Foundation
import SwiftUI

struct AppData: Codable {
    var didDismissOnboarding = false
    var profile: Athlete?
    var plan = Plan()
    var logs: [WorkoutLog] = []
    var posts: [Post] = []
    var mealSelections: [String: String] = [:]
}

@MainActor
final class FitnessStore: ObservableObject {
    @Published private(set) var data = AppData()
    @Published var storageError: String?
    private let stateURL: URL
    private var canWrite = true

    init() {
        stateURL = URL.applicationSupportDirectory.appending(path: "PrivateFitness/training-state.json")
        do {
            if FileManager.default.fileExists(atPath: stateURL.path) {
                data = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: stateURL))
            }
        } catch {
            canWrite = false
            storageError = "未能读取现有记录。原文件已保留，请尝试重新打开应用。"
        }
    }

    var profile: Athlete { data.profile ?? Athlete() }
    var plan: Plan { data.plan }

    func completeOnboarding(profile: Athlete, plan: Plan) {
        mutate { model in
            model.didDismissOnboarding = true
            model.profile = profile
            model.plan = plan
        }
    }

    func skipOnboarding() { mutate { $0.didDismissOnboarding = true } }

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
    func savePlan(_ plan: Plan) -> Bool { mutate { $0.plan = plan } }

    @discardableResult
    func record(_ log: WorkoutLog) -> Bool {
        mutate {
            guard !$0.logs.contains(where: { $0.id == log.id }) else { return }
            $0.logs.insert(log, at: 0)
            if log.withinPlan { $0.plan.advance(on: log.date) }
        }
    }

    func removeWorkout(_ id: UUID) {
        mutate { model in
            model.logs.removeAll { $0.id == id }
            for index in model.posts.indices where model.posts[index].workout?.id == id {
                model.posts[index].workout = nil
            }
        }
    }

    func addPost(text: String, workout: WorkoutLog? = nil) -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= 600 else { return false }
        return mutate { $0.posts.insert(Post(date: .now, text: body, workout: workout), at: 0) }
    }

    func removePost(_ id: UUID) { mutate { $0.posts.removeAll { $0.id == id } } }

    func selectedMeal(_ meal: Meal, date: Date) -> MealOption? {
        let choices = Menu.ranked(meal, profile: profile, date: date)
        let selection = data.mealSelections[mealKey(meal, date)]
        return choices.first { $0.id == selection } ?? choices.first
    }

    func switchMeal(_ meal: Meal, date: Date) {
        let choices = Menu.ranked(meal, profile: profile, date: date)
        guard choices.count > 1 else { return }
        let current = choices.firstIndex { $0.id == selectedMeal(meal, date: date)?.id } ?? 0
        mutate { $0.mealSelections[mealKey(meal, date)] = choices[(current + 1) % choices.count].id }
    }

    func latestPlanCompletion(on date: Date) -> WorkoutLog? {
        data.logs.first { $0.withinPlan && Calendar.current.isDate($0.date, inSameDayAs: date) }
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
            var directory = stateURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try directory.setResourceValues(resourceValues)
            try JSONEncoder().encode(next).write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            data = next
            storageError = nil
            return true
        } catch {
            storageError = "本机存储失败。请检查可用空间后重试。"
            return false
        }
    }
}
