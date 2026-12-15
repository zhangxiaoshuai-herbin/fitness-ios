import SwiftUI
import UIKit
import XCTest
@testable import Fitness

final class TrainingPersonPickerTests: XCTestCase {
    // No Vision model is required to verify the mapping from source coordinates
    // and unordered detections to actual SwiftUI highlights on a phone.
    @MainActor
    func testPreviewHighlightsOnlySelectedTorsoAtPhoneWidths() throws {
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 720, height: 406)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 720, height: 406))
        }
        func person(_ x: CGFloat, _ y: CGFloat) -> PosePerson {
            PosePerson(joints: [:], torso: TorsoLocation(center: CGPoint(x: x, y: y), span: 0.2),
                       box: CGRect(x: x - 0.1, y: y - 0.16, width: 0.2, height: 0.32))
        }
        let frame = PoseFrame(image: try XCTUnwrap(blank.cgImage),
                              people: [person(0.75, 0.3), person(0.25, 0.7)], time: 0)
        for width in [280, 362] {
            for index in frame.people.indices {
                let preview = VStack(spacing: 0) {
                    TrainingPersonPicker(frame: frame, selected: index) { _ in }
                }.frame(width: CGFloat(width)).background(Color.black)
                let renderer = ImageRenderer(content: preview)
                renderer.scale = 1
                let rendered = try XCTUnwrap(renderer.cgImage)
                XCTAssertEqual(rendered.width, width)
                let height = rendered.height
                let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(rendered, in: CGRect(x: 0, y: 0, width: width, height: height))
                let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                var hits = [0, 0]
                let imageHeight = Double(width) * 406 / 720
                for y in 0..<min(height, Int(imageHeight)) {
                    for x in 0..<width {
                        let offset = 4 * (y * width + x)
                        guard pixels[offset + 1] > 200, pixels[offset + 2] < 145 else { continue }
                        let lane = x < width / 2 ? 1 : 0
                        let expectedY = lane == 1 ? 0.3 : 0.7
                        if abs(Double(y) / imageHeight - expectedY) < 0.22 { hits[lane] += 1 }
                    }
                }
                XCTAssertGreaterThan(hits[index], 100, "选中躯干位置应有高亮边框")
                XCTAssertEqual(hits[1 - index], 0, "旁人的框不能高亮")
            }
        }
    }
}
