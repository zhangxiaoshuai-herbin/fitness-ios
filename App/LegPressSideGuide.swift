import SwiftUI

/// Only the person filming can verify the viewpoint for the whole set.
/// No pose request runs while this guide is on screen.
struct LegPressSideGuide: View {
    let url: URL
    let proceed: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("对照一下，你是从侧面拍的吗？")
                .font(.title3.bold())
            sketch
                .aspectRatio(320.0 / 170.0, contentMode: .fit)
                .background(Ink.surface, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityElement()
                .accessibilityLabel("斜轨腿举机侧视图，训练者靠在左侧，双脚踩在右上方的踏板上")
            Text("靠背在左，斜轨朝右上方。从头到尾都能看清同一侧的肩、髋、膝、脚踝和踏板。")
                .font(.subheadline).lineSpacing(3)
            NavigationLink {
                ClipPlayer(url: url)
            } label: {
                Label("回看这组录像", systemImage: "play.circle").frame(minHeight: 44)
            }.accessibilityIdentifier("legPress.play")
            Button("是正侧面，继续选人", action: proceed)
                .buttonStyle(ActionButton())
                .accessibilityIdentifier("legPress.confirmSide")
            Text("斜着拍、单腿练，或有人挡住了腿？这组建议回看后手动记次数。")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
    }

    private var sketch: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 320, y: size.height / 170)
            func stroke(_ points: [(CGFloat, CGFloat)], _ color: Color, _ width: CGFloat,
                        dash: [CGFloat] = []) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
            }
            func ring(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, color: Color) {
                let circle = Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                    width: radius * 2, height: radius * 2))
                context.fill(circle, with: .color(Ink.surface))
                context.stroke(circle, with: .color(color), lineWidth: 2.5)
            }
            // Trace the fixed frame separately from the moving footplate.
            stroke([(23, 146), (294, 146)], Ink.muted, 2, dash: [7, 5])
            stroke([(146, 144), (283, 29)], Ink.muted, 2, dash: [7, 5])
            stroke([(88, 144), (88, 115), (123, 128), (131, 145)], Ink.border, 5)
            stroke([(40, 81), (112, 134), (140, 127)], Ink.muted, 7)
            stroke([(43, 69), (112, 120)], Ink.text, 10)
            ring(39, 54, radius: 12, color: Ink.text)
            stroke([(66, 84), (77, 110), (106, 117)], Ink.text, 5)
            stroke([(112, 120), (158, 63), (224, 36)], Ink.accent, 6)
            stroke([(233, 42), (217, 22)], Ink.text, 6)
            stroke([(222, 15), (255, 55)], Ink.accent, 5)
            stroke([(247, 46), (233, 70)], Ink.muted, 4)
            ring(112, 120, radius: 5.5, color: Ink.accent)
            ring(158, 63, radius: 5.5, color: Ink.accent)
            ring(224, 36, radius: 5.5, color: Ink.accent)
            stroke([(248, 20), (265, 7), (258, 8)], Ink.accent, 1.8)
            stroke([(265, 7), (263, 14)], Ink.accent, 1.8)
        }
    }
}
