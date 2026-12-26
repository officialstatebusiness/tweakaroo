import XCTest
@testable import Tweakaroo

/// Files made by other programs: odd values, odd shapes, and what ends up in the database.
final class ImportEdgeTests: XCTestCase {
    private var root: URL!
    private var store: KStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tweakaroo-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = try KStore(path: root.appendingPathComponent("store.db").path)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let u = root.appendingPathComponent(name)
        try text.write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    private func account(_ platform: KPlatform) -> KAccount {
        store.upsertAccount(platform: platform, externalId: "manual:sample", handle: "@sample", displayName: "Sample", linkKind: "import")
    }

    /// Regression: a number too large for an Int crashed the app instead of being left out.
    func testOversizedCountsAreRejected() {
        XCTAssertNil(KTabular.count("99999999999999999999"))
        XCTAssertNil(KTabular.count("99999999999b"))
        XCTAssertEqual(KTabular.count("3b"), 3_000_000_000)
        XCTAssertEqual(KTabular.count("1.234.567"), 1_234_567)
    }

    /// Regression: "nan" and "inf" are valid Doubles. A duration of either crashed the import, and a
    /// share of "nan" reached the database as an empty value in a column that does not allow one.
    func testDurationsAndSharesMustBeOrdinaryNumbers() {
        XCTAssertNil(KTabular.duration("nan"))
        XCTAssertNil(KTabular.duration("inf"))
        XCTAssertNil(KTabular.duration("-5"))
        XCTAssertNil(KTabular.duration("99999999999999999999:00"))
        XCTAssertEqual(KTabular.duration("0"), 0)
        XCTAssertEqual(KTabular.duration("90.5"), 90.5)
        XCTAssertNil(KTabular.share("nan"))
        XCTAssertNil(KTabular.share("inf"))
    }

    func testARowWithAnUnusableDurationIsStillImported() throws {
        let csv = try file("clips.csv", "Video link,Post time,Video views,Duration\nhttps://example.test/video/111,2026-11-01 10:00,5,nan\n")
        let result = try KImport.commit(store, csv, accountId: account(.shortVideo).id)
        XCTAssertEqual(result.applied, 1)
        XCTAssertEqual(store.db.rows("SELECT duration_s FROM post").count, 1)
        XCTAssertNil(store.db.one("SELECT duration_s FROM post")?.od("duration_s"))
    }

    func testPostIdsComeFromLinks() {
        XCTAssertEqual(KImport.linkId("https://example.test/video/111"), "111")
        XCTAssertEqual(KImport.linkId("https://example.test/video/111/?from=share&v=2"), "111")
        XCTAssertEqual(KImport.linkId("https://example.test/watch?v=AAA111&t=30"), "AAA111")
    }

    /// Regression: every ".../watch?v=" link gave the id "watch", so a whole export landed on one post.
    func testWatchLinksStaySeparatePosts() throws {
        let csv = try file("videos.csv", "Video link,Post time,Video views\nhttps://example.test/watch?v=AAA111,2026-11-01 10:00,5\nhttps://example.test/watch?v=BBB222,2026-11-02 10:00,7\n")
        let result = try KImport.commit(store, csv, accountId: account(.videoSite).id)
        XCTAssertEqual(result.applied, 2)
        XCTAssertEqual(store.db.rows("SELECT external_id FROM post ORDER BY external_id").map { $0.s("external_id") }, ["AAA111", "BBB222"])
    }

    func testRowsWithoutADateAreSkippedAndCounted() throws {
        let csv = try file("clips.csv", "Video link,Post time,Video views\nhttps://example.test/video/1,2026-11-01,5\nhttps://example.test/video/2,soon,7\n")
        let result = try KImport.commit(store, csv, accountId: account(.shortVideo).id)
        XCTAssertEqual(result.applied, 1)
        XCTAssertEqual(result.skipped, 1)
    }

