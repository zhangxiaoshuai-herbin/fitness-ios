import Foundation

struct OutlineFit {
    let matched: Int
    let total: Int
    let coverage: Double
    var accepted: Bool { matched >= max(3, (total*2 + 2)/3) && coverage >= 0.64 }

    // A better fit at an offset is a hint, never a capture approval. Only
    // the original unshifted guide can satisfy the alignment gate.
    func adjustment(lines: [[CGPoint]], luma: UnsafeBufferPointer<UInt8>,
                    width: Int, height: Int, stride: Int) -> String? {
        guard !accepted, !lines.isEmpty, width >= 48, height >= 48 else { return nil }
        let shifts: [(Double, Double, Double, String)] = [
            (-1, 0, 0, "镜头向左转一点"), (1, 0, 0, "镜头向右转一点"),
            (0, -1, 0, "升高三脚架，保持手机竖直"), (0, 1, 0, "降低三脚架，保持手机竖直"),
            (0, 0, -2, "把三脚架往前移一点"), (0, 0, 2, "把三脚架往后移一点")
        ]
        var best = coverage, runnerUp = coverage
        var hint: String?
        for (x, y, zoom, text) in shifts {
            var score = 0.0
            for amount in [0.04, 0.08, 0.12] {
                let moved: [[CGPoint]] = lines.map { line in
                    line.map { point -> CGPoint in
                        let px = Double(point.x), py = Double(point.y)
                        let dx = amount * (x + zoom * (px - 0.5))
                        let dy = amount * (y + zoom * (py - 0.5))
                        return CGPoint(x: px + dx, y: py + dy)
                    }
                }
                let fit = Self.measure(lines: moved, luma: luma, width: width, height: height, stride: stride)
                if fit.accepted { score = max(score, fit.coverage) }
            }
            if score > best {
                runnerUp = best
                best = score
                hint = text
            } else { runnerUp = max(runnerUp, score) }
        }
        return best >= coverage + 0.18 && best >= runnerUp + 0.08 ? hint : nil
    }

    // Test for a continuous edge parallel to each guide, with a small allowance
    // for its thickness. Isolated high-contrast pixels do not qualify a line.
    static func measure(lines: [[CGPoint]], luma: UnsafeBufferPointer<UInt8>,
                        width: Int, height: Int, stride: Int) -> OutlineFit {
        guard width >= 48, height >= 48, stride >= width, luma.count >= height * stride else {
            return OutlineFit(matched: 0, total: 0, coverage: 0)
        }
        let w = Double(width-1), h = Double(height-1)
        let thickness = max(1.5, Double(min(width,height)) * 0.005)
        let tolerance = max(2, Double(min(width,height)) * 0.018)
        func sample(_ x: Double, _ y: Double) -> Double {
            let px = min(width-1, max(0, Int(x.rounded())))
            let py = min(height-1, max(0, Int(y.rounded())))
            return Double(luma[py*stride + px])
        }
        var scores: [Double] = []
        for line in lines {
            for (a,b) in zip(line, line.dropFirst()) {
                let dx = (b.x-a.x)*w, dy = (b.y-a.y)*h
                let length = hypot(dx,dy)
                guard length >= thickness*5 else { continue }
                let tx = dx/length, ty = dy/length, nx = -ty, ny = tx
                var best = 0
                for offset in -5...5 {
                    var hits = 0
                    let shift = Double(offset)*tolerance/5
                    for i in 1...20 {
                        let t = Double(i)/21
                        let x = a.x*w + dx*t + nx*shift, y = a.y*h + dy*t + ny*shift
                        let normal = abs(sample(x+nx*thickness,y+ny*thickness)-sample(x-nx*thickness,y-ny*thickness))
                        let along = abs(sample(x+tx*thickness,y+ty*thickness)-sample(x-tx*thickness,y-ty*thickness))
                        if normal >= 17 && normal >= along*1.25 { hits += 1 }
                    }
                    best = max(best,hits)
                }
                scores.append(Double(best)/20)
            }
        }
        return OutlineFit(matched: scores.filter { $0 >= 0.55 }.count, total: scores.count,
                          coverage: scores.isEmpty ? 0 : scores.reduce(0,+)/Double(scores.count))
    }
}
