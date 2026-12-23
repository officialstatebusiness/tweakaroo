import Foundation

// Lumina's model. Everything is counted in whole frames at the project's rate, so every edit lands on
// a frame boundary and there is no floating-point drift between what you see and what gets exported.
//
// Vocabulary (Lumina's own):
//   Reel  — a piece of media you brought in (a moving picture, a still, or a sound)
//   Strip — a stretch of a reel placed on the timeline
//   Lane  — a row of strips; picture lanes stack, sound lanes mix
//   Cut   — the whole project: its rate, size, reels and lanes
//   Step  — one undoable change, kept as the cut before and after (a cut is only metadata, so this is cheap)

enum ReelSort: String, Codable { case moving, still, sound }

struct Reel: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var name: String
    var sort: ReelSort
    /// Length of the source in seconds (stills: 0, meaning "as long as you like").
    var seconds: Double
    var width: Double
    var height: Double
    var nativeRate: Double
    var hasSound: Bool

    var url: URL { URL(fileURLWithPath: path) }

    /// The source's length in project frames (stills have no end).
    func frames(at rate: Int) -> Int? { sort == .still ? nil : max(1, Int((seconds * Double(rate)).rounded(.down))) }
}

/// One distortion on a strip. `rampTo`, when set, glides the amount from `amount` at the strip's first
/// frame to `rampTo` at its last.
struct Warp: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WarpKind
    var amount: Double = 0.5
    var rampTo: Double?

    func amount(atProgress t: Double) -> Double {
        guard let end = rampTo else { return amount }
        return amount + (end - amount) * min(1, max(0, t))
    }
}

/// How a strip looks, separate from where it sits. Changing a look never rebuilds playback; the
/// compositor reads looks live (see Knobs).
struct StripLook: Codable, Equatable {
    var warps: [Warp] = []
    var opacity = 1.0
    var zoom = 1.0
    var shiftX = 0.0
    var shiftY = 0.0
}

struct Strip: Codable, Identifiable, Equatable {
    var id = UUID()
    var reel: UUID
    /// First timeline frame it covers.
    var at: Int
    /// How many frames it covers.
    var span: Int
    /// Which source frame (at the project rate) plays at `at`.
    var from: Int
    var look = StripLook()

    var end: Int { at + span }
    func covers(_ f: Int) -> Bool { f >= at && f < end }
}

struct Lane: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var sound: Bool
    var strips: [Strip] = []
    var muted = false
    var hidden = false

    /// Strips kept in time order; every edit calls this before it finishes.
    mutating func settle() {
        strips.removeAll { $0.span <= 0 }
        strips.sort { $0.at < $1.at }
    }
}

struct Cut: Codable, Equatable {
    var name = "Untitled"
    var rate = 30
    var width = 1920
    var height = 1080
    var reels: [Reel] = []
    /// Picture lanes first (top of the list is the top layer), then sound lanes.
    var lanes: [Lane] = [Lane(name: "Picture 2", sound: false), Lane(name: "Picture 1", sound: false), Lane(name: "Sound 1", sound: true)]

    var length: Int { lanes.flatMap(\.strips).map(\.end).max() ?? 0 }

    func reel(_ id: UUID) -> Reel? { reels.first { $0.id == id } }

    /// The same cut with every look reset: two cuts with the same skeleton play the same media at the
    /// same times, so playback only needs rebuilding when the skeleton changes.
    var skeleton: Cut {
        var c = self
        for l in c.lanes.indices { for s in c.lanes[l].strips.indices { c.lanes[l].strips[s].look = StripLook() } }
        return c
    }

    func locate(_ id: UUID) -> (lane: Int, index: Int)? {
        for (l, lane) in lanes.enumerated() {
            if let i = lane.strips.firstIndex(where: { $0.id == id }) { return (l, i) }
        }
        return nil
    }

    func strip(_ id: UUID) -> Strip? { locate(id).map { lanes[$0.lane].strips[$0.index] } }
}

