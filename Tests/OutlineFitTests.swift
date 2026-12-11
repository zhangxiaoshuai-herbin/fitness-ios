import XCTest
@testable import Fitness

final class OutlineFitTests: XCTestCase {
    private let width = 180, height = 320, rowBytes = 192

    private func silhouette(_ lines: [[CGPoint]], xOffset: Int = 0) -> [UInt8] {
        var bytes = [UInt8](repeating: 32, count: rowBytes*height)
        for line in lines {
            for (a,b) in zip(line,line.dropFirst()) {
                for k in 0...500 {
                    let t = Double(k)/500
                    let x = Int(((a.x+(b.x-a.x)*t)*Double(width-1)).rounded()) + xOffset
                    let y = Int(((a.y+(b.y-a.y)*t)*Double(height-1)).rounded())
                    for px in x-1...x+1 where (0..<width).contains(px) {
                        for py in y-1...y+1 where (0..<height).contains(py) { bytes[py*rowBytes+px] = 215 }
                    }
                }
            }
        }
        return bytes
    }

    private func fit(_ pixels: [UInt8], _ station: GymStation) -> OutlineFit {
        pixels.withUnsafeBufferPointer {
            OutlineFit.measure(lines: station.outline, luma: $0, width: width, height: height, stride: rowBytes)
        }
    }

    func testAlignedRackPassesButBlankWrongOrDisplacedEquipmentDoesNot() {
        let rack = GymStation.rack.outline
        let aligned = silhouette(rack)
        XCTAssertTrue(fit(aligned, .rack).accepted)
        XCTAssertFalse(fit(aligned, .bench).accepted)
        XCTAssertFalse(fit(silhouette(rack, xOffset: 22), .rack).accepted)
        XCTAssertFalse(fit(silhouette([]), .rack).accepted)
    }

    func testAngledLegPressNeedsTheRailAndCorrectPosition() {
        let station = GymStation.legPress
        let outline = station.outline
        let aligned = fit(silhouette(outline), station)
        XCTAssertTrue(aligned.accepted)
        XCTAssertEqual(aligned.matched, 3)
        XCTAssertFalse(fit(silhouette([outline[0], outline[2]]), station).accepted)
        XCTAssertFalse(fit(silhouette(outline, xOffset: 22), station).accepted)
        XCTAssertFalse(fit(silhouette(GymStation.bench.outline), station).accepted)
    }
}
