import Foundation

// Everything here runs locally and is deterministic: no model, no network.
// Every score is relative to the account's own history, because raw views
// can't be compared across accounts, platforms or post ages.

// MARK: - Sentiment
// A small lexicon meant to notice a comment stream changing tone, not to
// judge one comment. A negator flips the next three words, an intensifier
// boosts the next one, and the sum is squashed into -1...1.
enum KTone {
    static let pos: [String: Double] = ["love": 2, "loved": 2, "loving": 2, "amazing": 2, "awesome": 2, "great": 1.5, "good": 1, "nice": 1, "beautiful": 2,
        "perfect": 2, "best": 1.5, "thanks": 1.5, "thank": 1.5, "helpful": 2, "helped": 1.5, "useful": 1.5, "brilliant": 2, "excellent": 2, "cool": 1,
        "wow": 1.5, "fun": 1, "favorite": 1.5, "favourite": 1.5, "incredible": 2, "inspiring": 2, "saved": 1, "works": 1, "worked": 1, "easy": 1, "clear": 1,
        "fantastic": 2, "legend": 1.5, "gorgeous": 2, "obsessed": 1.5, "wholesome": 1.5, "underrated": 1, "recommend": 1.5, "glad": 1, "happy": 1.5, "enjoy": 1.5, "enjoyed": 1.5]
    static let neg: [String: Double] = ["hate": -2, "hated": -2, "bad": -1.5, "terrible": -2, "awful": -2, "worst": -2, "boring": -1.5, "useless": -2, "fake": -2,
        "scam": -2.5, "clickbait": -2, "wrong": -1.5, "annoying": -1.5, "cringe": -1.5, "disappointed": -2, "disappointing": -2, "waste": -2, "stupid": -2,
        "trash": -2, "ugly": -1.5, "broke": -1.5, "broken": -1.5, "unfollow": -2, "unfollowed": -2, "misleading": -2, "lies": -2, "lied": -2, "poor": -1.5,
        "ruined": -2, "sad": -1, "confusing": -1.5, "confused": -1, "problem": -1, "issue": -1, "refund": -1.5, "dangerous": -2, "mess": -1.5, "overpriced": -1.5, "meh": -1]
    static let negators: Set<String> = ["not", "no", "never", "dont", "isnt", "wasnt", "didnt", "cant", "wont", "nothing", "hardly"]
    static let boost: Set<String> = ["very", "so", "really", "super", "extremely", "totally", "absolutely"]

    static func score(_ text: String) -> Double {
        // Phone keyboards type a curly apostrophe; "don’t" must still read as a negation.
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        var sum = 0.0, flip = 0, mult = 1.0
        let rx = try! NSRegularExpression(pattern: "[a-z']+")
        for m in rx.matches(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
            let w = String(lower[Range(m.range, in: lower)!]).replacingOccurrences(of: "'", with: "")
            if negators.contains(w) { flip = 3; continue }
            if boost.contains(w) { mult = 1.5; continue }
            let v = pos[w] ?? neg[w] ?? 0
            if v != 0 { sum += (flip > 0 ? -0.7 : 1) * v * mult }
            mult = 1
            if flip > 0 { flip -= 1 }
        }
        for e in ["❤", "😍", "🥰", "😊", "👏", "🙌", "💯", "🔥", "✨", "😂", "🤩", "👍", "💕", "😁"] where lower.contains(e) { sum += 1 }
        for e in ["😡", "🤬", "👎", "🤮", "😒", "🙄", "😤", "😞", "💔"] where lower.contains(e) { sum -= 1.5 }
        if text.contains("!!") && sum != 0 { sum *= 1.2 }
        return tanh(sum / 2.5)
    }

    static func isQuestion(_ t: String) -> Bool {
        t.contains("?") || t.trimmingCharacters(in: .whitespaces).range(of: #"^(?i)(how|what|where|which|why|when|can|could|do|does|is|are|will|would)\b"#, options: .regularExpression) != nil
    }
}

// MARK: - Signals

struct KSignal {
    var postId: String, accountId: String, platform: KPlatform, handle: String, kind: String, title: String, caption: String, publishedAt: String
    var durationS: Double?, rootId: String?
    var ageH: Double, views: Int?, interactions: Int?, depth: Double?, lift: Double?, depthLift: Double?, velocity: Double?, accel: Double?, traction: Int?
    var name: String { title.isEmpty ? String(caption.split(separator: "\n").first?.prefix(80) ?? "(untitled)") : title }
}

struct KPt { var t: Double; var views: Int?; var likes: Int?; var comments: Int?; var shares: Int?; var saves: Int? }

// One in-memory snapshot of posts and readings feeds every intelligence
// view. It's rebuilt only after data changes, and takes milliseconds.
final class KSnapshot {
    let now: Double
    var signals: [String: KSignal] = [:]
    var readings: [String: [KPt]] = [:]