/// One undoable change.
struct Step {
    let label: String
    let before: Cut
    let after: Cut
    let when: Date
    /// Changes with the same key in quick succession (a slider drag) fold into one step.
    let key: String?
}

// MARK: - Edits (all frame-exact, written for Lumina)

extension Cut {
    /// Clears `range` on lane `l` for an incoming strip: strips wholly inside go, strips straddling it
    /// are cut in two, strips overlapping one side are shortened. `sparing` is left alone.
    mutating func carve(lane l: Int, _ range: Range<Int>, sparing: UUID? = nil) {
        var kept: [Strip] = []
        for s in lanes[l].strips {
            if s.id == sparing || s.end <= range.lowerBound || s.at >= range.upperBound { kept.append(s); continue }
            if s.at < range.lowerBound {                       // part before the hole survives
                var head = s
                head.span = range.lowerBound - s.at
                kept.append(head)
            }
            if s.end > range.upperBound {                       // part after the hole survives
                var tail = s
                tail.id = s.at < range.lowerBound ? UUID() : s.id
                let cutoff = range.upperBound - s.at
                tail.at = range.upperBound
                tail.from = s.from + cutoff
                tail.span = s.span - cutoff
                kept.append(tail)
            }
        }
        lanes[l].strips = kept
        lanes[l].settle()
    }

    /// Cuts the given strips (or, if none are given, every strip under the frame) in two at `frame`.
    /// Returns the ids of the new right-hand pieces.
    @discardableResult
    mutating func split(at frame: Int, only ids: Set<UUID> = []) -> [UUID] {
        var made: [UUID] = []
        for l in lanes.indices {
            var out: [Strip] = []
            for s in lanes[l].strips {
                guard s.covers(frame), frame > s.at, ids.isEmpty || ids.contains(s.id) else { out.append(s); continue }
                var left = s, right = s
                left.span = frame - s.at
                right.id = UUID()
                right.at = frame
                right.from = s.from + left.span
                right.span = s.span - left.span
                // A ramp is split where it is, so the two halves still glide as one.
                let cutPoint = Double(left.span) / Double(s.span)
                for w in s.look.warps.indices where s.look.warps[w].rampTo != nil {
                    let mid = s.look.warps[w].amount(atProgress: cutPoint)
                    left.look.warps[w].rampTo = mid
                    right.look.warps[w].amount = mid
                }
                out += [left, right]
                made.append(right.id)
            }
            lanes[l].strips = out
            lanes[l].settle()
        }
        return made
    }

    /// Removes strips and closes the holes they leave. On their own lane, everything after a removed
    /// strip slides left by its length. With `everyLane`, other lanes slide too, but only where the
    /// hole is empty on that lane (so nothing there gets overwritten or cut).
    mutating func rippleDelete(_ ids: Set<UUID>, everyLane: Bool) {
        // Work from the latest hole backwards, so earlier holes keep their positions while we shift.
        var holes: [(lane: Int, range: Range<Int>)] = []
        for (l, lane) in lanes.enumerated() {
            for s in lane.strips where ids.contains(s.id) { holes.append((l, s.at..<s.end)) }
        }
        holes.sort { $0.range.lowerBound > $1.range.lowerBound }
        for l in lanes.indices { lanes[l].strips.removeAll { ids.contains($0.id) } }
        for hole in holes {
            let width = hole.range.count
            for l in lanes.indices {
                let isOwn = l == hole.lane
                guard isOwn || everyLane else { continue }
                if !isOwn && lanes[l].strips.contains(where: { $0.at < hole.range.upperBound && $0.end > hole.range.lowerBound }) { continue }
                for i in lanes[l].strips.indices where lanes[l].strips[i].at >= hole.range.upperBound {
                    lanes[l].strips[i].at -= width
                }
            }
        }
        for l in lanes.indices { lanes[l].settle() }
    }

