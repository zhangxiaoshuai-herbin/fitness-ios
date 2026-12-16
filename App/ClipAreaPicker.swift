import SwiftUI

/// The gesture lives on the fitted image. No numbered person buttons are
/// present while marking, so a search tap cannot also confirm a subject.
struct ClipAreaPicker: View {
    let frame: PoseFrame
    @Binding var area: ClipSearchArea?
    let busy: Bool

    var body: some View {
        Image(decorative: frame.image, scale: 1)
            .resizable().aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        if let area {
                            let box = area.overlay(in: size)
                            let aperture = RoundedRectangle(cornerRadius: 9)
                            Path { path in
                                path.addRect(CGRect(origin: .zero, size: size))
                                path.addPath(aperture.path(in: box))
                            }.fill(.black.opacity(0.48), style: FillStyle(eoFill: true))
                            aperture.strokeBorder(Ink.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 4]))
                                .frame(width: box.width, height: box.height)
                                .position(x: box.midX, y: box.midY)
                            Circle().fill(Ink.accent).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1))
                                .position(x: area.center.x * size.width, y: (1 - area.center.y) * size.height)
                        }
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { point in
                                guard !busy else { return }
                                area = ClipSearchArea(tap: point, size: size)
                            }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("点一下画面中自己的上半身")
            .accessibilityValue(area == nil ? "未标记" : "已标记查找范围")
            .accessibilityIdentifier("clip.markImage")
            .accessibilityActions {
                ForEach(0..<9, id: \.self) { index in
                    let labels = ["左上", "中上", "右上", "左侧", "中央", "右侧", "左下", "中下", "右下"]
                    Button(labels[index]) {
                        guard !busy else { return }
                        let x = CGFloat(index % 3) + 0.5, y = CGFloat(index / 3) + 0.5
                        area = ClipSearchArea(tap: CGPoint(x: x, y: y), size: CGSize(width: 3, height: 3))
                    }
                }
            }
    }
}
