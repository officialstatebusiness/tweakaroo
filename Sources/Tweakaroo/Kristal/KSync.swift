import Foundation

// Sync failures are classified by what the scheduler should do next.
enum KSyncError: Error, CustomStringConvertible {
    case quota(until: Double)
    case rate(after: Double, String)
    case auth(String)
    case offline
    case failed(String)
    var description: String {
        switch self {
        case .quota: return "Daily API budget spent"
        case .rate(_, let m): return m
        case .auth(let m): return m
        case .offline: return "No network; will retry"
        case .failed(let m): return m
        }
    }
}

struct KBatch {
    var posts: [KPostDraft] = []
    var metrics: [(String, KMetrics)] = []
    var comments: [KCommentDraft] = []
    // When a platform identifies comment authors by name, the owner's name.
    var commentOwner: String? = nil
    var profile: KProfileDraft? = nil
    var audience: [KSliceDraft] = []
    var handle: String? = nil
    var displayName: String? = nil
    var meta: [String: String] = [:]
    // Where to resume if the run stops after this batch; nil = finished.
    var cursor: String? = nil
}

struct KFeedback { var posts = KApply(), comments = KApply() }

// A connector only translates: it pages through a platform and hands each
// page to `commit`, which stores it together with its resume cursor in one
// transaction and returns what actually changed, so the connector can stop
// paging the moment it reaches data it already has.
final class KPull {
    let account: KAccount
    let cursor: String?
    let manual: Bool
    let now: () -> Date
    let spend: (Int) throws -> Void
    let commit: (KBatch) throws -> KFeedback
    let store: KStore
    init(account: KAccount, cursor: String?, manual: Bool, store: KStore, now: @escaping () -> Date,
         spend: @escaping (Int) throws -> Void, commit: @escaping (KBatch) throws -> KFeedback) {
        self.account = account; self.cursor = cursor; self.manual = manual; self.store = store
        self.now = now; self.spend = spend; self.commit = commit
    }
    func knownPosts(_ ids: [String]) -> Set<String> { store.knownPosts(account.id, ids) }
    func duePosts(_ limit: Int) -> [String] { store.duePosts(account.id, now: now(), limit: limit) }
    func postKind(_ id: String) -> KPostKind? { store.postKind(account.id, id) }
    func recentPosts(days: Double, limit: Int) -> [String] { store.recentPosts(account.id, now: now(), days: days, limit: limit) }
}

protocol KConnector: AnyObject {
    var platform: KPlatform { get }
    var streams: [KStream] { get }
    var cadence: [KStream: Double] { get }
    func pull(_ stream: KStream, _ p: KPull) async throws
}

// Quota ledger: every platform call is pre-paid against a budget stored in
// SQLite, so the count survives restarts. Background sync leaves 20 % free
// for the user's own "Sync now" presses and replies.
struct KQuota {
    struct Policy { let units: Int; let perHour: Bool; let headroom: Double; let tz: String }
    static let policies: [KPlatform: Policy] = [
        .videoSite: Policy(units: 10_000, perHour: false, headroom: 0.2, tz: "America/Los_Angeles"),
        .photoApp: Policy(units: 200, perHour: true, headroom: 0.2, tz: "UTC"),
    ]
    let store: KStore

    static func period(_ p: Policy, _ now: Date) -> String {
        if p.perHour { return String(KT.iso(now).prefix(13)) }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: p.tz); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    static func untilReset(_ p: Policy, _ now: Date) -> Double {
        if p.perHour { return KT.hour - now.timeIntervalSince1970.truncatingRemainder(dividingBy: KT.hour) }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: p.tz)!
        let next = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)!
        return next.timeIntervalSince(now)
    }

    func spend(_ platform: KPlatform, _ units: Int, now: Date, manual: Bool) throws {
        guard let p = Self.policies[platform], units > 0 else { return }
        let period = Self.period(p, now)
        let ceiling = manual ? Double(p.units) : Double(p.units) * (1 - p.headroom)
        if Double(store.quotaSpent(platform, period) + units) > ceiling {
            throw KSyncError.quota(until: now.timeIntervalSince1970 + Self.untilReset(p, now) + 5 * KT.minute)
        }
        store.addQuota(platform, period, units)
    }

    func exhaust(_ platform: KPlatform, now: Date) -> Double {
        guard let p = Self.policies[platform] else { return now.timeIntervalSince1970 + KT.hour }
        let period = Self.period(p, now)
        store.addQuota(platform, period, max(0, p.units - store.quotaSpent(platform, period)))
        return now.timeIntervalSince1970 + Self.untilReset(p, now) + 5 * KT.minute
    }

    func status(_ platform: KPlatform, now: Date = Date()) -> (spent: Int, budget: Int, period: String)? {
        guard let p = Self.policies[platform] else { return nil }
        let period = Self.period(p, now)
        return (store.quotaSpent(platform, period), p.units, period)
    }
}

