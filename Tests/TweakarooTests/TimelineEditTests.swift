import XCTest
@testable import Tweakaroo

/// The video editor's timeline edits, counted in whole frames (30 a second here).
final class TimelineEditTests: XCTestCase {
    private func reel(_ sort: ReelSort, seconds: Double = 3) -> Reel {
        Reel(path: "/sample/clip", name: "clip", sort: sort, seconds: seconds, width: 1920, height: 1080, nativeRate: 30, hasSound: sort == .sound)
    }

    /// An empty project that knows one three-second moving picture (90 frames).
    private func project() -> (Cut, Reel) {
        let r = reel(.moving)
        var cut = Cut()
        cut.reels = [r]
        return (cut, r)
    }

    func testTrimsStopAtTheEndsOfTheSource() throws {
        var (cut, r) = project()
        let placed = cut.place(r, lane: 1, at: 30)
        let id = try XCTUnwrap(placed)
        cut.trimHead(id, to: 0)
        XCTAssertEqual(cut.strip(id)?.at, 30, "there is nothing before the source's first frame")
        cut.trimTail(id, to: 500)
        XCTAssertEqual(cut.strip(id)?.span, 90)
        cut.trimTail(id, to: -5)
        XCTAssertEqual(cut.strip(id)?.span, 1, "a trim never removes the strip")
    }

    func testTrimmingTheHeadMovesTheInPointWithIt() throws {
        var (cut, r) = project()
        let placed = cut.place(r, lane: 1, at: 0)
        let id = try XCTUnwrap(placed)
        cut.trimHead(id, to: 20)
        XCTAssertEqual(cut.strip(id)?.at, 20)
        XCTAssertEqual(cut.strip(id)?.from, 20)
        XCTAssertEqual(cut.strip(id)?.end, 90)
    }

    func testSlipStaysInsideTheSource() throws {
        var (cut, r) = project()
        let placed = cut.place(r, lane: 1, at: 0)
        let id = try XCTUnwrap(placed)
        cut.trimTail(id, to: 30)
        cut.slip(id, from: 500)
        XCTAssertEqual(cut.strip(id)?.from, 60)
        cut.slip(id, from: -5)
        XCTAssertEqual(cut.strip(id)?.from, 0)
        XCTAssertEqual(cut.strip(id)?.at, 0)
        XCTAssertEqual(cut.strip(id)?.span, 30)
    }

    func testAStillHasNoEndOfSource() throws {
        let still = reel(.still, seconds: 0)
        var cut = Cut()
        cut.reels = [still]
        let placed = cut.place(still, lane: 1, at: 0)
        let id = try XCTUnwrap(placed)
        XCTAssertEqual(cut.strip(id)?.span, 150, "stills start at five seconds")
        cut.trimTail(id, to: 1000)
        XCTAssertEqual(cut.strip(id)?.span, 1000)
    }

    func testMovingOntoAStripOverwritesOnlyTheOverlap() throws {
        var (cut, r) = project()
        cut.place(r, lane: 0, at: 0)
        let placed = cut.place(r, lane: 1, at: 0)
        let id = try XCTUnwrap(placed)
        cut.trimTail(id, to: 30)
        cut.move(id, toLane: 0, at: 30)
        XCTAssertEqual(cut.lanes[0].strips.map(\.at), [0, 30, 60])
        XCTAssertEqual(cut.lanes[0].strips.map(\.span), [30, 30, 30])
        XCTAssertEqual(cut.lanes[0].strips.map(\.from), [0, 0, 60])
        XCTAssertEqual(Set(cut.lanes[0].strips.map(\.id)).count, 3, "the two halves are separate strips")
        XCTAssertTrue(cut.lanes[1].strips.isEmpty)
    }

    func testAPictureCannotBeMovedToASoundLane() throws {
        var (cut, r) = project()
        let placed = cut.place(r, lane: 1, at: 0)
        let id = try XCTUnwrap(placed)
        let before = cut
        cut.move(id, toLane: 2, at: 10)
        cut.move(id, toLane: 9, at: 10)
        XCTAssertEqual(cut, before)
    }

    func testRippleDeleteOnOtherLanesNeverOverwrites() throws {
        var (cut, r) = project()
        let music = reel(.sound)
        cut.reels.append(music)
        let placed = cut.place(r, lane: 1, at: 0)
        let first = try XCTUnwrap(placed)
        cut.place(r, lane: 1, at: 90)
        cut.place(music, lane: 2, at: 90)
        cut.place(r, lane: 0, at: 45)                 // lies across the hole, so it stays put
        cut.rippleDelete([first], everyLane: true)
        XCTAssertEqual(cut.lanes[1].strips.map(\.at), [0])
        XCTAssertEqual(cut.lanes[2].strips.map(\.at), [0])
        XCTAssertEqual(cut.lanes[0].strips.map(\.at), [45])
    }

    func testLiftLeavesTheHole() throws {
        var (cut, r) = project()
        let placed = cut.place(r, lane: 1, at: 0)
        let first = try XCTUnwrap(placed)
        cut.place(r, lane: 1, at: 90)
        cut.lift([first])
        XCTAssertEqual(cut.lanes[1].strips.map(\.at), [90])
        XCTAssertEqual(cut.length, 180)
    }

    func testSplittingARampKeepsItContinuous() throws {
        var (cut, r) = project()
        cut.place(r, lane: 1, at: 0)
        cut.lanes[1].strips[0].look.warps = [Warp(kind: .twirl, amount: 0, rampTo: 1)]
        cut.split(at: 30)
        XCTAssertEqual(cut.lanes[1].strips.count, 2)
        let left = try XCTUnwrap(cut.lanes[1].strips.first?.look.warps.first)
        let right = try XCTUnwrap(cut.lanes[1].strips.last?.look.warps.first)
        XCTAssertEqual(left.amount, 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(left.rampTo), 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(right.amount, 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(right.rampTo), 1, accuracy: 1e-9)
    }

    func testOnlyMediaChangesAlterTheSkeleton() {
        var (cut, r) = project()
        cut.place(r, lane: 1, at: 0)
        var restyled = cut
        restyled.lanes[1].strips[0].look.zoom = 2
        XCTAssertNotEqual(restyled, cut)
        XCTAssertEqual(restyled.skeleton, cut.skeleton)
        restyled.lanes[1].strips[0].from = 5
        XCTAssertNotEqual(restyled.skeleton, cut.skeleton)
    }
}
