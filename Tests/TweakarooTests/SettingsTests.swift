import XCTest
@testable import Tweakaroo

final class SettingsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    func testEmptyObjectGivesDefaultSettings() throws {
        XCTAssertEqual(try decode(FX.self, "{}"), FX())
    }

    func testGarbageValuesFallBackToDefaults() throws {
        let fx = try decode(FX.self, #"{"master":"yes","theme":7,"colorA":"red","trail":[],"skin":"No such skin","perf":3}"#)
        XCTAssertEqual(fx, FX())
    }

    func testKnownValuesSurviveBesideBadOnes() throws {
        let fx = try decode(FX.self, #"{"master":false,"theme":"custom","click":"broken","unknownKey":1}"#)
        XCTAssertFalse(fx.master)
        XCTAssertEqual(fx.theme, "custom")
        XCTAssertEqual(fx.click, FX.Click())
    }

    func testOlderEdgeSectionKeepsItsValues() throws {
        let fx = try decode(FX.self, #"{"edge":{"style":"Chase","width":9}}"#)
        XCTAssertEqual(fx.edge.style, .chase)
        XCTAssertEqual(fx.edge.width, 9)
        XCTAssertFalse(fx.edge.mirror)
        XCTAssertEqual(fx.edge.mirrorFade, 0.6)
    }

    func testNonObjectSettingsAreRejected() {
        XCTAssertThrowsError(try decode(FX.self, "[1,2,3]"))
        XCTAssertThrowsError(try decode(FX.self, "not json"))
    }

    func testEveryThemeRoundTripsThroughJSON() throws {
        for theme in Theme.all {
            let fx = theme.make(keeping: FX())
            let back = try JSONDecoder().decode(FX.self, from: JSONEncoder().encode(fx))
            XCTAssertEqual(back, fx, theme.id)
        }
    }

    func testPerfDefaultsAndPartialDecode() throws {
        XCTAssertEqual(try decode(Perf.self, "{}"), Perf())
        let p = try decode(Perf.self, #"{"quality":"High","fps":"nonsense","particles":0.5}"#)
        XCTAssertEqual(p.quality, .high)
        XCTAssertEqual(p.fps, .f30)
        XCTAssertEqual(p.particles, 0.5)
    }

    func testPerfPresets() {
        let low = Perf.preset(.low)
        XCTAssertEqual(low.fps, .f24)
        XCTAssertEqual(low.res, .r720)
        let ultra = Perf.preset(.ultra)
        XCTAssertNil(ultra.fps.hz)
        XCTAssertNil(ultra.res.lines)
        XCTAssertEqual(Perf.preset(.custom).quality, .custom)
    }

    func testWidgetWithOnlyAKindGetsDefaults() throws {
        let w = try decode(WidgetItem.self, #"{"kind":"notes"}"#)
        XCTAssertEqual(w.kind, .notes)
        XCTAssertEqual(w.form, .small)
        XCTAssertEqual(w.x, 100)
        XCTAssertEqual(w.y, 100)
        XCTAssertEqual(w.text, "")
        XCTAssertEqual(w.list, [])
    }

    func testWidgetGarbageFieldsFallBack() throws {
        let w = try decode(WidgetItem.self, #"{"kind":"todo","form":"huge","x":"left","list":5,"text":"milk"}"#)
        XCTAssertEqual(w.form, .small)
        XCTAssertEqual(w.x, 100)
        XCTAssertEqual(w.list, [])
        XCTAssertEqual(w.text, "milk")
    }

    func testWidgetNeedsAKnownKind() {
        XCTAssertThrowsError(try decode(WidgetItem.self, "{}"))
        XCTAssertThrowsError(try decode(WidgetItem.self, #"{"kind":"nothing"}"#))
    }

    func testThemeIdsAreUnique() {
        XCTAssertEqual(Set(Theme.all.map(\.id)).count, Theme.all.count)
    }

    func testThemeKeepsPersonalSettings() throws {
        var old = FX()
        old.apps.bootSplash = false
        old.perf.particles = 0.1
        old.edge.mirror = true
        old.edge.mirrorGap = 0.5
        let stealth = try XCTUnwrap(Theme.all.first { $0.id == "stealth" })
        let fx = stealth.make(keeping: old)
        XCTAssertEqual(fx.theme, "stealth")
        XCTAssertEqual(fx.colorA, stealth.a)
        XCTAssertFalse(fx.apps.bootSplash)
        XCTAssertEqual(fx.perf.particles, 0.1)
        XCTAssertTrue(fx.edge.mirror)
        XCTAssertEqual(fx.edge.mirrorGap, 0.5)
        // The mirror needs an edge light to show, so one is supplied.
        XCTAssertEqual(fx.edge.style, .chase)
    }

    func testStockThemeIsEverythingOff() throws {
        let stock = try XCTUnwrap(Theme.all.first { $0.id == "stock" })
        let fx = stock.make(keeping: FX())
        XCTAssertEqual(fx, FX())
        XCTAssertFalse(fx.usesOverlay)
        XCTAssertFalse(fx.needsTimer)
    }

    func testMasterSwitchStopsOverlayAndTimer() {
        var fx = FX()
        fx.trail.style = .comet
        XCTAssertTrue(fx.usesOverlay)
        XCTAssertTrue(fx.needsTimer)
        fx.master = false
        XCTAssertFalse(fx.usesOverlay)
        XCTAssertFalse(fx.needsTimer)
    }
}