// One lane per (account, stream), one lane at a time. Serial pulls make
// quota spend, rate limits and SQLite writes predictable, and personal-scale
// data never needs parallel requests. Each lane schedules itself from its
// outcome: ok -> its cadence; quota -> the platform's reset; rate limit ->
// the platform's hint; offline -> 10 min without counting as a failure;
// other errors -> exponential backoff capped at 12 h.
actor KSyncEngine {
    private let store: KStore
    private var connectors: [KPlatform: KConnector]
    private var busy = false
    private var loop: Task<Void, Never>?
    private let onChange: @Sendable () -> Void
    private(set) var log: [String] = []
    let clock: @Sendable () -> Date

    init(store: KStore, connectors: [KConnector], clock: @escaping @Sendable () -> Date = { Date() }, onChange: @escaping @Sendable () -> Void = {}) {
        self.store = store
        self.connectors = Dictionary(uniqueKeysWithValues: connectors.map { ($0.platform, $0) })
        self.clock = clock
        self.onChange = onChange
    }

    var isBusy: Bool { busy }
    var quota: KQuota { KQuota(store: store) }

    func start(every seconds: Double = 60) {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil }

    func ensureLanes(_ accountId: String) {
        guard let a = store.account(accountId), a.linkKind == "oauth", let c = connectors[a.platform] else { return }
        for s in c.streams { store.ensureLane(a.id, s, now: clock()) }
    }

    func tick() async {
        guard !busy else { return }
        busy = true
        for lane in store.lanes(dueBy: clock()) { _ = await runLane(lane, manual: false) }
        busy = false
    }

    @discardableResult
    func runNow(_ accountId: String, stream: KStream? = nil) async -> [String] {
        guard !busy else { return ["A sync is already running"] }
        busy = true
        defer { busy = false }
        ensureLanes(accountId)
        let order = KStream.allCases
        let lanes = store.lanes().filter { $0.accountId == accountId && (stream == nil || $0.stream == stream) }
            .sorted { order.firstIndex(of: $0.stream)! < order.firstIndex(of: $1.stream)! }
        var out: [String] = []
        for l in lanes { out.append(await runLane(l, manual: true)) }
        return out
    }

    private func runLane(_ start: KLane, manual: Bool) async -> String {
        guard let account = store.account(start.accountId), let c = connectors[account.platform] else { return "skipped" }
        var lane = start
        let runId = store.beginRun(account.id, lane.stream, now: clock())
        lane.lastStartedAt = KT.iso(clock())
        var seen = 0, changed = 0
        let store = self.store, clock = self.clock, quota = KQuota(store: store)
        let stream = lane.stream
        var laneBox = lane

        let pull = KPull(account: account, cursor: lane.cursor, manual: manual, store: store, now: clock,
                         spend: { try quota.spend(account.platform, $0, now: clock(), manual: manual) },
                         commit: { b in
            let now = clock()
            return store.db.tx {
                var fb = KFeedback()
                if b.handle != nil || b.displayName != nil || !b.meta.isEmpty { store.patchAccount(account.id, handle: b.handle, displayName: b.displayName, meta: b.meta) }
                if !b.posts.isEmpty { fb.posts = store.applyPosts(account.id, b.posts, source: .api, now: now) }
                if !b.metrics.isEmpty { let m = store.applyMetrics(account.id, b.metrics, source: .api, observedAt: now); seen += m.seen; changed += m.changed + m.fresh }
                if !b.comments.isEmpty {
                    let owner = b.commentOwner ?? store.account(account.id)?.externalId
                    fb.comments = store.applyComments(account.id, b.comments, owner: owner, now: now)
                }
                if let p = b.profile { let r = store.applyProfile(account.id, p, source: .api, observedAt: now); seen += 1; changed += r.changed + r.fresh }
                if !b.audience.isEmpty { let r = store.applyAudience(account.id, b.audience, source: .api, observedAt: now); seen += r.seen; changed += r.changed }
                seen += fb.posts.seen + fb.comments.seen
                changed += fb.posts.changed + fb.posts.fresh + fb.comments.changed + fb.comments.fresh
                laneBox.cursor = b.cursor
                store.saveLane(laneBox)
                return fb
            }
        })

        func finish(_ outcome: String, _ next: Double, note: String?, patch: (inout KLane) -> Void = { _ in }) -> String {
            var l = laneBox
            l.nextDueAt = KT.iso(next)
            patch(&l)
            store.saveLane(l)
            store.finishRun(runId, outcome, seen: seen, changed: changed, note: note, now: clock())
            let line = "\(account.platform.label) \(account.handle) \(stream.rawValue): \(outcome) (\(seen) seen, \(changed) changed)\(note.map { " – \($0)" } ?? "")"
            log.append("\(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))  \(line)")
            if log.count > 300 { log.removeFirst(log.count - 300) }
            if changed > 0 { onChange() }
            return "\(outcome): \(seen) seen, \(changed) changed\(note.map { " (\($0))" } ?? "")"
        }

        let now = clock().timeIntervalSince1970
        do {
            try await c.pull(stream, pull)
            laneBox.cursor = nil
            if stream == .posts && changed > 0 { KEcho.link(store.db, now: clock()) }
            if account.health != "expiring" { store.setHealth(account.id, "ok", nil) }
            let t = clock().timeIntervalSince1970
            return finish("ok", t + (c.cadence[stream] ?? KT.hour), note: nil) { $0.lastOkAt = KT.iso(t); $0.lastError = nil; $0.failures = 0 }
        } catch let e as KSyncError {
            switch e {
            case .quota(let until): return finish("deferred", until, note: e.description)
            case .rate(let after, _): return finish("deferred", now + max(after, KT.minute), note: e.description)
            case .offline: return finish("offline", now + 10 * KT.minute, note: e.description)
            case .auth(let m):
                store.setHealth(account.id, "expired", m)
                return finish("auth", now + 12 * KT.hour, note: m) { $0.lastError = m }
            case .failed(let m): return fail(m)
            }
        } catch {
            if (error as? URLError) != nil { return finish("offline", now + 10 * KT.minute, note: "No network; will retry") }
            return fail(String(describing: error))
        }

        func fail(_ m: String) -> String {
            let failures = laneBox.failures + 1
            store.setHealth(account.id, "error", m)
            return finish("error", now + min(5 * KT.minute * pow(2, Double(failures - 1)), 12 * KT.hour), note: m) { $0.lastError = m; $0.failures = failures }
        }
    }
}
