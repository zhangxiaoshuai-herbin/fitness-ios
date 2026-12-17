import AVFoundation
import Foundation

enum StationInvitation {
    static let host = "fitness-calendar-training.zhw445611.chatgpt.site"
    static let setupURL = URL(string: "https://\(host)/#station")!
    static func parse(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", parts.host?.lowercased() == host,
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path == "/" || parts.path.isEmpty, parts.query == nil,
              let fragment = parts.percentEncodedFragment else { return nil }
        let fields = fragment.split(separator: "/", omittingEmptySubsequences: false)
        guard (3...4).contains(fields.count), fields[0] == "pair",
              let station = UUID(uuidString: String(fields[1])),
              let ticket = UUID(uuidString: String(fields[2])) else { return nil }
        let base = "https://\(host)/#pair/\(station.uuidString.lowercased())/\(ticket.uuidString.lowercased())"
        if fields.count == 3 { return URL(string: base) }
        guard ImportedExercise.allCases.contains(where: { $0.presetKey == String(fields[3]) }) else { return nil }
        return URL(string: base + "/" + fields[3])
    }

    static func exercise(in invitation: URL) -> ImportedExercise? {
        guard let fields = invitation.fragment?.split(separator: "/"), fields.count == 4 else { return nil }
        return ImportedExercise.allCases.first { $0.presetKey == String(fields[3]) }
    }
}

enum ImportedExercise: String, CaseIterable, Identifiable {
    case other = "仅保存录像", airSquat = "徒手深蹲", squat = "杠铃背蹲", bench = "杠铃卧推", pulldown = "高位下拉", legPress = "腿举", pushup = "俯卧撑"
    var id: Self { self }
    var presetKey: String? {
        switch self {
        case .other: nil
        case .airSquat: "airsquat"
        case .squat: "squat"
        case .bench: "bench"
        case .pulldown: "pulldown"
        case .legPress: "legpress"
        case .pushup: "pushup"
        }
    }
    func captureURL(_ invitation: URL) -> URL {
        guard StationInvitation.exercise(in: invitation) == nil, let preset = presetKey else { return invitation }
        var parts = URLComponents(url: invitation, resolvingAgainstBaseURL: false)
        let fragment = parts?.fragment ?? ""
        parts?.fragment = fragment + "/" + preset
        return parts?.url ?? invitation
    }
    var station: String { cameraStation?.rawValue ?? "训练录像" }

    var cameraStation: GymStation? {
        switch self {
        case .other: nil
        case .airSquat: .airSquat
        case .squat: .rack
        case .bench: .bench
        case .pulldown: .cable
        case .legPress: .legPress
        case .pushup: .pushup
        }
    }
}

extension TrainingClip {
    var recordedExerciseName: String? {
        ImportedExercise.allCases.first { $0.cameraStation?.rawValue == station }?.rawValue
    }
}

enum ExternalRecording {
    enum Failure: LocalizedError {
        case invalid, unsupported, exportFailed
        var errorDescription: String? {
            switch self {
            case .invalid: "文件没有可读取的视频画面，请重新选择原始录像。"
            case .unsupported: "iPhone 无法读取此视频编码，请从设备导出 H.264 或 HEVC 的 MP4/MOV 文件。"
            case .exportFailed: "未能保存录像，请检查本机空间后重试。"
            }
        }
    }

    // Rebuild from the video track alone, preserving rotation and removing sound and source metadata.
    static func silentMovie(from url: URL) async throws -> URL {
        guard url.isFileURL else { throw Failure.invalid }
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first,
              try await asset.load(.isPlayable) else { throw Failure.unsupported }
        let range = try await video.load(.timeRange)
        guard range.duration.seconds.isFinite, range.duration.seconds > 0 else { throw Failure.invalid }
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video,
                  preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.exportFailed }
        try track.insertTimeRange(range, of: video, at: .zero)
        track.preferredTransform = try await video.load(.preferredTransform)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough),
              exporter.supportedFileTypes.contains(.mov) else { throw Failure.unsupported }
        let destination = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        exporter.outputFileType = .mov
        exporter.outputURL = destination
        exporter.metadata = []
        await exporter.export()
        guard exporter.status == .completed, !Task.isCancelled else {
            try? FileManager.default.removeItem(at: destination)
            if Task.isCancelled { throw CancellationError() }
            throw Failure.exportFailed
        }
        return destination
    }
}
