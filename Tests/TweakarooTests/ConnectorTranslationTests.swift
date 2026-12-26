import XCTest
@testable import Tweakaroo

/// What a platform's reply turns into. The replies are written out here; nothing is fetched.
final class ConnectorTranslationTests: XCTestCase {
    private func object(_ json: String) throws -> KJSON {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? KJSON)
    }

    func testVideoDurations() {
        XCTAssertEqual(KVideoSite.duration("PT1H2M3S"), 3723)
        XCTAssertEqual(KVideoSite.duration("P1DT1S"), 86_401)
        XCTAssertEqual(KVideoSite.duration("P0D"), 0)
        XCTAssertNil(KVideoSite.duration("1:02"))
        XCTAssertNil(KVideoSite.duration(nil))
    }

    func testShortVideosAreToldApartByLengthAndTag() throws {
        func kind(_ length: String, _ title: String) throws -> KPostKind {
            KVideoSite.video(try object(#"{"id":"a","snippet":{"title":"\#(title)"},"contentDetails":{"duration":"\#(length)"}}"#)).0.kind
        }
        XCTAssertEqual(try kind("PT60S", "Seeds"), .short)
        XCTAssertEqual(try kind("PT61S", "Seeds"), .video)
        XCTAssertEqual(try kind("PT3M", "Seeds #Shorts"), .short)
        XCTAssertEqual(try kind("PT3M1S", "Seeds #shorts"), .video)
    }

    func testHiddenCountsStayUnknownNotZero() throws {
        let counts = KVideoSite.video(try object(#"{"id":"a","statistics":{"viewCount":"12"}}"#)).1
        XCTAssertEqual(counts.views, 12)
        XCTAssertNil(counts.likes)
        XCTAssertNil(counts.comments)
    }

    func testAStoryExpiresADayAfterItIsPosted() {
        let story = KPhotoApp.post(["id": "1", "media_product_type": "STORY", "media_type": "IMAGE", "timestamp": "2026-11-01T10:00:00+0000"])
        XCTAssertEqual(story.kind, .story)
        XCTAssertEqual(story.publishedAt, "2026-11-01T10:00:00.000Z")
        XCTAssertEqual(story.expiresAt, "2026-11-02T10:00:00.000Z")
    }

    func testErrorRepliesAreSortedByWhatToDoNext() throws {
        let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(URL(string: "https://example.test")), statusCode: 400, httpVersion: nil, headerFields: nil))
        func failure(_ json: String) throws -> Error? {
            let reply = KHTTP.Reply(status: 400, json: try object(json), headers: response)
            do { _ = try KPhotoApp.parse(reply); return nil } catch { return error }
        }
        let expired = try failure(#"{"error":{"code":190,"message":"expired"}}"#)
        guard case .auth(_)? = expired as? KSyncError else { return XCTFail("expected a sign-in error") }
        let busy = try failure(#"{"error":{"code":4,"message":"slow down"}}"#)
        guard case .rate(_, _)? = busy as? KSyncError else { return XCTFail("expected a rate limit") }
        let other = try failure(#"{"error":{"code":100,"message":"bad field"}}"#)
        XCTAssertEqual((other as? KGraphError)?.code, 100)
    }
}
