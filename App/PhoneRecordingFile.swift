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

    // Never trim an ordinary movie. For fragmented movies keep only complete
    // fragments when a box or the final sample table provably runs past EOF.
    static func completePrefix(of url: URL) throws -> UInt64? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        var position: UInt64 = 0
        var hasMovieHeader = false
        var fragmentStart: UInt64?, lastFragmentEnd: UInt64?
        while position < size {
            try file.seek(toOffset: position)
            let data = try file.read(upToCount: 16) ?? Data()
            guard data.count >= 8 else { return lastFragmentEnd }
            func integer(_ bytes: Data.SubSequence) -> UInt64 {
                bytes.reduce(0) { ($0 << 8) | UInt64($1) }
            }
            var length = integer(data.prefix(4))
            let kind = String(decoding: data[4..<8], as: UTF8.self)
            let headerSize: UInt64 = length == 1 ? 16 : 8
            if length == 0 {
                guard kind == "mdat" else { return nil }
                length = size - position
            }
            if length == 1 {
                guard data.count >= 16 else { return lastFragmentEnd }
                length = integer(data[8..<16])
                guard length >= 16 else { return nil }
            }
            guard length >= 8 else { return nil }
            guard length <= size - position else { return lastFragmentEnd }
            if kind == "moov" { hasMovieHeader = true }
            if kind == "moof" { fragmentStart = position }
            if kind == "mdat", let start = fragmentStart, hasMovieHeader {
                // A recording can end with an open-ended mdat (size 0) or a
                // length patched to bytes on disk even though samples are missing.
                if position + length == size, lastFragmentEnd != nil,
                   try missingMedia(file, fragment: start, media: position, header: headerSize, end: size) {
                    return lastFragmentEnd
                }
                lastFragmentEnd = position + length
                fragmentStart = nil
            }
            position += length
        }
        return fragmentStart != nil ? lastFragmentEnd : nil
    }

    // Only interpret a bounded, single-track moof immediately followed by
    // its mdat, with an explicit size for every sample. Unknown layouts stay
    // intact for AVFoundation. A failed decode alone never authorizes a cut.
    private static func missingMedia(_ file: FileHandle, fragment: UInt64, media: UInt64,
                                     header: UInt64, end: UInt64) throws -> Bool {
        let length = media - fragment
        guard (8...65_536).contains(length) else { return false }
        try file.seek(toOffset: fragment)
        guard let bytes = try file.read(upToCount: Int(length)), bytes.count == Int(length) else { return false }
        func word(_ i: Int) -> Int {
            bytes[i..<i+4].reduce(0) { ($0 << 8) | Int($1) }
        }
        func child(_ name: String, in range: Range<Int>) -> Range<Int>? {
            var match: Range<Int>?
            var i = range.lowerBound
            while i < range.upperBound {
                guard i + 8 <= range.upperBound else { return nil }
                let size = word(i)
                guard size >= 8, size <= range.upperBound - i else { return nil }
                if bytes[i+4..<i+8].elementsEqual(name.utf8) {
                    guard match == nil else { return nil }
                    match = i+8..<i+size
                }
                i += size
            }
            return match
        }
        guard word(0) == bytes.count,
              let track = child("traf", in: 8..<bytes.count),
              let base = child("tfhd", in: track), base.count >= 8,
              let run = child("trun", in: track), run.count >= 12 else { return false }
        let baseFlags = word(base.lowerBound)
        // Version 0, moof-relative offsets, no absolute base or unknown fields.
        guard baseFlags & ~0x02003a == 0, baseFlags & 0x020000 != 0,
              base.count == 8 + 4 * (baseFlags & 0x3a).nonzeroBitCount else { return false }
        let i = run.lowerBound, flags = word(i) & 0x00ff_ffff
        guard word(i) >> 24 <= 1, flags & 0x201 == 0x201, flags & ~0xf05 == 0,
              word(i + 8) == bytes.count + Int(header) else { return false }
        let samples = word(i + 4)
        let fields = 4 * (flags & 0xf00).nonzeroBitCount
        let first = i + 12 + (flags & 0x004 == 0 ? 0 : 4)
        guard samples > 0, samples * fields == run.upperBound - first else { return false }
        let sizeField = first + (flags & 0x100 == 0 ? 0 : 4)
        var available = end - media - header
        for index in 0..<samples {
            let size = UInt64(word(sizeField + index * fields))
            guard size <= available else { return true }
            available -= size
        }
        return false
    }

    static func requireDecodableSilentVideo(at url: URL) async throws {
        try await requireDecodableSilentVideo(in: AVURLAsset(url: url))
    }

    static func requireDecodableSilentVideo(in asset: AVURLAsset) async throws {
        let track = try await verifiedVideoTrack(in: asset)
        let range = try await track.load(.timeRange)
        let duration = range.duration.seconds
        guard duration.isFinite && duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        // A readable sample table alone does not guarantee decodable video data.
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 64, height: 64)
        let nearEnd = range.start + CMTime(seconds: max(0, duration - 0.1), preferredTimescale: 600)
        _ = try await generator.image(at: nearEnd)
    }

    static func readableCopyIfNeeded(of url: URL, preview: ClipPreviewReader? = nil) async throws -> URL? {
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
            // Repaired movies change file identity during replacement. Never
            // hand the temporary URL or the truncated original to the picker.
            if prefix == nil, let preview {
                try await preview.verifyOriginal(at: url)
            } else {
                try await requireDecodableSilentVideo(at: prefix == nil ? url : temporary)
            }
            return prefix == nil ? nil : temporary
        } catch {
            if prefix != nil { try? FileManager.default.removeItem(at: temporary) }
            throw error
        }
    }
}
