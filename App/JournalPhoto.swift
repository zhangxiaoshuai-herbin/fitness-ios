import CoreTransferable
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct JournalPhoto: Transferable {
    let jpeg: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1440
            ]
            guard let source = CGImageSourceCreateWithURL(file.file as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw CocoaError(.fileReadCorruptFile) }
            let buffer = NSMutableData()
            guard let output = CGImageDestinationCreateWithData(buffer as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            // Encode pixels only so the published copy does not carry GPS or original file metadata.
            CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.83] as CFDictionary)
            guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
            return JournalPhoto(jpeg: buffer as Data)
        }
    }
}

struct SavedJournalPhoto: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("训练日常照片")
            } else if failed { Text("照片暂时无法读取").foregroundStyle(Ink.muted) }
            else { ProgressView() }
        }.task(id: url) {
            let bytes = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            guard !Task.isCancelled else { return }
            image = bytes.flatMap { UIImage(data: $0) }
            failed = image == nil
        }
    }
}

struct JournalShare: UIViewControllerRepresentable {
    let post: Post
    let photo: URL?
    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = []
        let text = [post.text, post.workout.map { $0.name + " · " + $0.summary } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        if !text.isEmpty { items.append(text) }
        if let photo { items.append(photo) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