    func testAgeAndGenderColumnsBecomeOneBucket() throws {
        let csv = try file("audience.csv", "Age,Gender,Percentage\n18-24,Female,40%\n")
        let a = account(.photoApp)
        XCTAssertEqual(try KImport.commit(store, csv, accountId: a.id).shape, "audience")
        let row = try XCTUnwrap(store.db.one("SELECT dimension, bucket, share FROM audience_slice WHERE account_id=?", a.id))
        XCTAssertEqual(row.s("dimension"), "age_gender")
        XCTAssertEqual(row.s("bucket"), "18-24|female")
        XCTAssertEqual(row.d("share"), 0.4, accuracy: 1e-9)
    }

    func testColumnsAreMatchedByNameWhateverTheirPunctuation() throws {
        let preview = try KImport.read(file("p.csv", "Post ID,Publish Time,Video Views,Like Count,Mood\n7,2026-11-01,5,1,calm\n"))
        XCTAssertEqual(preview.columns[.externalId], "Post ID")
        XCTAssertEqual(preview.columns[.publishedAt], "Publish Time")
        XCTAssertEqual(preview.columns[.views], "Video Views")
        XCTAssertEqual(preview.columns[.likes], "Like Count")
        XCTAssertEqual(preview.unmatched, ["Mood"])
        XCTAssertEqual(preview.rowCount, 1)
    }

    func testPostKindFromTypeLengthAndPlatform() {
        XCTAssertEqual(KImport.kindFrom("Reel", nil, .photoApp), .clip)
        XCTAssertEqual(KImport.kindFrom("CAROUSEL_ALBUM", nil, .photoApp), .carousel)
        XCTAssertEqual(KImport.kindFrom(nil, 60, .videoSite), .short)
        XCTAssertEqual(KImport.kindFrom(nil, 61, .videoSite), .video)
        XCTAssertEqual(KImport.kindFrom(nil, nil, .videoSite), .video)
        XCTAssertEqual(KImport.kindFrom("", nil, .photoApp), .image)
        XCTAssertEqual(KImport.kindFrom(nil, 12, .microblog), .text)
    }

    func testTabSeparatedRows() {
        XCTAssertEqual(KTabular.csv("Title\tViews\nRain, then sun\t12\n"), [["Title": "Rain, then sun", "Views": "12"]])
    }

    func testTwelveOClockAndShortYears() {
        XCTAssertEqual(KTabular.date("1/2/26 12:00 am"), "2026-01-02T00:00:00.000Z")
        XCTAssertEqual(KTabular.date("1/2/26 12:00 pm"), "2026-01-02T12:00:00.000Z")
    }

    /// Dates written month first with dashes are read like the slash form, as the Windows app does.
    func testMonthFirstDatesWithDashes() {
        XCTAssertEqual(KTabular.date("01-02-2026"), "2026-01-02T00:00:00.000Z")
        XCTAssertEqual(KTabular.date("2026-01-02"), "2026-01-02T00:00:00.000Z")
        XCTAssertNil(KTabular.date("02-30-2026"))
    }

    func testNestedChatHistoryIsRead() {
        let data = Data(#"{"Chat":{"History":{"Chat History with river.oak:":[{"Date":"2026-11-01 10:00:00","From":"river.oak","Content":"Seeds arrived"}]}}}"#.utf8)
        let threads = KMessages.parse(data)
        XCTAssertEqual(threads.map(\.label), ["river.oak"])
        XCTAssertEqual(threads.first?.messages.map(\.body), ["Seeds arrived"])
        XCTAssertEqual(threads.first?.messages.first?.at, "2026-11-01T10:00:00.000Z")
    }

    func testOwnerIsTheOnePersonInEveryConversation() {
        func thread(_ other: String) -> KMessages.Thread {
            KMessages.Thread(id: other, label: other, participants: ["garden.sam", other], messages: [])
        }
        let threads = [thread("alex"), thread("river.oak")]
        XCTAssertEqual(KMessages.owner(threads, handle: "@unknown", name: "Nobody"), ["garden.sam"])
        XCTAssertEqual(KMessages.owner([thread("alex")], handle: "@unknown", name: "Nobody"), [])
    }
}
