import XCTest
@testable import Fitness

final class OutlineFitTests: XCTestCase {
    func testAlignedRackPassesButBlankWrongOrDisplacedEquipmentDoesNot() {
        let width = 180, height = 320, rowBytes = 192
        let rack = GymStation.rack.outline
        func image(xOffset: Int, draw: Bool) -> [UInt8] {
            var bytes = [UInt8](repeating: 32, count: rowBytes*height)
            guard draw else { return bytes }
            for line in rack {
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
        func fit(_ pixels: [UInt8], _ station: GymStation) -> OutlineFit {
            pixels.withUnsafeBufferPointer {
                OutlineFit.measure(lines: station.outline, luma: $0, width: width, height: height, stride: rowBytes)
            }
        }
        let aligned = image(xOffset: 0, draw: true)
        XCTAssertTrue(fit(aligned, .rack).accepted)
        XCTAssertFalse(fit(aligned, .bench).accepted)
        XCTAssertFalse(fit(image(xOffset: 22, draw: true), .rack).accepted)
        XCTAssertFalse(fit(image(xOffset: 0, draw: false), .rack).accepted)
    }
}
