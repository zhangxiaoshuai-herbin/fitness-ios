import SwiftUI
import ImageIO

/// The same credited WebP originals ship with the web app and the native bundle.
/// ImageIO reads bundled data only. No network or photo permission is needed.
struct DiaryPhoto: View {
    let name: String

    static func image(named name: String, bundle: Bundle = .main) -> UIImage? {
        guard let file = bundle.url(forResource: name, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return UIImage(cgImage: image)
    }

    private static let pictures: [String: UIImage] = {
        // Limit this cache to the five small, bundled diary photographs.
        let names = ["hero-life", "note-gym", "note-food", "note-log", "note-track"]
        return names.reduce(into: [:]) { result, key in result[key] = image(named: key) }
    }()

    var body: some View {
        GeometryReader { size in
            if let photo = Self.pictures[name] {
                Image(uiImage: photo)
                    .resizable().scaledToFill()
                    .frame(width: size.size.width, height: size.size.height)
                    .clipped()
            } else {
                Ink.surface
            }
        }
        // A fill-cropped portrait can extend above the visible frame and
        // swallow taps on adjacent controls. Photos never own the gesture.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct DiaryButton: ButtonStyle {
    var color: Color = Ink.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(minHeight: 46)
            .foregroundStyle(Ink.background)
            .background(color, in: Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct DiaryHero<Content: View>: View {
    var picture = "hero-life"
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9, content: content)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 210, alignment: .bottomLeading)
            .padding(19)
            .background {
                DiaryPhoto(name: picture)
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.38), .black.opacity(0.86)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.30), .clear], startPoint: .leading, endPoint: .trailing)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    }
}
