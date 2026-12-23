import Foundation

// Sample workspace: a clearly labelled synthetic dataset so every screen can
// be explored before any real account is connected. Everything it writes
// sits on link_kind='sample' accounts or 'd_sample_' drafts, and clearing it
// removes exactly those. Planted patterns (an evening advantage, bought-
// looking likes, a hollow follower jump, a sour week of comments, a drifting
// audience) give the intelligence features something real to find.
enum KSample {
    private struct Rng {
        var x: UInt32
        mutating func next() -> Double { x ^= x << 13; x ^= x >> 17; x ^= x << 5; return Double(x % 1_000_000) / 1_000_000 }
    }

    static let topics = ["Quick pasta with roasted garlic and lemon", "Morning desk setup tour for small apartments", "Three budget travel hacks for rainy cities",
        "Beginner watercolor sunset in ten minutes", "Fixing a squeaky door hinge without tools", "Weekly meal prep with only five ingredients",
        "Learning guitar chords day thirty progress", "Thrift store jacket restyle challenge", "Houseplant rescue after winter neglect",
        "Sourdough starter mistakes and recovery", "Night photography with an older phone", "Minimal packing list for weekend hikes",
        "Coffee brewing ratios compared side by side", "Organizing cables behind a standing desk", "Cheap balcony garden for herbs and tomatoes",
        "Reading challenge books finished this month", "Rainy day indoor workout without equipment", "Repainting old furniture with chalk paint"]
    static let commenters = ["maple_fox", "quietharbor", "tinycactus", "loops_and_lines", "northbound_kay", "pixel_moth", "sunday_baker", "river.oak"]
    static let lines = ["This saved my week, thank you", "What brand is that?", "Tried it and it worked first time", "Can you do a longer version?",
        "The lighting in this is so good", "Part two please", "Where did you get the music?", "Not sure this works for small spaces"]
    static let warm = ["Love this, thank you!", "This helped so much", "Amazing idea 😍", "So useful, saved it", "Best tip I have seen this week",
        "Great video as always", "Wow this actually works", "Brilliant, trying it tonight", "Love the music in this", "Thank you, really clear"]
    static let sour = ["This is clickbait, did not work at all", "Where did you get that jacket?", "Waste of time honestly", "Not helpful, the steps are wrong",
        "How long did this take you?", "Disappointed, the last few videos feel fake", "Kind of boring lately 😒", "Does this work on older doors?",
        "Every video pushes the same product, feels misleading", "Meh, confusing instructions", "Can you do a part two?", "Unfollowed, too many ads"]

    struct Prof { let p: KPlatform; let handle: String; let name: String; let reach: Double; let like: Double; let share: Double; let save: Double; let followers: Double }
    static let profs = [
        Prof(p: .videoSite, handle: "@sample.studio", name: "Sample Studio (sample)", reach: 9000, like: 0.045, share: 0, save: 0, followers: 18_400),
        Prof(p: .shortVideo, handle: "@sample.clips", name: "Sample Clips (sample)", reach: 22000, like: 0.085, share: 0.008, save: 0.006, followers: 41_200),
        Prof(p: .photoApp, handle: "@sample.frames", name: "Sample Frames (sample)", reach: 6000, like: 0.07, share: 0.004, save: 0.012, followers: 12_900),
    ]