    // lift = views now ÷ this account's typical views at the same age. The
    // typical curve is the median at fixed age checkpoints, interpolated on a
    // log scale; accounts without enough history fall back to an age cohort.
    // Each account is re-centred so its median post is exactly ×1.0.
    // depth = weighted interactions per view (like 1, comment 3, share 4,
    // save 3); traction = 100·σ(1.6·(0.6·log₂lift + 0.25·log₂depthLift +
    // 0.15·log₂accel)), with momentum only counting in a post's first two weeks.
    init(_ db: KDB, now: Date = Date()) {
        self.now = now.timeIntervalSince1970
        let posts = db.rows("SELECT p.id, p.account_id, a.platform, a.handle, p.kind, p.title, p.caption, p.published_at, p.duration_s, p.root_id FROM post p JOIN account a ON a.id=p.account_id")
        for r in db.rows("SELECT post_id, observed_at, views, likes, comments, shares, saves FROM metric_reading ORDER BY post_id, observed_at") {
            readings[r.s("post_id"), default: []].append(KPt(t: KT.secs(r.s("observed_at")), views: r.oi("views"), likes: r.oi("likes"), comments: r.oi("comments"), shares: r.oi("shares"), saves: r.oi("saves")))
        }
        let checkpoints: [Double] = [3, 6, 12, 24, 48, 72, 168, 336, 720, 2160].map { $0 * KT.hour }
        let clamp = { (x: Double?) -> Double in guard let x, x > 0 else { return 0 }; return max(-3, min(3, log2(x))) }

        for (_, list) in Dictionary(grouping: posts, by: { $0.s("account_id") }) {
            var curve: [(Double, Double)] = []
            for cp in checkpoints {
                let vals = list.compactMap { p in Self.viewsAt(readings[p.s("id")] ?? [], pub: KT.secs(p.s("published_at")), t: KT.secs(p.s("published_at")) + cp) }
                if vals.count >= 3, let m = kMedian(vals), m > 0 { curve.append((cp, m)) }
            }
            var cohort: [(Double, Double)] = []
            for p in list { if let last = (readings[p.s("id")] ?? []).last(where: { $0.views != nil }) { cohort.append((max(KT.hour, last.t - KT.secs(p.s("published_at"))), Double(last.views!))) } }
            func baseline(_ age: Double, _ own: Double?) -> Double? {
                if curve.count >= 2 {
                    if age <= curve[0].0 { return curve[0].1 * max(age, KT.hour) / curve[0].0 }
                    if age >= curve.last!.0 { return curve.last!.1 }
                    for i in 0..<(curve.count - 1) where age >= curve[i].0 && age <= curve[i + 1].0 {
                        let f = log(age / curve[i].0) / log(curve[i + 1].0 / curve[i].0)
                        return exp(log(max(curve[i].1, 1)) + f * (log(max(curve[i + 1].1, 1)) - log(max(curve[i].1, 1))))
                    }
                }
                var peers = cohort.filter { $0.0 >= age / 2 && $0.0 <= age * 2 }.map(\.1)
                if let own, let i = peers.firstIndex(of: own) { peers.remove(at: i) }
                return peers.count >= 3 ? kMedian(peers) : nil
            }
            var part: [KSignal] = []
            var depths: [Double] = []
            for p in list {
                let pts = (readings[p.s("id")] ?? []).filter { $0.views != nil }
                let pub = KT.secs(p.s("published_at"))
                let last = pts.last
                let views = last?.views
                let inter = last.map { ($0.likes ?? 0) + ($0.comments ?? 0) + ($0.shares ?? 0) + ($0.saves ?? 0) }
                var depth: Double?
                if let l = last, let v = views, v >= 50 { depth = Double((l.likes ?? 0) + 3 * (l.comments ?? 0) + 4 * (l.shares ?? 0) + 3 * (l.saves ?? 0)) / Double(v); depths.append(depth!) }
                let base = last.flatMap { baseline(max(KT.hour, $0.t - pub), views.map(Double.init)) }
                var vel: Double?, acc: Double?
                if pts.count >= 2, let L = pts.last {
                    var i = pts.count - 2
                    while i >= 0 && L.t - pts[i].t < 1800 { i -= 1 }
                    if i >= 0 {
                        vel = Double(L.views! - pts[i].views!) / ((L.t - pts[i].t) / KT.hour)
                        var j = i - 1
                        while j >= 0 && pts[i].t - pts[j].t < 1800 { j -= 1 }
                        let prior: Double? = j >= 0 ? Double(pts[i].views! - pts[j].views!) / ((pts[i].t - pts[j].t) / KT.hour)
                            : (pts[i].t - pub <= 2 * KT.day ? Double(pts[i].views!) / max(1, (pts[i].t - pub) / KT.hour) : nil)
                        if let prior, prior > 0 { acc = vel! / prior }
                    }
                }
                part.append(KSignal(postId: p.s("id"), accountId: p.s("account_id"), platform: KPlatform(rawValue: p.s("platform")) ?? .other, handle: p.s("handle"),
                                    kind: p.s("kind"), title: p.s("title"), caption: p.s("caption"), publishedAt: p.s("published_at"), durationS: p.od("duration_s"),
                                    rootId: p.os("root_id"), ageH: (self.now - pub) / KT.hour, views: views, interactions: inter, depth: depth,
                                    lift: (views != nil && base != nil && base! > 0) ? Double(views!) / base! : nil, depthLift: nil, velocity: vel, accel: acc, traction: nil))
            }
            let medDepth = kMedian(depths)
            if let medLift = kMedian(part.compactMap { $0.lift.flatMap { $0 > 0 ? $0 : nil } }), medLift > 0 {
                for i in part.indices { part[i].lift = part[i].lift.map { $0 / medLift } }
            }
            for var s in part {
                s.depthLift = (s.depth != nil && medDepth != nil && medDepth! > 0) ? s.depth! / medDepth! : nil
                if let l = s.lift {
                    let momentum = s.ageH < 14 * 24 ? clamp(s.accel) : 0
                    let z = 0.6 * clamp(l) + 0.25 * clamp(s.depthLift) + 0.15 * momentum
                    s.traction = Int((100 / (1 + exp(-1.6 * z))).rounded())
                }
                signals[s.postId] = s
            }
        }
    }

