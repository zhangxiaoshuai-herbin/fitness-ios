import SwiftUI

struct LibraryMovement: Decodable, Identifiable {
    let name, area, gear, aliases, cue, unit: String
    var id: String { name }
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
        let text = [name, aliases, area, gear].joined(separator: " ").lowercased()
        return query.lowercased().split(whereSeparator: { $0.isWhitespace }).allSatisfy { text.contains(String($0)) }
    }
}

struct MovementPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var area = ""
    @State private var gear = ""
    let actionTitle: String
    let onPick: (LibraryMovement) -> Void

    private var results: [LibraryMovement] {
        LibraryMovement.all.filter { (area.isEmpty || $0.area == area) && (gear.isEmpty || $0.gear == gear) && $0.matches(query) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    filter("部位", $area, LibraryMovement.all.map(\.area))
                    filter("器械", $gear, LibraryMovement.all.map(\.gear))
                }
                Section("找到 \(results.count) 个动作") {
                    if results.isEmpty { Text("试试别名，或调整部位和器械筛选。") }
                    ForEach(results) { move in
                        DisclosureGroup {
                            Text(move.cue)
                            Text("\(move.area) · \(move.gear) · 按\(move.unit)记录").font(.footnote)
                            if ["杠铃背蹲", "杠铃卧推", "高位下拉"].contains(move.name) {
                                Text("支持器械取景辅助，自动计数待真机验证。").font(.footnote)
                            }
                            Button(actionTitle) { onPick(move); dismiss() }
                        } label: { Text(move.name) }
                    }
                }
            }
            .navigationTitle("动作库")
            .searchable(text: $query, prompt: "中文、英文或常用别名")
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