    static func load(_ store: KStore, now: Date = Date()) {
        clear(store)
        var r = Rng(x: 20261121)
        let nowS = now.timeIntervalSince1970
        let topicDays = topics.indices.map { i in nowS - (58 - Double(i) * 3.2) * KT.day - r.next() * KT.day }
        let topicDur = topics.map { _ in 25 + (r.next() * 40).rounded() }
        let cal = Calendar.current
        let ages = ["13–17", "18–24", "25–34", "35–44", "45–54", "55–64", "65–"]

        for prof in profs {
            let a = store.upsertAccount(platform: prof.p, externalId: "sample-\(prof.p.rawValue)", handle: prof.handle, displayName: prof.name, linkKind: "sample", now: now)
            store.setHealth(a.id, "manual", "Synthetic sample data")
            func kind() -> KPostKind {
                switch prof.p {
                case .videoSite: return r.next() < 0.55 ? .short : .video
                case .shortVideo: return .short
                default: return r.next() < 0.65 ? .clip : r.next() < 0.5 ? .carousel : .image
                }
            }
            var posts: [KPostDraft] = []
            for (i, topic) in topics.enumerated() {
                if r.next() < 0.2 { continue }
                let pub = topicDays[i] + r.next() * 2 * KT.day
                if pub > nowS - KT.hour { continue }
                let caption = prof.p == .videoSite ? "\(topic). Full steps below.\n\nEverything I used is listed in the notes. #howto #everyday"
                    : "\(topic.lowercased()) ✨ #\(prof.p == .shortVideo ? "trending" : "clips") #dailylife @sample.friend"
                posts.append(KPostDraft(externalId: "\(prof.p.rawValue)-\(i)", kind: kind(), title: prof.p == .videoSite ? topic : "", caption: caption, permalink: nil,
                                        thumbnailUrl: nil, publishedAt: KT.iso(pub), durationS: topicDur[i]))
            }
            let spot = ["studio", "kitchen", "street", "garden"]
            for i in 0..<10 {
                let pub = nowS - r.next() * 55 * KT.day - KT.hour
                posts.append(KPostDraft(externalId: "\(prof.p.rawValue)-solo-\(i)", kind: kind(), title: prof.p == .videoSite ? "Behind the scenes \(i + 1)" : "",
                                        caption: "\(prof.name.split(separator: " ")[1]) diary \(i + 1): \(spot[(i + Int(prof.reach)) % 4]) moments", permalink: nil,
                                        thumbnailUrl: nil, publishedAt: KT.iso(pub), durationS: 15 + (r.next() * 30).rounded()))
            }
            store.applyPosts(a.id, posts, source: .sample, now: now)

            store.db.tx {
                for p in posts {
                    let pub = KT.secs(p.publishedAt)
                    let hour = cal.component(.hour, from: Date(timeIntervalSince1970: pub))
                    let quality = (0.25 + r.next() * r.next() * 3.5) * (hour >= 18 && hour < 22 ? 2.2 : hour < 6 ? 0.6 : 1)
                    let ceiling = prof.reach * quality, tau = (0.6 + r.next() * 2.5) * KT.day
                    let revival: (Double, Double)? = r.next() < 0.12 ? (pub + (5 + r.next() * 20) * KT.day, ceiling * (0.5 + r.next())) : nil
                    let like = prof.like * (0.6 + r.next() * 0.8)
                    var t = pub + 3 * KT.hour, steps: [Double] = []
                    while t < nowS { steps.append(t); t += t - pub < 2 * KT.day ? 6 * KT.hour : KT.day }
                    steps.append(nowS - 600)
                    for t in steps {
                        var v = ceiling * (1 - exp(-(t - pub) / tau))
                        if let rv = revival, t > rv.0 { v += rv.1 * (1 - exp(-(t - rv.0) / (1.5 * KT.day))) }
                        let views = Int(v.rounded())
                        store.applyMetrics(a.id, [(p.externalId, KMetrics(views: views, likes: Int(Double(views) * like), comments: Int(Double(views) * like * 0.06),
                                                                          shares: prof.share > 0 ? Int(Double(views) * prof.share) : nil, saves: prof.save > 0 ? Int(Double(views) * prof.save) : nil, watchSeconds: nil))],
                                           source: .sample, observedAt: Date(timeIntervalSince1970: t))
                    }
                }
            }
            if prof.p == .photoApp, let target = posts.first(where: { nowS - KT.secs($0.publishedAt) > 4 * KT.day && nowS - KT.secs($0.publishedAt) < 12 * KT.day }),
               let last = store.db.one("SELECT views, likes FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", store.postId(a.id, target.externalId)) {
                store.applyMetrics(a.id, [(target.externalId, KMetrics(views: last.i("views") + 25, likes: last.i("likes") + 640, comments: nil, shares: nil, saves: nil, watchSeconds: nil))],
                                   source: .sample, observedAt: Date(timeIntervalSince1970: nowS - 120))
            }
            var followers = prof.followers * 0.86
            var t = nowS - 60 * KT.day
            while t <= nowS {
                followers += prof.followers * 0.0025 * (0.4 + r.next() * 1.4)
                if prof.p == .shortVideo && t > nowS - 3 * KT.day && t <= nowS - 2 * KT.day { followers += 2600 }
                store.applyProfile(a.id, KProfileDraft(followers: Int(followers), following: nil, totalViews: nil, postCount: nil), source: .sample, observedAt: Date(timeIntervalSince1970: t))
                t += KT.day
            }
            var comments: [KCommentDraft] = []
            func c(_ post: String, _ id: String, _ who: String, _ body: String, _ at: Double, _ likes: Int) {
                comments.append(KCommentDraft(externalId: "\(post)-\(id)", postExternalId: post, parentExternalId: nil, authorName: who, authorExternalId: nil, body: body,
                                              likeCount: likes, replyCount: 0, publishedAt: KT.iso(at), editedAt: nil))
            }
            for (i, p) in posts.prefix(12).enumerated() { for k in 0..<3 { c(p.externalId, "c\(k)", commenters[(i + k) % 8], lines[(i * 3 + k) % 8], KT.secs(p.publishedAt) + Double(k + 1) * 5 * KT.hour, Int(r.next() * 40)) } }
            if prof.p == .shortVideo {
                let recent = posts.filter { nowS - KT.secs($0.publishedAt) < 30 * KT.day }
                for (k, b) in warm.enumerated() { c(recent[k % recent.count].externalId, "warm\(k)", commenters[k % 8], b, nowS - Double(9 + k * 2) * KT.day, Int(r.next() * 20)) }
                for (k, b) in sour.enumerated() { c(recent[(k * 3) % recent.count].externalId, "sour\(k)", commenters[(k + 3) % 8], b, nowS - (0.3 + Double(k) * 0.6) * KT.day, Int(r.next() * 30)) }
            }
            store.applyComments(a.id, comments, owner: nil, now: now)

            // Audience: five earlier monthly windows drifting toward today's.
            let base: [Double] = prof.p == .shortVideo ? [8, 38, 30, 13, 6, 3, 2] : prof.p == .photoApp ? [3, 30, 36, 17, 8, 4, 2] : [4, 22, 33, 20, 11, 6, 4]
            let drift: [Double] = prof.p == .shortVideo ? [1.5, 1.25, 0.95, 0.9, 0.85, 0.8, 0.8] : prof.p == .videoSite ? [0.8, 0.85, 1, 1.05, 1.1, 1.15, 1.2] : [1, 1.05, 1, 0.97, 1, 1, 1]
            let female = prof.p == .photoApp ? 0.61 : prof.p == .shortVideo ? 0.54 : 0.43
            var slices: [KSliceDraft] = []
            for k in stride(from: 5, through: 0, by: -1) {
                let wEnd = nowS - 2 * KT.day - Double(k) * 30 * KT.day
                let ws = KT.dayKey(Date(timeIntervalSince1970: wEnd - 27 * KT.day)), we = KT.dayKey(Date(timeIntervalSince1970: wEnd))
                let f = Double(k) / 5
                let w = base.enumerated().map { $1 * (1 + (drift[$0] - 1) * f) }
                let sum = w.reduce(0, +)
                let fem = female - (prof.p == .videoSite ? 0.02 * f : 0)
                for (i, age) in ages.enumerated() {
                    slices.append(KSliceDraft(dimension: "age", bucket: age, share: w[i] / sum, windowStart: ws, windowEnd: we))
                    if k == 0 {
                        for (g, sh) in [("female", fem), ("male", (1 - fem) * 0.97), ("other", (1 - fem) * 0.03)] {
                            slices.append(KSliceDraft(dimension: "age_gender", bucket: "\(age)|\(g)", share: w[i] / sum * sh, windowStart: ws, windowEnd: we))
                        }
                    }
                }
                for (g, sh) in [("female", fem), ("male", (1 - fem) * 0.97), ("other", (1 - fem) * 0.03)] { slices.append(KSliceDraft(dimension: "gender", bucket: g, share: sh, windowStart: ws, windowEnd: we)) }
                for (cc, sh) in [("US", 0.41 + 0.02 * f), ("GB", 0.12), ("CA", 0.08), ("AU", 0.06), ("DE", 0.05 - 0.01 * f), ("IN", 0.05 - 0.015 * f), ("PH", 0.04 - 0.01 * f), ("BR", 0.03)] {
                    slices.append(KSliceDraft(dimension: "country", bucket: cc, share: sh * (k == 0 ? 0.85 + r.next() * 0.3 : 1), windowStart: ws, windowEnd: we))
                }
                if k == 0 {
                    let hours: [Double] = (0..<24).map { (h: Int) -> Double in
                        let wave: Double = sin(Double(h - 7) / 24.0 * Double.pi * 2.0)
                        let evening: Double = (h >= 18 && h <= 22) ? 0.8 : 0.0
                        return max(0.2, wave + 1.2 + evening)
                    }
                    let hs = hours.reduce(0, +)
                    for (h, v) in hours.enumerated() { slices.append(KSliceDraft(dimension: "hour", bucket: String(format: "%02d", h), share: v / hs, windowStart: ws, windowEnd: we)) }
                }
            }
            store.applyAudience(a.id, slices, source: .sample, observedAt: now)
        }
        KEcho.link(store.db, now: now)
        planAndMessages(store, nowS)
    }