    static func viewsAt(_ pts: [KPt], pub: Double, t: Double) -> Double? {
        let v = pts.filter { $0.views != nil }
        guard let first = v.first, let last = v.last, t <= last.t else { return nil }
        if t < first.t {
            guard first.t - pub <= 2 * KT.day, t >= pub else { return nil }
            return Double(first.views!) * (t - pub) / max(1, first.t - pub)
        }
        for i in 0..<(v.count - 1) where t >= v[i].t && t <= v[i + 1].t {
            let f = (t - v[i].t) / max(1, v[i + 1].t - v[i].t)
            return Double(v[i].views!) + f * Double(v[i + 1].views! - v[i].views!)
        }
        return Double(last.views!)
    }
}

// MARK: - Signals worth a look (anomalies)

struct KAlert: Identifiable { var id: String; var kind: String; var severity: Int; var at: String; var accountId: String; var handle: String; var postId: String?; var title: String; var detail: String }

enum KAnomalies {
    // Everything is judged against its own past with the median and the
    // median absolute deviation, so one earlier spike can't hide the next.
    static func detect(_ db: KDB, _ s: KSnapshot) -> [KAlert] {
        var out: [KAlert] = []
        let since = s.now - 14 * KT.day
        func mad(_ xs: [Double]) -> (Double, Double) { let m = kMedian(xs) ?? 0; return (m, kMedian(xs.map { abs($0 - m) }) ?? 0) }
        for sig in s.signals.values {
            let pts = (s.readings[sig.postId] ?? []).filter { $0.views != nil }
            let pub = KT.secs(sig.publishedAt)
            var steps: [(t: Double, rate: Double, dv: Int, dl: Int, dc: Int, dt: Double)] = []
            for i in 1..<max(1, pts.count) {
                var j = i - 1
                while j >= 0 && pts[i].t - pts[j].t < 1800 { j -= 1 }
                guard j >= 0 else { continue }
                let dt = (pts[i].t - pts[j].t) / KT.hour
                let dv = pts[i].views! - pts[j].views!
                steps.append((pts[i].t, Double(dv) / dt, dv, (pts[i].likes ?? 0) - (pts[j].likes ?? 0), (pts[i].comments ?? 0) - (pts[j].comments ?? 0), dt))
            }
            guard steps.count >= 3, let latest = steps.last, latest.t >= since else { continue }
            let hist = steps.dropLast().filter { $0.t - pub > 2 * KT.day }
            if latest.t - pub > 2 * KT.day && hist.count >= 2 {
                let (m, d) = mad(hist.map(\.rate))
                let bar = max(m * 3, m + 6 * d, 20)
                if latest.rate > bar && latest.dv >= 200 {
                    out.append(KAlert(id: "sw:\(sig.postId)", kind: "second_wind", severity: latest.rate > bar * 3 ? 3 : 2, at: KT.iso(latest.t), accountId: sig.accountId, handle: sig.handle, postId: sig.postId,
                                      title: "Second wind: \(sig.name)", detail: "\(Int(latest.rate)) views/h now vs a usual \(Int(m))/h for this post (\(Int(sig.ageH / 24)) days old)."))
                }
            }
            if let last = pts.last, let v = last.views, v > 0 {
                let life = Double(last.likes ?? 0) / Double(v)
                let stepRate = latest.dv > 0 ? Double(latest.dl) / Double(latest.dv) : .infinity
                if life > 0 && latest.dl >= 30 && stepRate > life * 4 {
                    out.append(KAlert(id: "ls:\(sig.postId)", kind: "like_spike", severity: stepRate > life * 10 ? 3 : 2, at: KT.iso(latest.t), accountId: sig.accountId, handle: sig.handle, postId: sig.postId,
                                      title: "Likes outpacing views: \(sig.name)",
                                      detail: "+\(latest.dl) likes on +\(max(0, latest.dv)) views in \(Int(latest.dt)) h. Normal for this post is \(String(format: "%.1f", life * 100)) likes per 100 views. Could be bought or bot likes."))
                }
            }
            let cHist = hist.map { Double($0.dc) / $0.dt }
            if cHist.count >= 2 && latest.dc >= 15 {
                let (m, d) = mad(cHist)
                if Double(latest.dc) / latest.dt > max(m * 4, m + 6 * d, 2) {
                    out.append(KAlert(id: "cb:\(sig.postId)", kind: "comment_burst", severity: 1, at: KT.iso(latest.t), accountId: sig.accountId, handle: sig.handle, postId: sig.postId,
                                      title: "Comment burst: \(sig.name)", detail: "+\(latest.dc) comments in \(Int(latest.dt)) h, well above this post's usual pace."))
                }
            }
        }
        // Follower jumps, judged by whether views rose with them.
        func viewsGained(_ acc: String, _ t0: Double, _ t1: Double) -> Int {
            var g = 0
            for sig in s.signals.values where sig.accountId == acc {
                let pts = (s.readings[sig.postId] ?? []).filter { $0.views != nil }
                guard let after = pts.last(where: { $0.t <= t1 }) else { continue }
                let before = pts.last(where: { $0.t <= t0 })
                g += after.views! - (before?.views ?? (KT.secs(sig.publishedAt) >= t0 ? 0 : after.views!))
            }
            return g
        }
        let accounts = db.rows("SELECT id, handle FROM account")
        for a in accounts {
            let rows = db.rows("SELECT observed_at, followers FROM profile_reading WHERE account_id=? AND followers IS NOT NULL ORDER BY observed_at", a.s("id")).map { (KT.secs($0.s("observed_at")), $0.i("followers")) }
            var daily: [(t: Double, d: Double, dt: Double)] = []
            for i in 1..<max(1, rows.count) { let dt = (rows[i].0 - rows[i - 1].0) / KT.day; if dt >= 0.5 { daily.append((rows[i].0, Double(rows[i].1 - rows[i - 1].1) / dt, dt)) } }
            guard daily.count >= 8 else { continue }
            let (m, d) = mad(daily.dropLast().map(\.d))
            let totalV = viewsGained(a.s("id"), rows.first!.0, rows.last!.0)
            let typical = totalV > 0 ? Double(rows.last!.1 - rows.first!.1) / Double(totalV) : nil
            for day in daily where day.t >= since && day.d > m + max(6 * d, abs(m) * 2, 10) {
                let v = viewsGained(a.s("id"), day.t - day.dt * KT.day, day.t)
                let per = v > 0 ? day.d * day.dt / Double(v) : .infinity
                let thin = typical != nil && per > typical! * 4
                out.append(KAlert(id: "fj:\(a.s("id")):\(day.t)", kind: "follower_jump", severity: thin ? 3 : 1, at: KT.iso(day.t), accountId: a.s("id"), handle: a.s("handle"), postId: nil,
                                  title: thin ? "Follower jump without matching views: \(a.s("handle"))" : "Follower jump: \(a.s("handle"))",
                                  detail: "+\(Int(day.d * day.dt)) followers in a day vs a usual \(Int(m))/day." + (thin ? " Only \(v) new views in that time, so many of these may be low-quality or automated follows." : " Views rose with it, so it looks organic.")))
            }
        }
        // Tone shift: last 7 days vs the 28 before.
        let cmts = db.rows("SELECT account_id, body, published_at FROM comment WHERE by_owner=0 AND published_at >= ?", KT.iso(s.now - 35 * KT.day))
        for a in accounts {
            let mine = cmts.filter { $0.s("account_id") == a.s("id") }
            let recent = mine.filter { KT.secs($0.s("published_at")) >= s.now - 7 * KT.day }.map { ($0.s("body"), KTone.score($0.s("body"))) }
            let before = mine.filter { KT.secs($0.s("published_at")) < s.now - 7 * KT.day }.map { KTone.score($0.s("body")) }
            guard recent.count >= 8, before.count >= 8 else { continue }
            let mR = recent.map(\.1).reduce(0, +) / Double(recent.count), mB = before.reduce(0, +) / Double(before.count)
            guard abs(mR - mB) >= 0.25 else { continue }
            let worse = mR < mB
            let ex = recent.filter { worse ? $0.1 < -0.2 : $0.1 > 0.2 }.prefix(2).map { "“\($0.0.prefix(70))”" }.joined(separator: " ")
            out.append(KAlert(id: "ts:\(a.s("id"))", kind: "tone_shift", severity: worse ? 2 : 1, at: KT.iso(s.now), accountId: a.s("id"), handle: a.s("handle"), postId: nil,
                              title: "Comment tone turned more \(worse ? "negative" : "positive"): \(a.s("handle"))",
                              detail: String(format: "Average tone %.2f over the last 7 days vs %.2f before (scale −1 to +1, %d recent comments). ", mR, mB, recent.count) + ex))
        }
        return out.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : $0.at > $1.at }
    }
}

// MARK: - Performance map
// Readable facets instead of opaque clusters. Each group scores the mean
// log-lift of its posts with a prior worth three typical posts, so a couple
// of lucky posts can't make a whole category look golden.

struct KBucket: Identifiable { var bucket: String; var n: Int; var lift: Double; var depthLift: Double?; var examples: [String]; var id: String { bucket } }
struct KFacet: Identifiable { var facet: String; var label: String; var buckets: [KBucket]; var id: String { facet } }

enum KFacets {
    static let bands: [(Int, Int, String)] = [(0, 6, "Night 00–06"), (6, 10, "Morning 06–10"), (10, 14, "Midday 10–14"), (14, 18, "Afternoon 14–18"), (18, 22, "Evening 18–22"), (22, 24, "Late 22–24")]
    static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let weekdayNames = ["Sun": "Sunday", "Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday", "Fri": "Friday", "Sat": "Saturday"]

