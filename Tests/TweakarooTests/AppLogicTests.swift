import XCTest
@testable import Tweakaroo

/// The calculator, preference values, the tweak catalogue and the editor's frame-exact edits.
/// Nothing here reads or writes a real preference.
final class AppLogicTests: XCTestCase {
    func testCalculatorPrecedence() {
        XCTAssertEqual(Calc.eval("2+3*4"), 14)
        XCTAssertEqual(Calc.eval("(1+2)*3"), 9)
        XCTAssertEqual(Calc.eval("2^3^2"), 512)
        XCTAssertEqual(Calc.eval("50%"), 0.5)
        XCTAssertEqual(Calc.eval("1,000 + 1"), 1001)
        XCTAssertEqual(Calc.eval("12 × 2 − 4"), 20)
    }

    func testCalculatorRejectsBadInput() {
        XCTAssertNil(Calc.eval(""))
        XCTAssertNil(Calc.eval("2+"))
        XCTAssertNil(Calc.eval("(2"))
        XCTAssertNil(Calc.eval("1/0"))
        XCTAssertNil(Calc.eval("abc"))
        XCTAssertEqual(Calc.format(14), "14")
        XCTAssertEqual(Calc.format(0.5), "0.5")
    }

    func testPreferenceValues() {
        XCTAssertNil(PrefValue(nil))
        XCTAssertEqual(PrefValue(true), PrefValue.bool(true))
        XCTAssertEqual(PrefValue(3), PrefValue.int(3))
        XCTAssertEqual(PrefValue(1.5), PrefValue.double(1.5))
        XCTAssertEqual(PrefValue("left"), PrefValue.string("left"))
        XCTAssertNil(PrefValue([1, 2]))
    }

    func testPreferenceValuesMatchLoosely() {
        XCTAssertTrue(PrefValue.bool(true).matches(.int(1)))
        XCTAssertTrue(PrefValue.string("1").matches(.bool(true)))
        XCTAssertFalse(PrefValue.string("left").matches(.string("right")))
        XCTAssertFalse(PrefValue.int(1).matches(.int(2)))
    }

    func testTweakCatalogueIsConsistent() {
        XCTAssertEqual(Set(Tweak.all.map(\.id)).count, Tweak.all.count)
        for t in Tweak.all {
            switch t.control {
            case .slider(let range, _, let absent, _, _): XCTAssertTrue(range.contains(absent), t.title)
            case .choice(let options, let absent): XCTAssertTrue(options.indices.contains(absent), t.title)
            case .toggle(let on, let off, _): XCTAssertNotEqual(on, off, t.title)
            }
        }
    }

    func testEveryThemeAccentExists() {
        for theme in Theme.all {
            guard let accent = theme.accent else { continue }
            XCTAssertTrue(TweakStore.accents.contains { $0.id == accent }, theme.id)
        }
    }

    func testTimecode() {
        XCTAssertEqual(Timecode.text(0, rate: 30), "00:00:00:00")
        XCTAssertEqual(Timecode.text(3723 * 30 + 5, rate: 30), "01:02:03:05")
        XCTAssertEqual(Timecode.text(-10, rate: 30), "00:00:00:00")
    }

    private func cutWithOneStrip() -> (Cut, Reel) {
        let reel = Reel(path: "/sample/a.mov", name: "a", sort: .moving, seconds: 3, width: 1920, height: 1080, nativeRate: 30, hasSound: false)
        var cut = Cut()
        cut.reels = [reel]
        cut.place(reel, lane: 1, at: 0)
        return (cut, reel)
    }

    func testPlacingAReel() {
        var (cut, reel) = cutWithOneStrip()
        XCTAssertEqual(cut.length, 90)
        // A moving picture can't go on a sound lane.
        XCTAssertNil(cut.place(reel, lane: 2, at: 0))
        XCTAssertNil(cut.place(reel, lane: 9, at: 0))
    }

    func testSplitKeepsSourceFramesContinuous() {
        var (cut, _) = cutWithOneStrip()
        cut.split(at: 30)
        XCTAssertEqual(cut.lanes[1].strips.map(\.at), [0, 30])
        XCTAssertEqual(cut.lanes[1].strips.map(\.span), [30, 60])
        XCTAssertEqual(cut.lanes[1].strips.map(\.from), [0, 30])
    }

    func testCarveCutsAHole() {
        var (cut, _) = cutWithOneStrip()
        cut.carve(lane: 1, 30..<60)
        XCTAssertEqual(cut.lanes[1].strips.map(\.at), [0, 60])
        XCTAssertEqual(cut.lanes[1].strips.map(\.span), [30, 30])
        XCTAssertEqual(cut.lanes[1].strips.map(\.from), [0, 60])
    }

    func testWarpRampIsClamped() {
        let w = Warp(kind: .twirl, amount: 0.2, rampTo: 0.8)
        XCTAssertEqual(w.amount(atProgress: 0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(w.amount(atProgress: -1), 0.2, accuracy: 1e-9)
        XCTAssertEqual(w.amount(atProgress: 2), 0.8, accuracy: 1e-9)
    }
}
