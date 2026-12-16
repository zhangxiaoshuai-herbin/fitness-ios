import AVFoundation
import Foundation

enum PhoneRecordingFile {
    static func requireSilentVideo(at url: URL) async throws {
        _ = try await verifiedVideoTrack(in: AVURLAsset(url: url))
    }

    private static func verifiedVideoTrack(in asset: AVURLAsset) async throws -> AVAssetTrack {
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              try await asset.loadTracks(withMediaType: .audio).isEmpty,
              try await asset.load(.isPlayable) else { throw CocoaError(.fileReadCorruptFile) }
        return track
    }

    // Only shorten a fragmented movie when an explicit box length runs past EOF.
    // A normal unfragmented movie may carry its only sample table at the end.
    static func completePrefix(of url: URL) throws -> UInt64? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        var position: UInt64 = 0
        var hasMovieHeader = false, waitingForMedia = false
        var lastFragmentEnd: UInt64?
        while position < size {
            try file.seek(toOffset: position)
            let data = try file.read(upToCount: 16) ?? Data()
            guard data.count >= 8 else { return lastFragmentEnd }
            func integer(_ bytes: Data.SubSequence) -> UInt64 {
                bytes.reduce(0) { ($0 << 8) | UInt64($1) }
            }
            var length = integer(data.prefix(4))
            let kind = String(decoding: data[4..<8], as: UTF8.self)
            if length == 0 { return nil }
            if length == 1 {
                guard data.count >= 16 else { return lastFragmentEnd }
                length = integer(data[8..<16])
                guard length >= 16 else { return nil }
            }
            guard length >= 8 else { return nil }
            guard length <= size - position else { return lastFragmentEnd }
            position += length
            if kind == "moov" { hasMovieHeader = true }
            if kind == "moof" { waitingForMedia = true }
            if kind == "mdat" && waitingForMedia && hasMovieHeader {
                lastFragmentEnd = position
                waitingForMedia = false
            }
        }
        return waitingForMedia ? lastFragmentEnd : nil
    }

    static func readableCopyIfNeeded(of url: URL) async throws -> URL? {
        let prefix = try completePrefix(of: url)
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        do {
            if let prefix {
                try FileManager.default.copyItem(at: url, to: temporary)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: temporary.path)
                let file = try FileHandle(forWritingTo: temporary)
                defer { try? file.close() }
                try file.truncate(atOffset: prefix)
            }
            let asset = AVURLAsset(url: prefix == nil ? url : temporary)
            let track = try await verifiedVideoTrack(in: asset)
            let range = try await track.load(.timeRange)
            let duration = range.duration.seconds
            guard duration.isFinite && duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
            // A readable sample table alone does not guarantee decodable video data.
            let generator = AVAssetImageGenerator(asset: asset)
            generator.maximumSize = CGSize(width: 64, height: 64)
            let nearEnd = range.start + CMTime(seconds: max(0, duration - 0.1), preferredTimescale: 600)
            _ = try await generator.image(at: nearEnd)
            return prefix == nil ? nil : temporary
        } catch {
            if prefix != nil { try? FileManager.default.removeItem(at: temporary) }
            throw error
        }
    }
}
