import Foundation

enum GymStation: String, CaseIterable, Identifiable {
    case airSquat = "徒手深蹲", rack = "深蹲架", bench = "卧推凳", cable = "高位下拉", legPress = "斜轨腿举机", pushup = "俯卧撑"
    var id: Self { self }
    var supportsAutomaticCounting: Bool {
        switch self {
        case .airSquat, .rack, .bench, .cable, .legPress, .pushup: true
        }
    }

    // Keep the independently checked per-frame decoder for the reclined view.
    var usesBatchedFrames: Bool { self != .legPress }
    var guide: String {
        switch self {
        case .airSquat: "从侧面拍，站直后再下蹲。让头、肩、髋、膝和双脚全程留在四角虚线内。"
        case .rack: "三脚架放在深蹲架侧面，将立柱和底座对准虚线，确认头、髋、脚都在画面内。"
        case .bench: "从卧推凳任一侧拍，让凳面和支架贴合虚线。试推一次，确认握杠的手、肘和肩从下放到伸直都在画面里。"
        case .cable: "配重塔在左或右都可以。侧拍时让顶梁、立柱和坐垫贴合虚线。先试拉一次，确认靠镜头一侧的肩、肘、手腕全程可见，拉杆到最高点也在画面内。"
        case .legPress: "从正侧面拍，靠背在左或右都可以。将底架、固定斜轨和靠背边缘对齐虚线，试做一次确认同侧髋、膝、脚踝与踏板全程可见。"
        case .pushup: "用低机位从侧面拍。把训练垫的边缘对齐虚线，确认头、双手和双脚完整入画，同侧肩、肘、手腕在下放和撑起时都可见。"
        }
    }
    var equipmentName: String {
        switch self {
        case .pushup: return "训练垫"
        case .cable: return "高位下拉机"
        default: return rawValue
        }
    }

    // Segment numbers follow the same order as the on-screen outline.
    // Short trim may disappear, but the fixed reference rails must be visible.
    var requiredEdges: [(index: Int, name: String)] {
        switch self {
        case .airSquat: return []
        case .rack: return [(0,"左立柱"), (1,"上横梁"), (2,"右立柱")]
        case .bench: return [(0,"凳面上沿"), (4,"左侧支脚"), (5,"右侧支脚"), (6,"杠铃架立柱")]
        case .cable: return [(0,"配重塔立柱"), (1,"顶梁"), (5,"坐垫上沿")]
        case .legPress: return [(0,"底架"), (1,"固定斜轨"), (2,"靠背边缘")]
        case .pushup: return [(1,"训练垫远边"), (3,"训练垫近边")]
        }
    }

    // Keep the same station ID in workout records. Only asymmetric
    // equipment needs a second view. Never flip the recording itself.
    var viewDirections: [Bool] {
        switch self {
        case .bench, .cable, .legPress: [false, true]
        case .airSquat, .rack, .pushup: [false]
        }
    }

    func lines(mirrored: Bool) -> [[CGPoint]] {
        guard mirrored, viewDirections.contains(true) else { return outline }
        return outline.map { line in line.map { CGPoint(x: 1 - $0.x, y: $0.y) } }
    }

    var outline: [[CGPoint]] {
        func line(_ points: [(Double, Double)]) -> [CGPoint] { points.map { CGPoint(x: $0.0, y: $0.1) } }
        switch self {
        case .airSquat: return [] // Free framing, no equipment edge to match.
        case .rack: return [line([(0.22,0.83),(0.22,0.21),(0.76,0.21),(0.76,0.83)]), line([(0.12,0.83),(0.85,0.83)])]
        case .bench: return [line([(0.19,0.64),(0.72,0.64),(0.72,0.68),(0.19,0.68),(0.19,0.64)]), line([(0.24,0.68),(0.22,0.79)]), line([(0.66,0.68),(0.70,0.79)]), line([(0.73,0.8),(0.73,0.35),(0.67,0.35)])]
        case .cable: return [line([(0.70,0.83),(0.70,0.19),(0.32,0.19),(0.32,0.28)]), line([(0.61,0.79),(0.61,0.31),(0.69,0.31)]), line([(0.28,0.68),(0.48,0.68),(0.48,0.82)]), line([(0.2,0.83),(0.8,0.83)])]
        case .legPress: return [line([(0.13,0.78),(0.87,0.78)]), line([(0.33,0.76),(0.78,0.49)]),
                                 line([(0.18,0.63),(0.31,0.741)])]
        case .pushup: return [line([(0.11,0.82),(0.20,0.73),(0.80,0.73),(0.89,0.82),(0.11,0.82)])]
        }
    }
}
