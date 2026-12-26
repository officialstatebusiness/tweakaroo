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

    /// Regression: every section but `edge` used to be all-or-nothing, so one missing field (any
    /// setting added in a later version) reset the user's whole trail, wallpaper, menu bar and so on.
    func testEverySectionKeepsItsFieldsWhenOthersAreMissing() throws {
        let fx = try decode(FX.self, """
            {"trail":{"style":"Comet"},"click":{"style":"Ripple"},"border":{"on":true},"wall":{"style":"Aurora"},
             "filter":{"scanlines":true},"menuBar":{"on":true},"dock":{"on":true},"apps":{"switchHUD":true},
             "shell":{"bar":"Retro PC bar"}}
            """)
        XCTAssertEqual(fx.trail.style, .comet)
        XCTAssertEqual(fx.trail.size, FX.Trail().size)
        XCTAssertEqual(fx.click.style, .ripple)
        XCTAssertTrue(fx.border.on)
        XCTAssertEqual(fx.border.radius, FX.Border().radius)
        XCTAssertEqual(fx.wall.style, .aurora)
        XCTAssertTrue(fx.filter.scanlines)
        XCTAssertTrue(fx.menuBar.on)
        XCTAssertTrue(fx.dock.on)
        XCTAssertTrue(fx.apps.switchHUD)
        XCTAssertTrue(fx.apps.bootSplash, "missing field keeps its default")
        XCTAssertEqual(fx.shell.bar, .retro)
        XCTAssertEqual(fx.shell.boot, FX.Shell().boot)
    }

    func testAnUnreadableFieldOnlyLosesThatField() throws {
        let fx = try decode(FX.self, #"{"trail":{"style":"A style from a newer version","size":2.5,"life":"long"}}"#)
        XCTAssertEqual(fx.trail.style, .off)
        XCTAssertEqual(fx.trail.size, 2.5)
        XCTAssertEqual(fx.trail.life, FX.Trail().life)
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

    /// Regression: one widget of an unknown kind used to fail the whole saved list, which emptied the
    /// desktop and let the next save overwrite the user's layout.
    func testAnUnknownWidgetIsSkippedNotTheWholeLayout() throws {
        let data = Data(#"[{"kind":"notes","text":"keep me"},{"kind":"a kind from a newer version"},{"kind":"todo"}]"#.utf8)
        let items = try XCTUnwrap(WidgetItem.decodeList(data))
        XCTAssertEqual(items.map(\.kind), [.notes, .todo])
        XCTAssertEqual(items.first?.text, "keep me")
    }

    func testAWidgetListThatIsNotAListGivesNothing() {
        XCTAssertNil(WidgetItem.decodeList(Data("{}".utf8)))
        XCTAssertNil(WidgetItem.decodeList(Data("not json".utf8)))
        XCTAssertEqual(WidgetItem.decodeList(Data("[]".utf8))?.count, 0)
    }

    /// Regression: the stream kit (frame, saved layouts, scene timer) was all-or-nothing, so one
    /// layout that couldn't be read lost every saved layout and the frame settings with it.
    func testOneBadSavedLayoutCostsOnlyItself() throws {
        let good = SavedLayout(name: "Desk", studio: StudioSettings(), cam: nil, chat: nil, frame: FrameSettings())
        let goodJSON = String(decoding: try JSONEncoder().encode(good), as: UTF8.self)
        let kit = try decode(StreamKit.Stored.self, """
            {"frame":{"on":true,"label":"ON AIR"},"saved":[\(goodJSON),{"name":7}],"minutes":12}
            """)
        XCTAssertEqual(kit.saved.map(\.name), ["Desk"])
        XCTAssertTrue(kit.frame.on)
        XCTAssertEqual(kit.frame.label, "ON AIR")
        XCTAssertEqual(kit.frame.width, FrameSettings().width, "missing field keeps its default")
        XCTAssertEqual(kit.minutes, 12)
        XCTAssertNil(kit.title)
    }

    func testStreamKitSurvivesAnEmptyOrDamagedSave() throws {
        let empty = try decode(StreamKit.Stored.self, "{}")
        XCTAssertEqual(empty.frame, FrameSettings())
        XCTAssertEqual(empty.saved.count, 0)
        let damaged = try decode(StreamKit.Stored.self, #"{"frame":"none","saved":"none","minutes":"soon","title":"Back soon"}"#)
        XCTAssertEqual(damaged.frame, FrameSettings())
        XCTAssertEqual(damaged.saved.count, 0)
        XCTAssertEqual(damaged.title, "Back soon")
    }

    /// The panel and its help text both say 40 kinds; the dancing characters are added from their own card.
    func testFortyKindsCanBeAdded() {
        XCTAssertEqual(WidgetKind.addable.count, 40)
        XCTAssertFalse(WidgetKind.addable.contains(.chibi))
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
