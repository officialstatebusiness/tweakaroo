import XCTest
@testable import Tweakaroo

/// Plain-word questions, comment tone, inbox order and caption checks. All of it runs on the Mac
/// with fixed rules, so the same words always give the same answer.
final class AskAndScoringTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_262_400)     // 2026-11-21 12:00 UTC

    func testQuestionThresholds() {
        let engaged = KAsk.parse("videos with at least 5% engagement", now: now)
        XCTAssertEqual(engaged.conditions.first?.metric, "engagement")
        XCTAssertEqual(engaged.conditions.first?.op, ">=")
        XCTAssertEqual(engaged.conditions.first?.value ?? 0, 0.05, accuracy: 1e-9)
        let few = KAsk.parse("under 1.5k likes", now: now)
        XCTAssertEqual(few.conditions.first?.op, "<")
        XCTAssertEqual(few.conditions.first?.value, 1500)
        let plus = KAsk.parse("5,000+ views", now: now)
        XCTAssertEqual(plus.conditions.count, 1)
        XCTAssertEqual(plus.conditions.first?.op, ">=")
        XCTAssertEqual(plus.conditions.first?.value, 5000)
        XCTAssertEqual(KAsk.parse("over 2x", now: now).conditions.first?.metric, "lift")
    }

    func testQuestionSortOrders() {
        let worst = KAsk.parse("worst 3 clips", now: now)
        XCTAssertEqual(worst.sort?.key, "traction")
        XCTAssertEqual(worst.sort?.desc, false)
        XCTAssertEqual(worst.limit, 3)
        let oldest = KAsk.parse("oldest stories", now: now)
        XCTAssertEqual(oldest.sort?.key, "published")
        XCTAssertEqual(oldest.sort?.desc, false)
        XCTAssertEqual(oldest.kinds, ["story"])
        XCTAssertEqual(KAsk.parse("most saved", now: now).sort?.key, "saves")
        XCTAssertEqual(KAsk.parse("most viewed", now: now).sort?.key, "views")
    }

    func testQuestionPlatformAndCountry() {
        let q = KAsk.parse("on the video site from the uk", now: now)
        XCTAssertEqual(q.platforms, [.videoSite])
        XCTAssertEqual(q.kinds, [], "\"video site\" names the platform, not the kind")
        XCTAssertEqual(q.audience.map(\.bucket), ["GB"])
        XCTAssertEqual(q.leftover, [])
    }

    /// A month that has not happened yet this year means last year's.
    func testQuestionMonths() {
        let cal = Calendar.current
        func start(_ year: Int, _ month: Int) -> Double? {
            cal.date(from: DateComponents(year: year, month: month, day: 1))?.timeIntervalSince1970
        }
        let march = KAsk.parse("in march", now: now)
        XCTAssertEqual(march.since, start(2026, 3))
        XCTAssertEqual(march.until, start(2026, 4))
        let december = KAsk.parse("in december", now: now)
        XCTAssertEqual(december.since, start(2025, 12))
        XCTAssertEqual(december.until, start(2026, 1))
    }

    /// Regression: a very long number of days crashed the app while the question was being typed.
    func testQuestionWithAnEnormousTimeWindowDoesNotCrash() throws {
        XCTAssertEqual(try XCTUnwrap(KAsk.parse("last 2 weeks", now: now).since), now.timeIntervalSince1970 - 14 * 86_400, accuracy: 0.001)
        let q = KAsk.parse("clips from the last 99999999999999999999 days", now: now)
        XCTAssertLessThan(try XCTUnwrap(q.since), 0, "far enough back to include everything")
        XCTAssertEqual(q.kinds, ["clip"])
    }

    /// Regression: "likes over 100" filtered on views; the metric named first was ignored.
    func testAMetricNamedBeforeTheComparisonIsTheOneCompared() {
        for (text, metric, op, value) in [("likes over 100", "likes", ">", 100.0), ("comments under 5", "comments", "<", 5), ("traction at least 70", "traction", ">=", 70)] {
            let q = KAsk.parse(text, now: now)
            XCTAssertEqual(q.conditions.count, 1, text)
            XCTAssertEqual(q.conditions.first?.metric, metric, text)
            XCTAssertEqual(q.conditions.first?.op, op, text)
            XCTAssertEqual(q.conditions.first?.value, value, text)
            XCTAssertEqual(q.leftover, [], text)
        }
        XCTAssertEqual(KAsk.parse("views over 100 likes", now: now).conditions.first?.metric, "likes", "a metric after the number wins")
        let most = KAsk.parse("most likes over 1k", now: now)
        XCTAssertEqual(most.sort?.key, "likes")
        XCTAssertEqual(most.conditions.first?.metric, "views")
    }

    /// Regression: the curly apostrophe phone keyboards type lost the negation in "don’t".
    func testANegatedComplimentIsUnhappyWithEitherApostrophe() {
        XCTAssertLessThan(KTone.score("I don't love this"), -0.3)
        XCTAssertLessThan(KTone.score("I don\u{2019}t love this"), -0.3)
    }

    /// Regression: "#tag!" was reported as a space before punctuation, because the tag was removed as a space.
    func testRemovingTagsDoesNotInventASpaceBeforePunctuation() {
        let note = "There is a space before a punctuation mark."
        XCTAssertFalse(KCaption.check("Planted with #care!", .photoApp, nil).contains { $0.text == note })
        XCTAssertFalse(KCaption.check("Thanks @sample.friend!", .photoApp, nil).contains { $0.text == note })
        XCTAssertTrue(KCaption.check("Ready for spring #garden , are you ?", .photoApp, nil).contains { $0.text == note })
    }

    /// Regression: 999,999 showed as "1000K".
    func testCompactNumbersRollOverToTheNextUnit() {
        XCTAssertEqual(kCompact(999_499.0), "999K")
        XCTAssertEqual(kCompact(999_999.0), "1.0M")
        XCTAssertEqual(kCompact(999_999_999.0), "1.0B")
    }

    func testToneHandlesNegationAndEmphasis() {
        XCTAssertGreaterThan(KTone.score("good"), 0)
        XCTAssertLessThan(KTone.score("not good"), 0)
        XCTAssertGreaterThan(KTone.score("very good"), KTone.score("good"))
        XCTAssertEqual(KTone.score("planted on Tuesday"), 0)
        XCTAssertLessThan(KTone.score("terrible awful worst"), -0.9)
        XCTAssertGreaterThanOrEqual(KTone.score("terrible awful worst"), -1)
    }

    func testQuestionsAreSpottedByWholeWords() {
        XCTAssertTrue(KTone.isQuestion("How do I start"))
        XCTAssertTrue(KTone.isQuestion("Nice one?"))
        XCTAssertFalse(KTone.isQuestion("Canada was lovely"))
        XCTAssertFalse(KTone.isQuestion("Island hopping next"))
    }

    func testInboxPriority() {
        func score(_ ageH: Double, _ likes: Int?, _ body: String) -> (Double, [String], Bool, Double) {
            KInbox.priority(ageH: ageH, likes: likes, body: body, hot: false, regular: false)
        }
        XCTAssertEqual(score(48, nil, "Planted the seeds.").0, score(0, nil, "Planted the seeds.").0 / 2, accuracy: 1e-9)
        XCTAssertEqual(score(48, nil, "Planted the seeds.").1, [])
        let asked = score(1, 10, "Which soil did you pick?")
        XCTAssertTrue(asked.2)
        XCTAssertEqual(asked.1, ["10 likes", "question", "new"])
        XCTAssertGreaterThan(asked.0, score(1, nil, "Planted the seeds.").0)
    }

    func testCaptionLinksCountAsAFixedLengthOnAMicroblog() {
        let text = String(repeating: "a", count: 250) + " https://example.test/" + String(repeating: "b", count: 100)
        XCTAssertFalse(KCaption.check(text, .microblog, nil).contains { $0.text.contains("characters;") })
        let long = String(repeating: "a", count: 260) + " https://example.test/b"
        XCTAssertTrue(KCaption.check(long, .microblog, nil).contains { $0.text.hasPrefix("284 characters") })
    }

    func testCaptionHashtagAndRepeatProblems() {
        let many = (1...31).map { "#tag\($0)" }.joined(separator: " ")
        XCTAssertTrue(KCaption.check(many, .photoApp, nil).contains { $0.level == "fix" && $0.text.hasPrefix("31 hashtags") })
        let repeated = KCaption.check("Seeds in the the pot #Garden #garden", .videoSite, nil)
        XCTAssertTrue(repeated.contains { $0.text == "Repeated hashtag: #garden." })
        XCTAssertTrue(repeated.contains { $0.text.hasPrefix("Doubled word") })
        XCTAssertFalse(repeated.contains { $0.text == "No problems found." })
    }
}
