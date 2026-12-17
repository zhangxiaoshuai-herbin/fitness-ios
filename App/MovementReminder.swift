import SwiftUI

struct MovementReminder: Codable, Equatable {
    static let limit = 120
    let name: String
    let unit: String
    let text: String
    var action: TrainingReview.Action { TrainingReview.Action(name, unit) }
}

extension GymStation {
    var reminderIdea: String {
        switch self {
        case .rack, .airSquat: "下次还从侧面拍，回看最后一遍脚的位置有没有变。"
        case .bench: "下次把机位放在凳子侧面，看第一遍和最后一遍杠铃落在哪儿。"
        case .pushup: "下次把脚也拍进去，看看前后两次撑起的节奏。"
        case .cable: "下次让拉杆和髋部都入镜，回看拉到胸前时上身有没有摆动。"
        case .legPress: "下次从正侧面拍，让靠背和踏板都入镜，再看两次换向的位置。"
        }
    }
}

/// Reading or editing a cue does not attach it to a set, video, or shared post.
struct MovementReminderButton: View {
    enum Placement { case report, workout, replay }
    let action: TrainingReview.Action
    let placement: Placement
    var idea: String? = nil
    @EnvironmentObject private var store: FitnessStore
    @State private var editing = false

    var body: some View {
        let value = store.reminder(for: action)
        if placement != .workout || value != nil {
            Button { editing = true } label: {
                if placement == .replay {
                    Label("下次提醒", systemImage: value == nil ? "bookmark" : "bookmark.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline)
                } else if let value {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "bookmark.fill").foregroundStyle(Ink.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(placement == .report ? "下次练这个动作" : "练前看一眼")
                                .font(.caption.bold()).foregroundStyle(Ink.accent)
                            Text(value).font(.subheadline).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true).foregroundStyle(Ink.text)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "pencil").font(.footnote).foregroundStyle(Ink.muted)
                    }
                    .padding(12)
                    .background(Ink.accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                } else {
                    Label("下次提醒", systemImage: "bookmark")
                        .font(.subheadline).frame(minHeight: 44).foregroundStyle(Ink.muted)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(placement == .workout ? "reminder.workout" : "reminder.open")
            .accessibilityHint("下次练\(action.name)时在记组前显示，只保存在本机")
            .sheet(isPresented: $editing) {
                NavigationStack {
                    MovementReminderEditor(action: action, original: value, idea: idea)
                }
            }
        }
    }
}

private struct MovementReminderEditor: View {
    let action: TrainingReview.Action
    let idea: String?
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var original: String?
    @State private var text: String
    @State private var confirmingRemoval = false
    @State private var error: String?
    @FocusState private var focused: Bool

    init(action: TrainingReview.Action, original: String?, idea: String?) {
        self.action = action
        self.idea = idea
        _original = State(initialValue: original)
        _text = State(initialValue: original ?? "")
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var edited: Bool { trimmed != (original ?? "") }

    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 8) {
                Text(action.name).font(.title2.bold())
                Text("以后练到这个动作时，记组前会看到这句话。只留在本机，不随手记分享。")
                    .font(.subheadline).foregroundStyle(Ink.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                TextField("给下次的自己留句话", text: $text, axis: .vertical)
                    .lineLimit(3...7).focused($focused)
                    .accessibilityIdentifier("reminder.text")
                    .padding(14).background(Ink.surface, in: RoundedRectangle(cornerRadius: 15))
                Text("\(trimmed.count) / \(MovementReminder.limit)")
                    .font(.caption.monospacedDigit()).frame(maxWidth: .infinity, alignment: .trailing)
                    .foregroundStyle(trimmed.count > MovementReminder.limit ? Ink.warning : Ink.muted)
                if let error { Text(error).font(.footnote).foregroundStyle(Ink.warning) }
            }
            if let idea, trimmed.isEmpty {
                Button {
                    text = idea
                    focused = false
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Label("填入这句", systemImage: "plus").font(.subheadline.bold()).foregroundStyle(Ink.accent)
                        Text(idea).font(.subheadline).foregroundStyle(Ink.text).multilineTextAlignment(.leading)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("reminder.idea")
            }
            if original != nil {
                Button("移除提醒", role: .destructive) { confirmingRemoval = true }
                    .accessibilityIdentifier("reminder.remove")
            }
        }
        .navigationTitle("下次提醒").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save(trimmed) }
                    .disabled(!edited || trimmed.isEmpty || trimmed.count > MovementReminder.limit)
                    .accessibilityIdentifier("reminder.save")
            }
        }
        .interactiveDismissDisabled(edited)
        .confirmationDialog("以后练\(action.name)时将不再显示这句话。", isPresented: $confirmingRemoval,
                            titleVisibility: .visible) {
            Button("确认移除", role: .destructive) { save(nil) }
        }
    }

    private func save(_ value: String?) {
        focused = false
        if store.saveReminder(value, for: action, replacing: original) {
            dismiss()
        } else {
            error = store.storageError ?? "提醒刚刚变了。请取消后重新打开，再核对一下。"
        }
    }
}
