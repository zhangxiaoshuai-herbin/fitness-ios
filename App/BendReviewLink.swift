import AVFoundation
import SwiftUI

struct BendReviewLink: View {
    let station: GymStation
    let review: MotionReview
    let url: URL

    private var joint: String { station == .rack || station == .legPress ? "膝" : "肘" }
    private var cue: String {
        switch station {
        case .rack: "回放下蹲时，看髋部降到哪里，脚的位置有没有移动。"
        case .bench: "回放杠铃下放的过程，看看杠铃在哪个位置开始推起。"
        case .cable: "回放拉杆接近身体的时刻，看看拉杆停在哪里、上身有没有摆动。"
        case .pushup: "回放下放到撑起的过程，看看胸部与地面的距离。"
        case .legPress: "回放踏板靠近身体的过程，看看踏板在哪里改变方向。"
        }
    }

    var body: some View {
        let highlights = review.bendHighlights
        NavigationLink {
            Screen {
                if highlights.count == 2 {
                    let earlier = highlights[0], later = highlights[1]
                    let difference = later.frame.angle - earlier.frame.angle
                    Text("第 \(later.index + 1) 次定格的\(joint)夹角比第 \(earlier.index + 1) 次\(difference > 0 ? "大" : "小")约 \(Int(abs(difference).rounded()))°。")
                        .font(.title3.bold())
                }
                Text(cue)
                Text("连线标出你在这次弯曲时的三个关节。角度是当前机位下的二维估计。")
                    .font(.footnote).foregroundStyle(Ink.muted)
                ForEach(highlights) { rep in
                    Panel {
                        Text("第 \(rep.index + 1) 次 · \(joint)夹角约 \(Int(rep.frame.angle.rounded()))°").font(.headline)
                        BendStill(url: url, frame: rep.frame)
                        Text("片内 \(rep.frame.time.formatted(.number.precision(.fractionLength(2)))) 秒")
                            .font(.caption).foregroundStyle(Ink.muted)
                        NavigationLink("回放第 \(rep.index + 1) 次") {
                            ClipPlayer(url: url, startTime: review.playbackStart(for: rep.index))
                        }
                    }
                }
            }.navigationTitle("动作定格")
        } label: {
            Label(highlights.count == 2 ? "对照两次动作定格" : "查看第 \((highlights.first?.index ?? 0) + 1) 次动作定格",
                  systemImage: "viewfinder")
        }
    }
}

private struct BendStill: View {
    let url: URL
    let frame: BendFrame
    @State private var image: CGImage?
    @State private var unavailable = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .overlay {
                        Canvas { context, size in
                            let points = frame.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                            guard points.count == 3 else { return }
                            var line = Path()
                            line.addLines(points)
                            context.stroke(line, with: .color(.black), lineWidth: 6)
                            context.stroke(line, with: .color(.yellow), lineWidth: 3)
                            for point in points {
                                let dot = Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
                                context.fill(dot, with: .color(.yellow))
                                context.stroke(dot, with: .color(.black), lineWidth: 1.5)
                            }
                        }
                    }
                    .accessibilityLabel("所选训练者的关节连线定格")
            } else if unavailable {
                Text("这张定格暂时无法读取，可以回放这一遍动作。").font(.footnote)
            } else {
                ProgressView("读取定格")
            }
        }.task(id: frame.time) {
            image = nil
            unavailable = false
            let still = try? await frame.still(from: url)
            guard !Task.isCancelled else { return }
            image = still
            unavailable = still == nil
        }
    }
}
