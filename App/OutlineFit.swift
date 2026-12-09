import Foundation

struct OutlineFit {
    let matched: Int
    let total: Int
    let coverage: Double
    var accepted: Bool { total >= 3 && matched >= (total*2 + 2)/3 && coverage >= 0.64 }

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
