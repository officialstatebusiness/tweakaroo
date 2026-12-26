import XCTest
@testable import Tweakaroo

final class KristalParsingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_262_400)

    // MARK: dates and numbers

    func testISODates() {
        XCTAssertEqual(KT.secs("1970-01-02T00:00:00Z"), 86_400, accuracy: 0.001)
        XCTAssertEqual(KT.secs("1970-01-01T00:00:01.500Z"), 1.5, accuracy: 0.001)
        XCTAssertEqual(KT.parse("1970-01-01T01:00:00+0100")?.timeIntervalSince1970, 0)
        XCTAssertEqual(KT.iso(0.0), "1970-01-01T00:00:00.000Z")
    }

    func testBadDatesGiveNothing() {
        XCTAssertNil(KT.parse(nil))
        XCTAssertNil(KT.parse(""))
        XCTAssertNil(KT.parse("next week"))
        XCTAssertEqual(KT.secs("next week"), 0)
    }

    func testImportedDateForms() {
        XCTAssertEqual(KTabular.date("11/03/2026 9:05 PM"), "2026-11-03T21:05:00.000Z")
        XCTAssertEqual(KTabular.date("1700000000"), "2023-11-14T22:13:20.000Z")
        XCTAssertEqual(KTabular.date("1700000000000"), "2023-11-14T22:13:20.000Z")
        XCTAssertEqual(KTabular.date("2026-03-04"), "2026-03-04T00:00:00.000Z")
        XCTAssertNil(KTabular.date("  "))
    }

    /// Regression: the calendar rolled impossible dates over into real ones, so an import silently
    /// filed a post under the wrong day. They are now rejected and that row is skipped.
    func testImpossibleDatesAreRejected() {
        XCTAssertNil(KTabular.date("25/12/2026"))
        XCTAssertNil(KTabular.date("2/30/2026"))
        XCTAssertNil(KTabular.date("1/2/2026 25:00"))
        XCTAssertNil(KTabular.date("1/2/2026 10:61"))
        XCTAssertEqual(KTabular.date("2/29/2028"), "2028-02-29T00:00:00.000Z")
    }

    /// Regression: \d matched other scripts' digits, which Int() can't read, and a force-unwrap
    /// then crashed the app on such a row.
    func testDatesInOtherDigitsAreRejectedNotCrashed() {
        XCTAssertNil(KTabular.date("\u{0661}/\u{0662}/\u{0662}\u{0660}\u{0662}\u{0666}"))
        XCTAssertNil(KTabular.date("1/2/2026 \u{0661}\u{0660}:30"))
    }

    func testHumanCounts() {
        XCTAssertEqual(KTabular.count("1.2K"), 1200)
        XCTAssertEqual(KTabular.count("3,400"), 3400)
        XCTAssertEqual(KTabular.count("2.5M"), 2_500_000)
        XCTAssertEqual(KTabular.count("12%"), 12)
        XCTAssertNil(KTabular.count("n/a"))
        XCTAssertNil(KTabular.count("-5"))
        XCTAssertNil(KTabular.count("lots"))
        XCTAssertNil(KTabular.count(nil))
    }

    func testSharesAndDurations() throws {
        XCTAssertEqual(try XCTUnwrap(KTabular.share("45%")), 0.45, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(KTabular.share("0.45")), 0.45, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(KTabular.share("45")), 0.45, accuracy: 1e-9)
        XCTAssertNil(KTabular.share(""))
        XCTAssertEqual(KTabular.duration("1:02:03"), 3723)
        XCTAssertEqual(KTabular.duration("2:30"), 150)
        XCTAssertEqual(KTabular.duration("45s"), 45)
        XCTAssertNil(KTabular.duration("soon"))
    }

    func testCompactNumbers() {
        let none: Int? = nil
        XCTAssertEqual(kCompact(none), "—")
        XCTAssertEqual(kCompact(999), "999")
        XCTAssertEqual(kCompact(1500), "1.5K")
        XCTAssertEqual(kCompact(12_600), "13K")
        XCTAssertEqual(kCompact(2_500_000), "2.5M")
        XCTAssertEqual(kPct(0.051), "5.1%")
    }

    func testMedian() {
        XCTAssertNil(kMedian([]))
        XCTAssertEqual(kMedian([3, 1, 2]), 2)
        XCTAssertEqual(kMedian([4, 1, 3, 2]), 2.5)
    }

    // MARK: files

    func testCSVQuotesAndNewlines() {
        let rows = KTabular.csv("\u{FEFF}Title,Views\r\n\"Hello, \"\"world\"\"\nline two\",1.2K\r\nPlain,\"3,400\"\r\n")
        XCTAssertEqual(rows.map { $0["Title"] }, ["Hello, \"world\"\nline two", "Plain"])
        XCTAssertEqual(rows.map { $0["Views"] }, ["1.2K", "3,400"])
    }

    func testCSVSemicolonsAndShortRows() {
        let rows = KTabular.csv("a;b\n1;2\n\n3")
        XCTAssertEqual(rows, [["a": "1", "b": "2"], ["a": "3", "b": ""]])
        XCTAssertEqual(KTabular.csv(""), [])
    }

    func testNestedJSONIsFlattened() {
        let rows = KTabular.json(Data(#"{"data":[{"a":{"b":1}},{"a":{"b":2}}]}"#.utf8))
        XCTAssertEqual(rows, [["a.b": "1"], ["a.b": "2"]])
        XCTAssertEqual(KTabular.json(Data("broken".utf8)), [])
    }

    func testDirectMessageFile() {
        let data = Data(#"{"participants":[{"name":"alex"},{"name":"Me Myself"}],"title":"alex","thread_path":"inbox/alex","messages":[{"sender_name":"alex","timestamp_ms":1795258800000,"content":"Lunch?"}]}"#.utf8)
        let threads = KMessages.parse(data)
        XCTAssertEqual(threads.count, 1)
        XCTAssertEqual(threads.first?.messages.first?.body, "Lunch?")
        XCTAssertEqual(KMessages.owner(threads, handle: "@nobody", name: "Me Myself"), ["Me Myself"])
        XCTAssertEqual(KMessages.parse(Data("not json".utf8)).count, 0)
    }

    func testDoubleEncodedTextIsRepaired() {
        XCTAssertEqual(KMessages.repair("caf\u{C3}\u{A9}"), "caf\u{E9}")
        XCTAssertEqual(KMessages.repair("caf\u{E9}"), "caf\u{E9}")
        XCTAssertEqual(KMessages.repair("plain"), "plain")
    }

    // MARK: content keys and ids

    func testContentKeyDropsNoise() {
        XCTAssertEqual(KEcho.words("Garden Tomatoes", "the garden #diy @sam https://example.test 2026"), ["garden", "tomatoes"])
        XCTAssertEqual(KEcho.key("Garden Tomatoes", "", 31.4), "garden tomatoes|31")
        XCTAssertEqual(KEcho.key("Garden Tomatoes", "", nil), "garden tomatoes|")
    }

    func testContentKeyParsing() {
        let full = KEcho.parse("garden tomatoes|31")
        XCTAssertEqual(full.words, ["garden", "tomatoes"])
        XCTAssertEqual(full.duration, 31)
        XCTAssertNil(KEcho.parse("garden|").duration)
        XCTAssertTrue(KEcho.parse("").words.isEmpty)
    }

    func testContentAffinity() {
        let a = "balcony garden strawberries window|30"
        XCTAssertEqual(KEcho.affinity(a, a), 1, accuracy: 1e-9)
        XCTAssertEqual(KEcho.affinity(a, "balcony garden strawberries window|600"), 0)
        XCTAssertEqual(KEcho.affinity("balcony garden|30", "balcony garden|30"), 0)
    }

    func testStableIds() {
        let a = KID.stable("p", "one", "two")
        XCTAssertEqual(a, KID.stable("p", "one", "two"))
        XCTAssertNotEqual(a, KID.stable("p", "onet", "wo"))
        XCTAssertTrue(a.hasPrefix("p_"))
        XCTAssertEqual(a.count, 22)
        XCTAssertEqual(Data([0xfb, 0xff]).base64URL, "-_8")
    }

    // MARK: questions in plain words

    func testQueryMetricNames() {
        XCTAssertEqual(KAsk.metric("views per hour", nil), "velocity")
        XCTAssertEqual(KAsk.metric("likes", nil), "likes")
        XCTAssertEqual(KAsk.metric(nil, "%"), "engagement")
        XCTAssertEqual(KAsk.metric(nil, nil), "views")
    }

    func testQueryThresholdAndKind() {
        let q = KAsk.parse("clips with over 10k views", now: now)
        XCTAssertEqual(q.kinds, ["clip"])
        XCTAssertEqual(q.conditions.count, 1)
        XCTAssertEqual(q.conditions.first?.metric, "views")
        XCTAssertEqual(q.conditions.first?.op, ">")
        XCTAssertEqual(q.conditions.first?.value, 10_000)
        XCTAssertEqual(q.leftover, [])
    }

    func testQueryTimeWindow() throws {
        let q = KAsk.parse("last 7 days", now: now)
        XCTAssertEqual(try XCTUnwrap(q.since), now.timeIntervalSince1970 - 7 * 86_400, accuracy: 0.001)
        XCTAssertNil(q.until)
        XCTAssertEqual(q.understood, ["published in the last 7 days"])
    }

    func testQueryRankingAndAudience() {
        let top = KAsk.parse("top 5 shorts", now: now)
        XCTAssertEqual(top.limit, 5)
        XCTAssertEqual(top.sort?.key, "traction")
        XCTAssertEqual(top.sort?.desc, true)
        XCTAssertEqual(KAsk.parse("most liked videos", now: now).sort?.key, "likes")
        XCTAssertEqual(KAsk.parse("most engaging clips", now: now).sort?.key, "engagement")
        let who = KAsk.parse("women aged 18-24 in canada", now: now)
        XCTAssertEqual(who.audience.map(\.dim), ["age", "gender", "country"])
        XCTAssertEqual(who.audience.map(\.bucket), ["18\u{2013}24", "female", "CA"])
    }

    /// Regression: \d matched other scripts' digits and a force-unwrapped Double() then crashed the
    /// app while the user was typing a question.
    func testQueryWithOtherDigitsDoesNotCrash() {
        let q = KAsk.parse("clips from the last \u{0665} days, top \u{0663}", now: now)
        XCTAssertNil(q.since)
        XCTAssertNil(q.limit)
        XCTAssertNil(KAsk.parse("top 99999999999999999999", now: now).limit, "too big for Int: no limit, no crash")
    }

    func testQueryReportsWhatItDidNotUnderstand() {
        let q = KAsk.parse("purple elephants", now: now)
        XCTAssertEqual(q.leftover, ["purple", "elephants"])
        XCTAssertTrue(q.understood.isEmpty)
    }

    func testCaptionHelpers() {
        XCTAssertEqual(KPlan.tags("garden, diy #home garden"), "#garden #diy #home")
        XCTAssertEqual(KPlan.finalCaption(base: "Base", baseTags: "a, #b b", caption: nil, hashtags: nil), "Base\n\n#a #b")
        XCTAssertEqual(KFacets.tags("#one two #three"), 2)
    }

    func testCaptionCheck() {
        XCTAssertEqual(KCaption.check("   ", .videoSite, nil).map(\.level), ["info"])
        XCTAssertEqual(KCaption.check("A quiet morning in the garden.", .videoSite, nil).first?.text, "No problems found.")
        let long = KCaption.check(String(repeating: "a", count: 290), .microblog, nil)
        XCTAssertTrue(long.contains { $0.level == "fix" && $0.text.hasPrefix("290 characters") })
        XCTAssertTrue(KCaption.check("Planting teh seeds today.", .videoSite, nil).contains { $0.level == "fix" && $0.text.contains("teh") })
    }
}