    // The "due now" draft is set straight to due so loading the sample never
    // fires a real reminder; every other time is in the future.
    private static func planAndMessages(_ store: KStore, _ nowS: Double) {
        let db = store.db
        func acc(_ p: KPlatform) -> String { store.accounts().first { $0.linkKind == "sample" && $0.platform == p }!.id }
        let cal = Calendar.current
        func at(_ day: Int, _ hour: Int) -> String {
            var d = cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date(timeIntervalSince1970: nowS))!)!
            if d.timeIntervalSince1970 <= nowS + KT.hour { d = d.addingTimeInterval(KT.day) }
            return KT.iso(d)
        }
        let drafts: [(String, String, String, String, String, [(KPlatform, String?, Bool)])] = [
            ("d_sample_1", "Window box strawberries in a week", "Hook: time-lapse first 2 s. End on the taste test.",
             "I grew strawberries in a window box and here is what happened after seven days. What should I grow next?", "balcony garden strawberries",
             [(.shortVideo, at(0, 19), false), (.photoApp, at(1, 19), false), (.videoSite, at(2, 18), false)]),
            ("d_sample_2", "Ten-minute desk reset", "Before/after split screen.", "My ten minute desk reset routine for busy weeks.", "desk setup productivity",
             [(.shortVideo, KT.iso(nowS - 1200), true), (.photoApp, at(3, 20), false)]),
            ("d_sample_3", "Coffee ratio part two", "Viewers asked for cold brew.", "Cold brew ratios compared side by side, part two.", "coffee brewing", [(.videoSite, nil, false)]),
            ("d_sample_4", "Thrift haul idea", "", "", "", []),
        ]
        for d in drafts {
            KPlan.create(db, title: d.1, now: Date(timeIntervalSince1970: nowS), id: d.0)
            KPlan.update(db, d.0, notes: d.2, caption: d.3, hashtags: d.4, status: d.5.isEmpty ? "idea" : d.5.contains { $0.1 != nil } ? "ready" : "draft")
            for v in d.5 {
                let id = KPlan.setVariant(db, draft: d.0, platform: v.0, KPlan.Patch(accountId: .some(acc(v.0)), title: .some(v.0 == .videoSite ? d.1 : nil), scheduledAt: .some(v.1)))
                if v.2 { KPlan.setState(db, id, "due") }
            }
        }
        let threads: [(String, [(String, Double, String)])] = [
            ("maple_fox", [("maple_fox", 3000, "Hi! Loved the balcony series"), ("Sample Frames (sample)", 2900, "Thank you so much!"), ("maple_fox", 95, "Would you be up for a collab on a herb garden video?")]),
            ("quietharbor", [("quietharbor", 600, "What camera do you use for the close ups?")]),
            ("pixel_moth", [("pixel_moth", 4000, "Your last clip was great"), ("Sample Frames (sample)", 3900, "Appreciate it!")]),
        ]
        store.applyMessages(acc(.photoApp), threads.map { who, msgs in
            ("sample-\(who)", who, msgs.map { KStore.MsgIn(externalId: KID.stable("sm", who, $0.2), sender: $0.0, fromOwner: $0.0.hasPrefix("Sample"), body: $0.2, at: KT.iso(nowS - $0.1 * 60)) })
        }, source: .sample)
    }

    static func clear(_ store: KStore) {
        store.db.run("DELETE FROM draft WHERE id LIKE 'd_sample_%'")
        for a in store.accounts() where a.linkKind == "sample" { store.removeAccount(a.id) }
    }
}
