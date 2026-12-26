import XCTest
import AppKit
@testable import Tweakaroo

final class ColourMathTests: XCTestCase {
    private func assertRGB(_ c: RGB, _ r: Double, _ g: Double, _ b: Double, accuracy: Double = 1e-9,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.r, r, accuracy: accuracy, "red", file: file, line: line)
        XCTAssertEqual(c.g, g, accuracy: accuracy, "green", file: file, line: line)
        XCTAssertEqual(c.b, b, accuracy: accuracy, "blue", file: file, line: line)
    }

    func testMixEndpointsAndMidpoint() {
        let a = RGB(0.2, 0.4, 0.6), b = RGB(1.0, 0.0, 0.2)
        assertRGB(a.mix(b, 0), 0.2, 0.4, 0.6)
        assertRGB(a.mix(b, 1), 1.0, 0.0, 0.2)
        assertRGB(a.mix(b, 0.5), 0.6, 0.2, 0.4)
    }

    func testMixTowardsBlackAndWhite() {
        assertRGB(RGB(0.8, 0.4, 0.0).mix(.black, 0.5), 0.4, 0.2, 0.0)
        assertRGB(RGB.black.mix(.white, 0.25), 0.25, 0.25, 0.25)
    }

    func testHueGivesPrimaries() {
        assertRGB(RGB.hue(0), 1, 0, 0, accuracy: 0.01)
        assertRGB(RGB.hue(1.0 / 3.0), 0, 1, 0, accuracy: 0.01)
        assertRGB(RGB.hue(2.0 / 3.0), 0, 0, 1, accuracy: 0.01)
    }

    func testHueWrapsAround() {
        let a = RGB.hue(0.25), b = RGB.hue(1.25), c = RGB.hue(-0.75)
        assertRGB(b, a.r, a.g, a.b, accuracy: 0.001)
        assertRGB(c, a.r, a.g, a.b, accuracy: 0.001)
    }

    func testNSColorRoundTrip() {
        let c = RGB(0.2, 0.5, 0.8)
        assertRGB(RGB(c.ns), 0.2, 0.5, 0.8, accuracy: 0.001)
    }

    @MainActor
    func testHexFormatting() {
        XCTAssertEqual(PaletteW.hex(.black), "#000000")
        XCTAssertEqual(PaletteW.hex(.white), "#FFFFFF")
        // Rounded, not truncated (0.5 * 255 = 127.5 -> 0x80), and out-of-range channels are clamped.
        // Regression: truncation wrote #FF7F00 here, and could turn a parsed k/255 into k - 1.
        XCTAssertEqual(PaletteW.hex(RGB(1, 0.5, 0)), "#FF8000")
        XCTAssertEqual(PaletteW.hex(RGB(1.4, -0.2, 0.5)), "#FF0080")
    }

    @MainActor
    func testHexParsing() throws {
        let c = try XCTUnwrap(PaletteW.rgb("#FF8000"))
        assertRGB(c, 1, 128.0 / 255.0, 0)
        XCTAssertEqual(PaletteW.rgb("ff8000"), c)
    }

    @MainActor
    func testHexParsingRejectsBadInput() {
        XCTAssertNil(PaletteW.rgb(""))
        XCTAssertNil(PaletteW.rgb("#FFF"))
        XCTAssertNil(PaletteW.rgb("#GGGGGG"))
        XCTAssertNil(PaletteW.rgb("#FFFFFFFF"))
        // Regression: a sign used to pass, because Int(_:radix:) accepts one.
        XCTAssertNil(PaletteW.rgb("+12345"))
        XCTAssertNil(PaletteW.rgb("#-00001"))
    }

    @MainActor
    func testHexRoundTrip() throws {
        for text in ["#000000", "#123456", "#7F8081", "#ABCDEF", "#FFFFFF"] {
            XCTAssertEqual(PaletteW.hex(try XCTUnwrap(PaletteW.rgb(text))), text)
        }
    }
}
