import SwiftUI

struct LibraryMovement: Codable, Identifiable {
    let name, area, gear, aliases, cue, unit: String
    var focus: String?
    var id: String { name }
    static let units = ["次", "秒", "分钟"]
    static var areas: [String] { Set(all.map(\.area)).sorted() + ["其他"] }
    static var equipment: [String] { Set(all.map(\.gear)).sorted() + ["其他"] }
    static func nameKey(_ name: String) -> String {
        recordName(name.trimmingCharacters(in: .whitespacesAndNewlines))
            .precomposedStringWithCompatibilityMapping.lowercased()
            .filter { !$0.isWhitespace }
    }
    static func recordName(_ name: String) -> String {
        switch name {
        case "俯卧 Y 提拉": return "俯卧Y提拉"
        case "提踵": return "站姿提踵"
        default: return name
        }
    }
    var startingAmount: Int { unit == "秒" ? 20 : unit == "分钟" ? 15 : 8 }
    var exercise: Exercise {
        Exercise(name: name, reps: startingAmount, timed: unit != "次", timeUnit: unit)
    }
    static let all: [Self] = {
        guard let url = Bundle.main.url(forResource: "MovementLibrary", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }()
    func matches(_ query: String) -> Bool {
        let text = Self.searchText([name, aliases, area, gear, focus ?? ""].joined(separator: " "))
        return Self.searchText(query).split(separator: " ").allSatisfy { text.contains(String($0)) }
    }

    static func ranked(_ moves: [Self], query: String) -> [Self] {
        let phrase = searchText(query)
        guard !phrase.isEmpty else { return moves }
        let key = nameKey(phrase)
        return moves.compactMap { move -> (move: Self, rank: Int)? in
            guard move.matches(phrase) else { return nil }
            let name = nameKey(move.name)
            if name == key { return (move, 0) }
            if name.hasPrefix(key) { return (move, 1) }
            if name.contains(key) { return (move, 2) }
            return (move, searchText(move.aliases).contains(phrase) ? 3 : 4)
        }.sorted { $0.rank < $1.rank }.map { $0.move }
    }

    private static func searchText(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

struct MovementPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: FitnessStore
    @State private var query = ""
    @State private var area = ""
    @State private var gear = ""
    let actionTitle: String
    let onPick: (LibraryMovement) -> Void

    private var results: [LibraryMovement] {
        let filtered = store.movements.filter { (area.isEmpty || $0.area == area) && (gear.isEmpty || $0.gear == gear) }
        return LibraryMovement.ranked(filtered, query: query)
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    filter("部位", $area, store.movements.map(\.area))
                    filter("器械", $gear, store.movements.map(\.gear))
                    NavigationLink {
                        CreateMovementView(name: query, area: area.isEmpty ? "胸部" : area,
                                           gear: gear.isEmpty ? "徒手" : gear) { saved in
                            query = saved.name
                            area = ""
                            gear = ""
                        }
                    } label: { Label("自建动作", systemImage: "plus") }
                }
                Section("找到 \(results.count) 个动作") {
                    if results.isEmpty { Text("试试别名，或调整部位和器械筛选。") }
                    ForEach(results) { move in
                        DisclosureGroup {
                            if let focus = move.focus { Text("训练重点 · \(focus)").font(.subheadline) }
                            if !move.cue.isEmpty { Text(move.cue) }
                            Text("\(move.area) · \(move.gear) · 按\(move.unit)记录").font(.footnote)
                            if let station = ImportedExercise(rawValue: move.name)?.cameraStation {
                                Text(station.supportsAutomaticCounting
                                     ? "支持器械取景辅助，自动计数待真机验证。"
                                     : "支持斜轨腿举机取景和录像回看，按次手动记录。").font(.footnote)
                            }
                            Button(actionTitle) { onPick(move); dismiss() }
                        } label: { Text(move.name) }
                    }
                }
            }
            .navigationTitle("动作库")
            .searchable(text: $query, prompt: "动作名、别名或肌群，如肩后束")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
    private func filter(_ title: String, _ value: Binding<String>, _ values: [String]) -> some View {
        Picker(title, selection: value) {
            Text("全部").tag("")
            ForEach(Set(values).sorted(), id: \.self) { Text($0).tag($0) }
        }
    }
}

private struct CreateMovementView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: FitnessStore
    @State var name: String
    @State var area: String
    @State var gear: String
    @State private var unit = "次"
    @State private var cue = ""
    @State private var message: String?
    let saved: (LibraryMovement) -> Void

    init(name: String, area: String, gear: String, saved: @escaping (LibraryMovement) -> Void) {
        _name = State(initialValue: name)
        _area = State(initialValue: area)
        _gear = State(initialValue: gear)
        self.saved = saved
    }

    var body: some View {
        Form {
            Section {
                TextField("动作名称", text: $name)
                Picker("训练部位", selection: $area) {
                    ForEach(LibraryMovement.areas, id: \.self) { Text($0) }
                }
                Picker("器械", selection: $gear) {
                    ForEach(LibraryMovement.equipment, id: \.self) { Text($0) }
                }
                Picker("每组按什么记录", selection: $unit) {
                    ForEach(LibraryMovement.units, id: \.self) { Text($0) }
                }
                TextField("自己的动作提示（选填）", text: $cue, axis: .vertical)
            } footer: { Text("保存在本机，可在排计划和记训练时重复使用。") }
            if let message { Text(message).foregroundStyle(Ink.warning) }
            Button("保存到动作库") {
                let move = LibraryMovement(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                           area: area, gear: gear, aliases: "",
                                           cue: cue.trimmingCharacters(in: .whitespacesAndNewlines), unit: unit)
                if let issue = store.addPersonalMovement(move) { message = issue; return }
                saved(move)
                dismiss()
            }
        }
        .navigationTitle("自建动作")
    }
}