    static func band(_ iso: String) -> String { let h = Calendar.current.component(.hour, from: KT.parse(iso) ?? Date()); return bands.first { h >= $0.0 && h < $0.1 }!.2 }
    static func weekday(_ iso: String) -> String { weekdays[Calendar.current.component(.weekday, from: KT.parse(iso) ?? Date()) - 1] }
    static func tags(_ t: String) -> Int { (try! NSRegularExpression(pattern: #"#[\p{L}\p{N}_]+"#)).numberOfMatches(in: t, range: NSRange(t.startIndex..., in: t)) }
    static func length(_ s: Double?) -> String? {
        guard let s else { return nil }
        return s <= 15 ? "≤15 s" : s <= 30 ? "16–30 s" : s <= 60 ? "31–60 s" : s <= 180 ? "1–3 min" : s <= 600 ? "3–10 min" : "10 min+"
    }

    static func score(_ g: [KSignal]) -> (Double, Double?) {
        let logs = g.map { max(-4, min(4, log2($0.lift!))) }
        let d = g.compactMap { $0.depthLift }.map { log2(max(0.01, $0)) }
        return (pow(2, logs.reduce(0, +) / Double(g.count + 3)), d.isEmpty ? nil : pow(2, d.reduce(0, +) / Double(d.count + 3)))
    }

    static func map(_ s: KSnapshot, account: String? = nil) -> [KFacet] {
        let pool = s.signals.values.filter { ($0.lift ?? 0) > 0 && (account == nil || $0.accountId == account) }
        func facet(_ key: String, _ label: String, _ order: [String]?, _ pick: (KSignal) -> String?) -> KFacet {
            let groups = Dictionary(grouping: pool.compactMap { p in pick(p).map { ($0, p) } }, by: \.0).mapValues { $0.map(\.1) }
            var b = groups.map { k, g -> KBucket in let (l, d) = score(g); return KBucket(bucket: k, n: g.count, lift: l, depthLift: d, examples: g.sorted { $0.lift! > $1.lift! }.prefix(2).map(\.name)) }
            if let order { b.sort { (order.firstIndex(of: $0.bucket) ?? 99) < (order.firstIndex(of: $1.bucket) ?? 99) } } else { b.sort { $0.lift > $1.lift } }
            return KFacet(facet: key, label: label, buckets: b)
        }
        // Topic words: shared by 3+ posts, excluding each account's template
        // words (in over 30 % of its posts); words always found together merge.
        var per: [String: (n: Int, f: [String: Int])] = [:]
        for p in pool { var e = per[p.accountId] ?? (0, [:]); e.n += 1; for w in Set(KEcho.words(p.title, p.caption)) { e.f[w, default: 0] += 1 }; per[p.accountId] = e }
        var template = Set<String>()
        for e in per.values where e.n >= 6 { for (w, c) in e.f where Double(c) / Double(e.n) > 0.3 { template.insert(w) } }
        var wordPosts: [String: [KSignal]] = [:]
        for p in pool { for w in Set(KEcho.words(p.title, p.caption)) where !template.contains(w) { wordPosts[w, default: []].append(p) } }
        var merged: [String: ([String], [KSignal])] = [:]
        for (w, g) in wordPosts.sorted(by: { $0.key < $1.key }) where g.count >= 3 && Double(g.count) <= Double(pool.count) * 0.35 {
            let key = g.map(\.postId).sorted().joined(separator: ",")
            if merged[key] != nil { merged[key]!.0.append(w) } else { merged[key] = ([w], g) }
        }
        let topics = merged.values.map { ws, g -> KBucket in let (l, d) = score(g); return KBucket(bucket: ws.prefix(3).joined(separator: " · "), n: g.count, lift: l, depthLift: d, examples: g.sorted { $0.lift! > $1.lift! }.prefix(2).map(\.name)) }
            .sorted { abs(log2($0.lift)) > abs(log2($1.lift)) }.prefix(10).sorted { $0.lift > $1.lift }
        return [
            facet("format", "Format", nil) { $0.kind },
            facet("length", "Length", ["≤15 s", "16–30 s", "31–60 s", "1–3 min", "3–10 min", "10 min+"]) { length($0.durationS) },
            facet("time", "Posting time (local)", bands.map(\.2)) { band($0.publishedAt) },
            facet("weekday", "Weekday", weekdays) { weekday($0.publishedAt) },
            facet("caption", "Caption length", ["≤50 chars", "51–150 chars", "151–400 chars", "400+ chars"]) { let n = ($0.caption.isEmpty ? $0.title : $0.caption).count; return n <= 50 ? "≤50 chars" : n <= 150 ? "51–150 chars" : n <= 400 ? "151–400 chars" : "400+ chars" },
            facet("hashtags", "Hashtags", ["none", "1–3", "4–8", "9+"]) { let n = tags("\($0.title) \($0.caption)"); return n == 0 ? "none" : n <= 3 ? "1–3" : n <= 8 ? "4–8" : "9+" },
            KFacet(facet: "topic", label: "Topic words", buckets: Array(topics)),
        ].filter { !$0.buckets.isEmpty }
    }
}

// MARK: - Suggested actions (only from the user's own history)

struct KSuggestion: Identifiable { var id: String; var kind: String; var title: String; var detail: String; var postId: String?; var strength: Double }

enum KSuggest {
    static func activity(_ db: KDB, _ acc: String, band: String) -> Double? {
        let hours = db.rows("SELECT bucket, share FROM audience_slice WHERE account_id=?1 AND dimension='hour' AND window_end=(SELECT MAX(window_end) FROM audience_slice WHERE account_id=?1 AND dimension='hour')", acc)
        guard !hours.isEmpty, let b = KFacets.bands.first(where: { $0.2 == band }) else { return nil }
        let share = hours.filter { (Int($0.s("bucket")) ?? -1) >= b.0 && (Int($0.s("bucket")) ?? -1) < b.1 }.reduce(0) { $0 + $1.d("share") }
        return share / (Double(b.1 - b.0) / 24)
    }

    static func make(_ db: KDB, _ s: KSnapshot) -> [KSuggestion] {
        var out: [KSuggestion] = []
        let accounts = db.rows("SELECT id, platform, handle FROM account")
        for a in accounts where s.signals.values.filter({ $0.accountId == a.s("id") && $0.lift != nil }).count >= 8 {
            let map = KFacets.map(s, account: a.s("id"))
            func get(_ f: String) -> [KBucket] { map.first { $0.facet == f }?.buckets ?? [] }
            let times = get("time").filter { $0.n >= 3 }.map { b -> (KBucket, Double?, Double) in
                let act = activity(db, a.s("id"), band: b.bucket); return (b, act, log2(b.lift) + (act.map { 0.5 * log2($0) } ?? 0))
            }.sorted { $0.2 > $1.2 }
            let days = get("weekday").filter { $0.n >= 3 }.sorted { $0.lift > $1.lift }
            if times.count >= 2, times[0].2 > 0.15 {
                let t = times[0]; let day = days.first.flatMap { $0.lift > 1.1 ? $0 : nil }
                let window = t.0.bucket.split(separator: " ").last.map(String.init) ?? ""
                out.append(KSuggestion(id: "time:\(a.s("id"))", kind: "timing",
                    title: "\(a.s("handle")): post \(day.map { "on \(KFacets.weekdayNames[$0.bucket]!)s, " } ?? "")\(t.0.bucket.lowercased())",
                    detail: "Posts published \(window) reached ×\(String(format: "%.2f", t.0.lift)) your usual views (\(t.0.n) posts)" +
                        (t.1.map { ", and your audience is \($0 >= 1 ? String(format: "%.1f× more", $0) : "less") active then than average" } ?? "") +
                        (day.map { ". \(KFacets.weekdayNames[$0.bucket]!) posts: ×\(String(format: "%.2f", $0.lift)) (\($0.n))." } ?? ".") +
                        " Weakest window: \(times.last!.0.bucket) (×\(String(format: "%.2f", times.last!.0.lift))).", postId: nil, strength: t.2))
            }
            for (f, label) in [("format", "posts"), ("length", "clips")] {
                let bs = get(f).filter { $0.n >= 3 }.sorted { $0.lift > $1.lift }
                guard bs.count >= 2, bs[0].lift >= 1.1, bs[0].lift / bs.last!.lift >= 1.3 else { continue }
                out.append(KSuggestion(id: "\(f):\(a.s("id"))", kind: "format", title: "\(a.s("handle")): lean into \(bs[0].bucket) \(label)",
                    detail: "\(bs[0].bucket.prefix(1).uppercased() + bs[0].bucket.dropFirst()) \(label) average ×\(String(format: "%.2f", bs[0].lift)) your usual views (\(bs[0].n) posts, e.g. “\(bs[0].examples.first ?? "")”); \(bs.last!.bucket) only ×\(String(format: "%.2f", bs.last!.lift)) (\(bs.last!.n)).",
                    postId: nil, strength: log2(bs[0].lift / bs.last!.lift)))
            }
            if let t = get("topic").first(where: { $0.lift >= 1.4 }) {
                out.append(KSuggestion(id: "topic:\(a.s("id"))", kind: "topic", title: "\(a.s("handle")): “\(t.bucket)” content keeps outperforming",
                    detail: "\(t.n) posts mentioning “\(t.bucket)” average ×\(String(format: "%.2f", t.lift)) your usual views. Strongest: “\(t.examples.first ?? "")”.", postId: nil, strength: log2(t.lift)))
            }
        }
        var owned: [KPlatform: String] = [:]
        for a in accounts { if let p = KPlatform(rawValue: a.s("platform")), owned[p] == nil { owned[p] = a.s("handle") } }
        for sig in s.signals.values where (sig.traction ?? 0) > 0 && sig.ageH <= 7 * 24 {
            let tr = sig.traction!
            if tr >= 70 && (sig.accel ?? 0) >= 0.8 {
                out.append(KSuggestion(id: "boost:\(sig.postId)", kind: "boost", title: "Still climbing: \(sig.name)",
                    detail: "Traction \(tr)/100, ×\(String(format: "%.2f", sig.lift ?? 0)) your usual views at \(Int(sig.ageH)) h old, \(Int(sig.velocity ?? 0)) views/h. Reply to its comments and pin or share it while it's moving.", postId: sig.postId, strength: Double(tr) / 40))
            }
            if tr >= 65 && owned.count > 1 {
                var echoed: Set<KPlatform> = [sig.platform]
                if let r = sig.rootId { for o in s.signals.values where o.rootId == r { echoed.insert(o.platform) } }
                let missing = owned.keys.filter { !echoed.contains($0) && $0 != .other }.sorted { $0.rawValue < $1.rawValue }
                if !missing.isEmpty {
                    out.append(KSuggestion(id: "cross:\(sig.postId)", kind: "cross-post", title: "Not yet on \(missing.map(\.label).joined(separator: " or ")): \(sig.name)",
                        detail: "It's at ×\(String(format: "%.2f", sig.lift ?? 0)) your usual on \(sig.platform.label) and no matching post was found on \(missing.compactMap { owned[$0] }.joined(separator: ", ")).", postId: sig.postId, strength: Double(tr) / 50))
                }
            }
        }
        // At most three of any one kind, so strong catalogues don't bury the rest.
        var per: [String: Int] = [:]
        return out.sorted { $0.strength > $1.strength }.filter { per[$0.kind, default: 0] += 1; return per[$0.kind]! <= 3 }.prefix(12).map { $0 }
    }
}

// MARK: - Ask your data
// A phrase recogniser, not a grammar or a model: each rule finds a phrase,
// turns it into a condition and blanks it out; recognised phrases come back
// as chips, leftovers as "not understood". Audience phrases apply per
// account, because platforms report demographics per account, not per post.

struct KQuery {
    var platforms: [KPlatform] = [], kinds: [String] = [], since: Double?, until: Double?
    var conditions: [(metric: String, op: String, value: Double)] = []
    var audience: [(dim: String, bucket: String)] = []
    var sort: (key: String, desc: Bool)?
    var limit: Int?
    var understood: [String] = [], leftover: [String] = []
}

enum KAsk {
    static let metricRx = #"(engagement(?:\s+rate)?|er|interactions?(?:\s+rate)?|views?\s+per\s+hour|views?|plays?|likes?|comments?|shares?|reposts?|retweets?|saves?|bookmarks?|traction|lift|velocity)"#
    static let opRx = #"(>=|<=|≥|≤|>|<|over|above|more than|greater than|at least|under|below|less than|fewer than|at most)"#
    static let ops = [">": ">", ">=": ">=", "≥": ">=", "<": "<", "<=": "<=", "≤": "<=", "over": ">", "above": ">", "more than": ">", "greater than": ">",
                      "at least": ">=", "under": "<", "below": "<", "less than": "<", "fewer than": "<", "at most": "<="]
    static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    static let countries = ["us": "US", "usa": "US", "united states": "US", "america": "US", "uk": "GB", "united kingdom": "GB", "britain": "GB", "england": "GB",
                            "canada": "CA", "australia": "AU", "germany": "DE", "india": "IN", "brazil": "BR", "france": "FR", "mexico": "MX", "japan": "JP", "philippines": "PH", "spain": "ES", "italy": "IT"]
    static let filler: Set<String> = ["show", "me", "my", "all", "the", "with", "that", "which", "have", "has", "had", "in", "on", "of", "a", "an", "and", "or", "posts", "post",
        "content", "give", "list", "find", "what", "were", "are", "is", "for", "than", "by", "any", "only", "did", "do", "i", "get", "got", "performing", "perform", "performed",
        "well", "from", "among", "audience", "viewers", "aged", "age", "was", "everything", "stuff", "things", "whose", "where", "to", "it", "they", "their", "please", "some",
        "rate", "over", "last", "past", "days", "ones", "items"]

    static func metric(_ w: String?, _ unit: String?) -> String {
        if let w = w?.trimmingCharacters(in: .whitespaces) {
            if w.hasPrefix("engag") || w == "er" || w.hasPrefix("interaction") { return "engagement" }
            if w.contains("per hour") || w == "velocity" { return "velocity" }
            if w.hasPrefix("view") || w.hasPrefix("play") { return "views" }
            if w.hasPrefix("like") { return "likes" }
            if w.hasPrefix("comment") { return "comments" }
            if w.hasPrefix("share") || w.hasPrefix("repost") || w.hasPrefix("retweet") { return "shares" }
            if w.hasPrefix("save") || w.hasPrefix("bookmark") { return "saves" }
            if w == "traction" || w == "lift" { return w }
        }
        return unit == "%" ? "engagement" : unit == "x" ? "lift" : "views"
    }

    static func parse(_ input: String, now: Date = Date()) -> KQuery {
        var s = " " + input.lowercased().replacingOccurrences(of: #"[“”"]"#, with: " ", options: .regularExpression).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression) + " "
        var q = KQuery()
        let t = now.timeIntervalSince1970
        let cal = Calendar.current
        func take(_ pattern: String, _ fn: ([String?]) -> Void) {
            let rx = try! NSRegularExpression(pattern: pattern)
            let ms = rx.matches(in: s, range: NSRange(s.startIndex..., in: s))
            let groups = ms.map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } } }
            for g in groups { fn(g); if let whole = g[0], let r = s.range(of: whole) { s.replaceSubrange(r, with: " ") } }
        }
        // Numbers are [0-9], not \d: \d also matches other scripts' digits, which Double() can't read.
        take(#"\b(?:in the |over the |during the )?(?:last|past|previous)\s+([0-9]+)\s*(hours?|hrs?|h|days?|d|weeks?|wks?|w|months?|mo|years?|yrs?|y)\b"#) { g in
            // Capped: a very long number would crash Int(n) below while the question is still being typed.
            let n = min(Double(g[1]!)!, 1_000_000), u = g[2]!
            let (secs, word): (Double, String) = u.hasPrefix("h") ? (KT.hour, "hours") : u.hasPrefix("d") ? (KT.day, "days") : u.hasPrefix("w") ? (7 * KT.day, "weeks") : u.hasPrefix("mo") ? (30 * KT.day, "months") : (365 * KT.day, "years")
            q.since = t - n * secs; q.understood.append("published in the last \(Int(n)) \(word)")
        }
        take(#"\b(?:in the |over the )?(?:last|past|this)\s+(week|month|year)\b"#) { g in
            let d = g[1] == "week" ? 7.0 : g[1] == "month" ? 30 : 365
            q.since = t - d * KT.day; q.understood.append("published in the last \(Int(d)) days")
        }
        take(#"\btoday\b"#) { _ in q.since = cal.startOfDay(for: now).timeIntervalSince1970; q.understood.append("published today") }
        take(#"\byesterday\b"#) { _ in let st = cal.startOfDay(for: now).timeIntervalSince1970 - KT.day; q.since = st; q.until = st + KT.day; q.understood.append("published yesterday") }
        take(#"\bin\s+("# + months.joined(separator: "|") + #")\b"#) { g in
            let mi = months.firstIndex(of: g[1]!)! + 1
            var y = cal.component(.year, from: now)
            if cal.date(from: DateComponents(year: y, month: mi, day: 1))! > now { y -= 1 }
            q.since = cal.date(from: DateComponents(year: y, month: mi, day: 1))!.timeIntervalSince1970
            q.until = cal.date(from: DateComponents(year: y, month: mi + 1, day: 1))!.timeIntervalSince1970
            q.understood.append("published in \(g[1]!.capitalized) \(y)")
        }
        func cond(_ op: String, _ num: String, _ unit: String?, _ word: String?) {
            let m = metric(word, unit)
            var v = Double(num.replacingOccurrences(of: ",", with: "")) ?? 0
            if unit == "k" { v *= 1e3 } else if unit == "m" { v *= 1e6 } else if unit == "%" { v /= 100 }
            if m == "engagement" && unit != "%" && v > 1 { v /= 100 }
            q.conditions.append((m, op, v))
            q.understood.append("\(m) \(op) " + (m == "engagement" ? "\(String(format: "%g", v * 100))%" : m == "lift" ? "×\(String(format: "%g", v))" : kCompact(v)))
        }
        // The metric can come after the number ("over 100 likes") or before ("likes over 100"); after wins.
        take(#"(?:\b(?<!most )"# + metricRx + #"\s+)?(?:\b(?:with|having)\s+)?"# + opRx + #"\s*([0-9.,]+)\s*(k|m|%|x)?\s*(?:of\s+|in\s+)?"# + metricRx + "?") { g in
            cond(ops[g[2]!]!, g[3]!, g[4], g[5] ?? g[1])
        }
        take(#"([0-9.,]+)\s*(k|m|%|x)?\s*(\+|or more|and up|or higher)\s*"# + metricRx + "?") { g in cond(">=", g[1]!, g[2], g[4]) }
        take(#"\b(?:with\s+)?([0-9.,]+)\s*(k|m|%|x)?\s*"# + metricRx + #"\s*(or more|and up|or higher|\+)"#) { g in cond(">=", g[1]!, g[2], g[3]) }
        take(#"\b(top|best)\s*([0-9]+)?\b"#) { g in q.sort = ("traction", true); if let n = g[2] { q.limit = Int(n) }; q.understood.append(g[2].map { "best \($0) by traction" } ?? "best by traction") }
        take(#"\b(worst|bottom|weakest|underperforming|flops?)\s*([0-9]+)?\b"#) { g in q.sort = ("traction", false); if let n = g[2] { q.limit = Int(n) }; q.understood.append("weakest by traction") }
        take(#"\bmost\s+(viewed|views|liked|likes|commented|comments|shared|shares|saved|saves|engaging|engagement)\b"#) { g in
            let k = metric(g[1]!.replacingOccurrences(of: "ed", with: "e"), nil); q.sort = (k, true); q.understood.append("sorted by \(k)")
        }
        take(#"\b(trending|rising|fastest|hot|taking off|picking up|growing)\b"#) { _ in q.sort = ("velocity", true); q.understood.append("sorted by current views per hour") }
        take(#"\b(newest|latest|most recent|recent)\b"#) { _ in q.sort = ("published", true); q.understood.append("newest first") }
        take(#"\boldest\b"#) { _ in q.sort = ("published", false); q.understood.append("oldest first") }
        take(#"\b(13|18|25|35|45|55)\s*(?:-|–|—|to)\s*(17|24|34|44|54|64)\b"#) { g in q.audience.append(("age", "\(g[1]!)–\(g[2]!)")); q.understood.append("audience aged \(g[1]!)–\(g[2]!)") }
        take(#"\b(women|woman|female|females|girls)\b"#) { _ in q.audience.append(("gender", "female")); q.understood.append("audience: women") }
        take(#"\b(men|man|male|males|guys)\b"#) { _ in q.audience.append(("gender", "male")); q.understood.append("audience: men") }
        take(#"\b(?:from|in)\s+(?:the\s+)?("# + countries.keys.sorted { $0.count > $1.count }.joined(separator: "|") + #")\b"#) { g in
            q.audience.append(("country", countries[g[1]!]!)); q.understood.append("audience in \(countries[g[1]!]!)")
        }
        for (rx, p) in [(#"\b(video site|youtube|yt)\b"#, KPlatform.videoSite), (#"\b(short-video app|tiktok|tik tok|tt)\b"#, .shortVideo), (#"\b(photo app|instagram|insta|ig)\b"#, .photoApp), (#"\b(microblog app|microblog|twitter|tweets?|on x)\b"#, .microblog)] {
            take(rx) { _ in if !q.platforms.contains(p) { q.platforms.append(p); q.understood.append("on \(p.label)") } }
        }
        for (rx, k) in [(#"\b(clips?|reels?)\b"#, "clip"), (#"\bshorts?\b"#, "short"), (#"\b(videos?|vids?|long-?form)\b"#, "video"), (#"\b(stories|story)\b"#, "story"),
                        (#"\b(images?|photos?|pics?|pictures?)\b"#, "image"), (#"\b(carousels?|albums?)\b"#, "carousel"), (#"\b(lives?|livestreams?|streams?)\b"#, "live")] {
            take(rx) { _ in if !q.kinds.contains(k) { q.kinds.append(k); q.understood.append("\(k)s") } }
        }
        let rx = try! NSRegularExpression(pattern: #"[\p{L}\p{N}%+<>]+"#)
        q.leftover = rx.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.filter { !filler.contains($0) }
        return q
    }

    static func value(_ s: KSignal, _ m: String, _ db: KDB) -> Double? {
        switch m {
        case "engagement": return s.views.flatMap { $0 > 0 ? Double(s.interactions ?? 0) / Double($0) : nil }
        case "traction": return s.traction.map(Double.init)
        case "lift": return s.lift
        case "velocity": return s.velocity
        case "views": return s.views.map(Double.init)
        default: return db.one("SELECT \(m) v FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", s.postId)?.od("v")
        }
    }

    static func run(_ db: KDB, _ snap: KSnapshot, _ q: KQuery) -> (ids: [String], notes: [String]) {
        var notes: [String] = []
        var pool = Array(snap.signals.values)
        if !q.platforms.isEmpty { pool = pool.filter { q.platforms.contains($0.platform) } }
        if !q.kinds.isEmpty {
            var kinds = Set(q.kinds)
            if kinds == ["video"] { kinds.formUnion(["short", "clip", "live"]) }
            pool = pool.filter { kinds.contains($0.kind) }
        }
        if let since = q.since { pool = pool.filter { KT.secs($0.publishedAt) >= since } }
        if let until = q.until { pool = pool.filter { KT.secs($0.publishedAt) < until } }
        for c in q.conditions {
            pool = pool.filter { s in
                guard let v = value(s, c.metric, db) else { return false }
                switch c.op { case ">": return v > c.value; case ">=": return v >= c.value; case "<": return v < c.value; default: return v <= c.value }
            }
        }
        if !q.audience.isEmpty {
            let norm = { (b: String) in b.replacingOccurrences(of: "-", with: "–").replacingOccurrences(of: "—", with: "–") }
            var keep = Set<String>(), noData = 0
            for acc in Set(pool.map(\.accountId)) {
                var ok = true, any = false
                for cnd in q.audience {
                    var rows = db.rows("SELECT bucket, share FROM audience_slice s WHERE account_id=?1 AND dimension=?2 AND window_end=(SELECT MAX(window_end) FROM audience_slice z WHERE z.account_id=?1 AND z.dimension=?2)", acc, cnd.dim)
                        .map { (norm($0.s("bucket")), $0.d("share")) }
                    if rows.isEmpty && cnd.dim != "country" {
                        var agg: [String: Double] = [:]
                        for r in db.rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension='age_gender'", acc) {
                            let parts = r.s("bucket").split(separator: "|").map(String.init)
                            if parts.count == 2 { agg[norm(cnd.dim == "age" ? parts[0] : parts[1]), default: 0] += r.d("share") }
                        }
                        rows = agg.map { ($0.key, $0.value) }
                    }
                    if rows.isEmpty { ok = false; continue }
                    any = true
                    rows.sort { $0.1 > $1.1 }
                    if let i = rows.firstIndex(where: { $0.0 == norm(cnd.bucket) }) { if !(i < 2 || rows[i].1 >= 0.25) { ok = false } } else { ok = false }
                }
                if !any { noData += 1 }
                if ok { keep.insert(acc) }
            }
            pool = pool.filter { keep.contains($0.accountId) }
            notes.append("Audience filters apply per account: platforms report demographics for an account, not for each post. Kept accounts where that group is one of the two largest or at least 25%.")
            if noData > 0 { notes.append("\(noData) account(s) have no audience data and were left out.") }
        }
        let sort = q.sort ?? (q.conditions.first?.metric ?? "traction", true)
        let key: (KSignal) -> Double = { sort.key == "published" ? KT.secs($0.publishedAt) : (value($0, sort.key, db) ?? -.infinity) }
        pool.sort { sort.desc ? key($0) > key($1) : key($0) < key($1) }
        if let l = q.limit { pool = Array(pool.prefix(l)) }
        if q.understood.isEmpty { notes.append("Nothing in that question was recognised, so this shows everything by traction. Try: “clips from the last 30 days with over 5% engagement”.") }
        return (pool.prefix(500).map(\.postId), notes)
    }
}

// MARK: - Caption check

struct KNote: Identifiable, Hashable { var level: String; var text: String; var id: String { level + text } }

enum KCaption {
    static let limits: [KPlatform: (Int, Int?, String)] = [.microblog: (280, nil, "Microblog posts"), .photoApp: (2200, 30, "Photo app captions"), .shortVideo: (4000, nil, "Short-video app captions"), .videoSite: (5000, nil, "Video site descriptions")]
    static let typos = ["teh": "the", "recieve": "receive", "recieved": "received", "definately": "definitely", "seperate": "separate", "occured": "occurred", "untill": "until",
        "alot": "a lot", "wierd": "weird", "accomodate": "accommodate", "goverment": "government", "tommorow": "tomorrow", "tomorow": "tomorrow", "begining": "beginning",
        "beleive": "believe", "freind": "friend", "thier": "their", "wich": "which", "becuase": "because", "embarass": "embarrass", "existance": "existence", "calender": "calendar",
        "neccessary": "necessary", "occassion": "occasion", "publically": "publicly", "reccomend": "recommend", "recomend": "recommend", "truely": "truly", "arguement": "argument",
        "basicly": "basically", "completly": "completely", "enviroment": "environment", "finaly": "finally", "happend": "happened", "immediatly": "immediately",
        "knowlege": "knowledge", "posible": "possible", "realy": "really", "sucess": "success", "suprise": "surprise", "wether": "whether", "writting": "writing", "excercise": "exercise", "grammer": "grammar"]

    static func check(_ text: String, _ platform: KPlatform, _ snap: KSnapshot?) -> [KNote] {
        var notes: [KNote] = []
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [KNote(level: "info", text: "Type or paste a caption to check it.")] }
        let len = platform == .microblog ? t.replacingOccurrences(of: #"https?://\S+"#, with: String(repeating: "x", count: 23), options: .regularExpression).count : t.count
        let tagRx = try! NSRegularExpression(pattern: #"#[\p{L}\p{N}_]+"#)
        let tags = tagRx.matches(in: t, range: NSRange(t.startIndex..., in: t)).map { String(t[Range($0.range, in: t)!]).lowercased() }
        if let l = limits[platform] {
            if len > l.0 { notes.append(KNote(level: "fix", text: "\(len) characters; \(l.2) allow \(l.0)." )) }
            if let mx = l.1, tags.count > mx { notes.append(KNote(level: "fix", text: "\(tags.count) hashtags; the photo app rejects more than \(mx).")) }
        }
        let firstLine = String(t.split(separator: "\n").first ?? "")
        if platform == .videoSite && firstLine.count > 100 { notes.append(KNote(level: "consider", text: "The first line is \(firstLine.count) characters; if it's the title, the video site cuts titles at 100.")) }
        if platform == .photoApp {
            if firstLine.count > 125 { notes.append(KNote(level: "consider", text: "The photo app shows about the first 125 characters before “more”. Put the hook first.")) }
            if t.contains("http") { notes.append(KNote(level: "consider", text: "Links in photo app captions aren't clickable; point to your bio or a link sticker instead.")) }
        }
        if platform == .microblog && tags.count > 2 { notes.append(KNote(level: "consider", text: "\(tags.count) hashtags is a lot for a microblog app; one or two reads better.")) }
        let dup = Set(tags.filter { tg in tags.filter { $0 == tg }.count > 1 })
        if !dup.isEmpty { notes.append(KNote(level: "fix", text: "Repeated hashtag\(dup.count > 1 ? "s" : ""): \(dup.sorted().joined(separator: ", ")).")) }
        let body = t.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression).replacingOccurrences(of: #"[#@][\p{L}\p{N}_.]+"#, with: " ", options: .regularExpression)
        let wordRx = try! NSRegularExpression(pattern: #"[\p{L}']+"#)
        let words = wordRx.matches(in: body, range: NSRange(body.startIndex..., in: body)).map { String(body[Range($0.range, in: body)!]) }
        for w in Set(words.map { $0.lowercased() }).sorted() { if let fix = typos[w] { notes.append(KNote(level: "fix", text: "“\(w)” → “\(fix)”.")) } }
        if let r = body.range(of: #"(?i)\b(\p{L}{2,})\s+\1\b"#, options: .regularExpression) { notes.append(KNote(level: "fix", text: "Doubled word: “\(body[r])”.")) }
        // A stand-in word, not a space: removing "#tag" in "#tag!" must not leave a gap before the "!".
        let marked = t.replacingOccurrences(of: #"https?://\S+|[#@][\p{L}\p{N}_.]+"#, with: "x", options: .regularExpression)
        if marked.range(of: #" [,.!?;:](\s|$)"#, options: .regularExpression) != nil { notes.append(KNote(level: "fix", text: "There is a space before a punctuation mark.")) }
        if t.replacingOccurrences(of: "\n", with: "").contains("  ") { notes.append(KNote(level: "consider", text: "Double spaces found.")) }
        if body.range(of: #"[!?]{3,}"#, options: .regularExpression) != nil { notes.append(KNote(level: "consider", text: "Stacked punctuation (“!!!”, “???”) can read as shouting.")) }
        if body.range(of: #",[^\s\d]"#, options: .regularExpression) != nil { notes.append(KNote(level: "consider", text: "A comma is missing a space after it.")) }
        let caps = words.filter { $0.count >= 4 && $0 == $0.uppercased() }
        if words.count >= 6 && Double(caps.count) / Double(words.count) > 0.3 { notes.append(KNote(level: "consider", text: "Much of the caption is in capitals; that reads as shouting.")) }
        let sentences = body.components(separatedBy: CharacterSet(charactersIn: ".!?\n")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let longest = sentences.map { $0.split(separator: " ").count }.max() ?? 0
        if longest > 30 { notes.append(KNote(level: "consider", text: "One sentence runs \(longest) words; splitting it helps on small screens.")) }
        if sentences.contains(where: { $0.first?.isLowercase == true }) && sentences.contains(where: { $0.first?.isUppercase == true }) { notes.append(KNote(level: "consider", text: "Sentence capitalisation is mixed.")) }
        let emoji = t.unicodeScalars.filter { $0.properties.isEmojiPresentation }.count
        if emoji > 12 { notes.append(KNote(level: "consider", text: "\(emoji) emoji; past a dozen they start to bury the words.")) }
        // Personal comparisons with this platform's top quarter by lift.
        if let snap {
            let scored = snap.signals.values.filter { $0.platform == platform && $0.lift != nil }.sorted { $0.lift! > $1.lift! }
            if scored.count >= 12 {
                let top = scored.prefix((scored.count + 3) / 4)
                let txt = { (s: KSignal) in s.caption.isEmpty ? s.title : s.caption }
                let topLen = kMedian(top.map { Double(txt($0).count) })!, topTags = kMedian(top.map { Double(KFacets.tags("\($0.title) \($0.caption)")) })!
                if Double(len) > topLen * 2.5 && Double(len) - topLen > 80 { notes.append(KNote(level: "info", text: "Your best \(top.count) \(platform.label) posts have captions around \(Int(topLen)) characters; this one is \(len).")) }
                if Double(len) < topLen / 3 && topLen - Double(len) > 40 { notes.append(KNote(level: "info", text: "Your best \(platform.label) posts use longer captions (around \(Int(topLen)) characters).")) }
                if abs(Double(tags.count) - topTags) >= 3 { notes.append(KNote(level: "info", text: "Your best \(platform.label) posts use about \(Int(topTags)) hashtags; this has \(tags.count).")) }
                let withQ = scored.filter { txt($0).contains("?") && $0.depthLift != nil }, withoutQ = scored.filter { !txt($0).contains("?") && $0.depthLift != nil }
                if withQ.count >= 4 && withoutQ.count >= 4 && !t.contains("?"), let a = kMedian(withQ.map { $0.depthLift! }), let b = kMedian(withoutQ.map { $0.depthLift! }), a > b * 1.15 {
                    notes.append(KNote(level: "info", text: "Your captions that ask a question get \(Int((a / b - 1) * 100))% more interaction per view. Consider ending with one."))
                }
            }
        }
        if !notes.contains(where: { $0.level != "info" }) { notes.insert(KNote(level: "info", text: "No problems found."), at: 0) }
        return notes
    }
}
