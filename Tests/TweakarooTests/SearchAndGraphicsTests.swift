import XCTest
@testable import Tweakaroo

final class SearchAndGraphicsTests: XCTestCase {
    func testSearchPutsNamesThatStartWithTheQueryFirst() {
        let hits = SettingsSearch.find("pointer trail")
        XCTAssertEqual(hits.first?.title, "Pointer trail")
        XCTAssertEqual(hits.first?.path, "Cursor")
    }

    func testSearchNeedsEveryWord() {
        XCTAssertFalse(SettingsSearch.find("vignette").isEmpty)
        XCTAssertTrue(SettingsSearch.find("vignette zzzz").isEmpty)
        XCTAssertTrue(SettingsSearch.find("").isEmpty)
        XCTAssertTrue(SettingsSearch.find("  , ").isEmpty)
        XCTAssertEqual(SettingsSearch.find("STRENGTH vignette").first?.title, "Vignette strength")
    }

    func testSearchResultsAreLimitedAndNotRepeated() {
        XCTAssertEqual(SettingsSearch.find("e", limit: 5).count, 5)
        let hits = SettingsSearch.find("e", limit: 1000)
        XCTAssertEqual(Set(hits.map { "\($0.tab.rawValue)|\($0.card)|\($0.title.lowercased())" }).count, hits.count)
        XCTAssertEqual(Set(hits.map(\.id)).count, hits.count)
    }

    func testBatterySaverDropsToLowButKeepsGameGuardAndUpscaling() {
        let saved = Perf.current, battery = Perf.onBattery
        defer { Perf.current = saved; Perf.onBattery = battery }
        var chosen = Perf.preset(.ultra)
        chosen.gameGuard = .calm
        chosen.upscale = .pixel
        Perf.current = chosen
        Perf.onBattery = false
        XCTAssertEqual(Perf.effective, chosen)
        Perf.onBattery = true
        XCTAssertEqual(Perf.effective.fps, .f24)
        XCTAssertEqual(Perf.effective.res, .r720)
        XCTAssertEqual(Perf.effective.gameGuard, .calm)
        XCTAssertEqual(Perf.effective.upscale, .pixel)
        Perf.current.batterySaver = false
        XCTAssertEqual(Perf.effective.fps, .display)
    }

    func testCalculatorSignsAndPowers() {
        XCTAssertEqual(Calc.eval("-2^2"), -4)
        XCTAssertEqual(Calc.eval("2^-1"), 0.5)
        XCTAssertEqual(Calc.eval("3--2"), 5)
        XCTAssertEqual(Calc.eval("10÷4"), 2.5)
        XCTAssertNil(Calc.eval("1.2.3"))
        XCTAssertNil(Calc.eval("2)"))
        XCTAssertNil(Calc.eval("9^9^9"), "too large to show")
    }
}
