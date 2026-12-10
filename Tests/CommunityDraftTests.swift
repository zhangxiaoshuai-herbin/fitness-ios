import XCTest
@testable import Fitness

final class CommunityDraftTests: XCTestCase {
    @MainActor
    func testOnlyMainCommunityDocumentCanRequestChosenNote() {
        let host = StationInvitation.host
        XCTAssertTrue(CommunityBrowser.acceptsDraftMessage(scheme: "https", host: host, port: 0, mainFrame: true, path: "/"))
        XCTAssertTrue(CommunityBrowser.acceptsDraftMessage(scheme: "https", host: host, port: 443, mainFrame: true, path: "/index.html"))
        for (scheme, domain, port, main, path) in [
            ("http", host, 0, true, "/"), ("https", "another.invalid", 443, true, "/"),
            ("https", host, 8443, true, "/"), ("https", host, 443, false, "/"),
            ("https", host, 443, true, "/signin-with-chatgpt")
        ] {
            XCTAssertFalse(CommunityBrowser.acceptsDraftMessage(scheme: scheme, host: domain, port: port, mainFrame: main, path: path))
        }
    }

    func testDraftPreservesSelectedTextPhotoAndOptionalTrainingSummary() async throws {
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: photo) }
        let bytes = Data([255,216,255,217])
        try bytes.write(to: photo)
        let log = WorkoutLog(date: Date(), name: "腿日", sets: [.init(exercise: "深蹲", reps: 8, kilograms: 20)], withinPlan: false)
        let post = Post(date: Date(), text: String(repeating: "练", count: 600), workout: log, hasPhoto: true)
        let payload = try await CommunityDraft(post: post, photoURL: photo).payload()
        XCTAssertEqual(payload["id"] as? String, post.id.uuidString.lowercased())
        XCTAssertEqual(payload["body"] as? String, post.text)
        XCTAssertEqual(payload["workout"] as? String, "腿日 · " + log.summary)
        XCTAssertEqual(payload["jpeg"] as? String, bytes.base64EncodedString())
        let minimal = Post(date: Date(), text: "今天", workout: nil)
        let other = try await CommunityDraft(post: minimal, photoURL: nil).payload()
        XCTAssertNil(other["jpeg"])
        XCTAssertEqual(other["workout"] as? String, "")
    }
}
