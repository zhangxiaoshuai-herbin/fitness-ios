import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// A saved movie is immutable. Analysis may update its review while Files is open.
/// Check both its library entry and its file identity again at the actual handoff.
struct ClipFileExport: Transferable {
    private let store: FitnessStore
    private let recording: TrainingClip
    private let file: MovieFile

    private struct MovieFile: Equatable {
        let number: UInt64
        let size: UInt64

        init(_ url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let number = attributes[.systemFileNumber] as? NSNumber,
                  let size = attributes[.size] as? NSNumber, size.uint64Value > 0
            else { throw CocoaError(.fileReadCorruptFile) }
            self.number = number.uint64Value
            self.size = size.uint64Value
        }
    }

    @MainActor
    static func prepare(_ clip: TrainingClip, in store: FitnessStore) async throws -> Self {
        try Task.checkCancellation()
        let item = try Self(store: store, recording: clip, file: MovieFile(store.clipURL(clip)))
        _ = try await item.urlForCopy()
        return item
    }

    func urlForCopy() async throws -> URL {
        let url = try await checkedURL()
        // Never trim or repair a saved movie as a side effect of exporting it.
        guard try PhoneRecordingFile.completePrefix(of: url) == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try await PhoneRecordingFile.requireDecodableSilentVideo(at: url)
        return try await checkedURL()
    }

    @MainActor
    func checkedURL() throws -> URL {
        try Task.checkCancellation()
        guard let current = store.clips.first(where: { $0.id == recording.id }),
              current.date == recording.date, current.station == recording.station,
              current.source == recording.source, current.manualMovement == recording.manualMovement,
              current.workoutID == recording.workoutID else { throw CocoaError(.fileNoSuchFile) }
        let url = store.clipURL(current)
        guard try MovieFile(url) == file else { throw CocoaError(.fileReadCorruptFile) }
        return url
    }

    var filename: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "训练录像-" + formatter.string(from: recording.date)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .quickTimeMovie) { item in
            let url = try await item.urlForCopy()
            return SentTransferredFile(url, allowAccessingOriginalFile: false)
        }
    }
}

extension View {
    func clipFileExport(clip: Binding<TrainingClip?>) -> some View {
        sheet(item: clip) { recording in
            ClipExportSheet(clip: recording)
                .presentationDetents([.medium, .large])
        }
    }
}

private struct ClipExportSheet: View {
    let clip: TrainingClip
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    @State private var item: ClipFileExport?
    @State private var choosing = false
    @State private var saved = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Screen {
                VStack(alignment: .leading, spacing: 5) {
                    Text(clip.recordedExerciseName ?? clip.displayStation).font(.title3.bold())
                    Text(clip.date.formatted(date: .abbreviated, time: .standard))
                        .font(.subheadline).foregroundStyle(Ink.muted)
                }
                if saved {
                    Label("副本已存到「文件」", systemImage: "checkmark.circle")
                        .font(.headline).foregroundStyle(Ink.accent)
                        .accessibilityIdentifier("clip.export.saved")
                    Text("原片仍在本机录像里。以后删除原片，副本也会保留。")
                } else {
                    Text("将复制整段静音录像，包括选段以外的画面和入镜的旁人。请先确认有权保存这些画面。")
                        .accessibilityIdentifier("clip.export.notice")
                    Text("删除 App 内的原片不会删除副本。存到云盘或共享文件夹，其他人可能看到。")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                    if let errorMessage {
                        Text(errorMessage).font(.subheadline).foregroundStyle(Ink.warning)
                            .accessibilityIdentifier("clip.export.error")
                    }
                }
            }
            .navigationTitle("另存到「文件」")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved ? "完成" : "取消") { checking = false; dismiss() }
                        .accessibilityIdentifier("clip.export.cancel")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !saved {
                    Button(checking ? "正在检查录像…" : "选择保存位置") {
                        errorMessage = nil
                        checking = true
                    }
                    .buttonStyle(ActionButton())
                    .disabled(checking || choosing)
                    .accessibilityIdentifier("clip.export.confirm")
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Ink.background)
                }
            }
            .task(id: checking) {
                guard checking else { return }
                do {
                    let verified = try await ClipFileExport.prepare(clip, in: store)
                    guard !Task.isCancelled, checking else { return }
                    item = verified
                    choosing = true
                } catch {
                    guard !Task.isCancelled, checking else { return }
                    errorMessage = "没能确认这段静音录像可播放。请解锁设备，回到本机录像检查原片。"
                }
                checking = false
            }
            .fileExporter(isPresented: $choosing, item: item, contentTypes: [.quickTimeMovie],
                          defaultFilename: item?.filename, onCompletion: { result in
                item = nil
                switch result {
                case .success: saved = true
                case .failure: errorMessage = "副本未保存，请检查剩余空间或换个位置再试。"
                }
            }, onCancellation: { item = nil })
        }
    }
}