    /// Removes strips and leaves their holes (a "lift").
    mutating func lift(_ ids: Set<UUID>) {
        for l in lanes.indices { lanes[l].strips.removeAll { ids.contains($0.id) } }
    }

    /// Moves a strip to `lane` starting at `at`, overwriting whatever it lands on.
    mutating func move(_ id: UUID, toLane target: Int, at: Int) {
        guard let (l, i) = locate(id), lanes.indices.contains(target), lanes[target].sound == lanes[l].sound else { return }
        var s = lanes[l].strips.remove(at: i)
        s.at = max(0, at)
        carve(lane: target, s.at..<s.end)
        lanes[target].strips.append(s)
        lanes[target].settle()
    }

    /// Drags a strip's first frame to `newAt`, keeping its last frame where it was. The source in-point
    /// follows.
    mutating func trimHead(_ id: UUID, to newAt: Int) {
        guard let (l, i) = locate(id) else { return }
        var s = lanes[l].strips[i]
        // Stops at the strip before it on the lane (trims never overwrite) and at the source's frame 0.
        let previousEnd = lanes[l].strips.filter { $0.id != id && $0.end <= s.at }.map(\.end).max() ?? 0
        var target = min(max(previousEnd, newAt), s.end - 1)
        if s.reelLength(in: self) != nil { target = max(target, s.at - s.from) }
        let delta = target - s.at
        s.at = target; s.from += delta; s.span -= delta
        lanes[l].strips[i] = s
    }

    /// Drags a strip's end to `newEnd`, stopping at the next strip on the lane and at the source's end.
    mutating func trimTail(_ id: UUID, to newEnd: Int) {
        guard let (l, i) = locate(id) else { return }
        var s = lanes[l].strips[i]
        let nextStart = lanes[l].strips.filter { $0.id != id && $0.at >= s.end }.map(\.at).min() ?? Int.max
        var end = min(max(s.at + 1, newEnd), nextStart)
        if let max = s.reelLength(in: self) { end = min(end, s.at + (max - s.from)) }
        s.span = end - s.at
        lanes[l].strips[i] = s
    }

    /// Slides the source under a strip without moving the strip (which part of the clip shows).
    mutating func slip(_ id: UUID, from newFrom: Int) {
        guard let (l, i) = locate(id) else { return }
        var s = lanes[l].strips[i]
        let limit = s.reelLength(in: self).map { $0 - s.span } ?? Int.max
        s.from = min(max(0, newFrom), max(0, limit))
        lanes[l].strips[i] = s
    }

    /// Places a whole reel on a lane at `at` (or at the end of that lane), overwriting what's there.
    @discardableResult
    mutating func place(_ reel: Reel, lane l: Int, at: Int?) -> UUID? {
        guard lanes.indices.contains(l) else { return nil }
        let wantsSound = reel.sort == .sound
        guard lanes[l].sound == wantsSound else { return nil }
        let start = at ?? (lanes[l].strips.map(\.end).max() ?? 0)
        let span = reel.frames(at: rate) ?? rate * 5                   // stills start at five seconds
        let s = Strip(reel: reel.id, at: max(0, start), span: span, from: 0)
        carve(lane: l, s.at..<s.end)
        lanes[l].strips.append(s)
        lanes[l].settle()
        return s.id
    }

    /// Every strip edge and the playhead, for snapping.
    func edges(except: UUID?) -> [Int] {
        var out: [Int] = [0]
        for lane in lanes { for s in lane.strips where s.id != except { out += [s.at, s.end] } }
        return out
    }
}

extension Strip {
    func reelLength(in cut: Cut) -> Int? { cut.reel(reel)?.frames(at: cut.rate) }
}

// MARK: - Time display

enum Timecode {
    static func text(_ frame: Int, rate: Int) -> String {
        let f = max(0, frame)
        let secs = f / rate
        return String(format: "%02d:%02d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60, f % rate)
    }
}
