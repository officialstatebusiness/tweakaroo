import XCTest
@testable import Tweakaroo

/// A platform that always fails the same way.
private final class FailingConnector: KConnector {
    let platform = KPlatform.videoSite
    let streams: [KStream] = [.posts]
    let cadence: [KStream: Double] = [.posts: 3600]
    private let error: Error
    init(_ error: Error) { self.error = error }
    func pull(_ stream: KStream, _ p: KPull) async throws { throw error }
}

/// The planner, the store and the sync schedule, each on a fresh temporary database. No network.
final class PlannerAndSyncTests: XCTestCase {
    private var root: URL!
    private var store: KStore!
    private let now = Date(timeIntervalSince1970: 1_795_262_400)     // 2026-11-21 12:00 UTC

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tweakaroo-planner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = try KStore(path: root.appendingPathComponent("store.db").path)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: root)
    }

    private func account() -> KAccount {
        store.upsertAccount(platform: .videoSite, externalId: "sample", handle: "@sample", displayName: "Sample", linkKind: "oauth")
    }

    private func variant() -> KVariant? { KPlan.drafts(store.db).first?.variants.first }

    func testHashtagsAndCaptionOverrides() {
        XCTAssertEqual(KPlan.tags("##garden, #garden,,  diy\nhome"), "#garden #diy #home")
        XCTAssertEqual(KPlan.tags(" # , "), "")
        XCTAssertEqual(KPlan.finalCaption(base: "Base", baseTags: "a", caption: "Own words ", hashtags: ""), "Own words")
        XCTAssertEqual(KPlan.finalCaption(base: "", baseTags: "a", caption: nil, hashtags: nil), "#a")
    }

    func testSchedulingChangesStateButOtherEditsKeepTheTime() {
        let d = KPlan.create(store.db, title: "Window box", now: now)
        KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch())
        XCTAssertEqual(variant()?.state, "planned")
        let time = KT.iso(now.addingTimeInterval(3600))
        KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch(scheduledAt: .some(time)))
        XCTAssertEqual(variant()?.state, "scheduled")
        KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch(caption: .some("New words")))
        XCTAssertEqual(variant()?.scheduledAt, time)
        XCTAssertEqual(variant()?.state, "scheduled")
        KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch(scheduledAt: .some(nil)))
        XCTAssertNil(variant()?.scheduledAt)
        XCTAssertEqual(variant()?.state, "planned")
        XCTAssertEqual(variant()?.caption, "New words")
    }

    func testAPostedVariantStaysPostedWhenRescheduled() {
        let d = KPlan.create(store.db, title: "Window box", now: now)
        let v = KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch())
        KPlan.setState(store.db, v, "posted")
        KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch(scheduledAt: .some(KT.iso(now))))
        XCTAssertEqual(variant()?.state, "posted")
        XCTAssertNotNil(variant()?.postedAt)
    }

    func testRemindersComeDueOnTheirTimeAndNotBefore() {
        let d = KPlan.create(store.db, title: "Window box", now: now)
        let v = KPlan.setVariant(store.db, draft: d, platform: .videoSite, KPlan.Patch(scheduledAt: .some(KT.iso(now))))
        XCTAssertTrue(KPlan.takeDue(store.db, now: now.addingTimeInterval(-1)).isEmpty)
        XCTAssertEqual(KPlan.takeDue(store.db, now: now).map(\.id), [v])
        XCTAssertEqual(variant()?.state, "due")
    }

    func testRefreshCadenceSlowsAsPostsAge() {
        XCTAssertEqual(kMetricsCadence(0), 3600)
        XCTAssertEqual(kMetricsCadence(2 * 86_400), 6 * 3600)
        XCTAssertEqual(kMetricsCadence(14 * 86_400), 86_400)
        XCTAssertEqual(kMetricsCadence(90 * 86_400), 3 * 86_400)
    }

    func testAMissingProfileNumberKeepsTheLastOne() {
        let a = account()
        store.applyProfile(a.id, KProfileDraft(followers: 100, following: 5, totalViews: nil, postCount: nil), source: .api, observedAt: now)
        store.applyProfile(a.id, KProfileDraft(followers: nil, following: 6, totalViews: nil, postCount: nil), source: .api, observedAt: now.addingTimeInterval(60))
        let rows = store.db.rows("SELECT followers, following FROM profile_reading ORDER BY observed_at")
        XCTAssertEqual(rows.map { $0.i("followers") }, [100, 100])
        XCTAssertEqual(rows.map { $0.i("following") }, [5, 6])
    }

    func testAFailedInnerTransactionKeepsTheOuterWork() {
        struct Stop: Error {}
        let db = store.db
        db.tx {
            db.addSampleDraft("outer")
            try? db.tx { () throws -> Void in
                db.addSampleDraft("inner")
                throw Stop()
            }
        }
        XCTAssertEqual(db.rows("SELECT id FROM draft").map { $0.s("id") }, ["outer"])
    }

    func testBackgroundSyncLeavesQuotaForTheUser() throws {
        let quota = KQuota(store: store)
        XCTAssertNoThrow(try quota.spend(.photoApp, 160, now: now, manual: false))
        XCTAssertThrowsError(try quota.spend(.photoApp, 1, now: now, manual: false))
        XCTAssertNoThrow(try quota.spend(.photoApp, 40, now: now, manual: true))
        XCTAssertThrowsError(try quota.spend(.photoApp, 1, now: now, manual: true))
        XCTAssertEqual(quota.status(.photoApp, now: now)?.spent, 200)
        XCTAssertEqual(quota.status(.photoApp, now: now.addingTimeInterval(3600))?.spent, 0, "a new hour starts from nothing")
    }

    func testDailyQuotaResetsAtPacificMidnight() throws {
        let policy = try XCTUnwrap(KQuota.policies[.videoSite])
        XCTAssertEqual(KQuota.period(policy, now), "2026-11-21")
        XCTAssertEqual(KQuota.untilReset(policy, now), 20 * 3600, accuracy: 1)
    }

    func testRepeatedFailuresBackOffFurtherEachTime() async {
        let a = account()
        let time = now
        let engine = KSyncEngine(store: store, connectors: [FailingConnector(KSyncError.failed("boom"))], clock: { time })
        let first = await engine.runNow(a.id)
        XCTAssertEqual(first, ["error: 0 seen, 0 changed (boom)"])
        XCTAssertEqual(store.lane(a.id, .posts)?.nextDueAt, KT.iso(now.addingTimeInterval(300)))
        await engine.runNow(a.id)
        XCTAssertEqual(store.lane(a.id, .posts)?.failures, 2)
        XCTAssertEqual(store.lane(a.id, .posts)?.nextDueAt, KT.iso(now.addingTimeInterval(600)))
        XCTAssertEqual(store.account(a.id)?.health, "error")
    }

    func testBeingOfflineIsNotCountedAsAFailure() async {
        let a = account()
        let time = now
        let engine = KSyncEngine(store: store, connectors: [FailingConnector(URLError(.notConnectedToInternet))], clock: { time })
        await engine.runNow(a.id)
        XCTAssertEqual(store.lane(a.id, .posts)?.failures, 0)
        XCTAssertEqual(store.lane(a.id, .posts)?.nextDueAt, KT.iso(now.addingTimeInterval(600)))
    }

    func testClearingTheSampleLeavesRealDataAlone() {
        let mine = account()
        let draft = KPlan.create(store.db, title: "My own idea", now: now)
        KSample.load(store, now: now)
        XCTAssertGreaterThan(store.accounts().count, 1)
        KSample.clear(store)
        XCTAssertEqual(store.accounts().map(\.id), [mine.id])
        XCTAssertEqual(KPlan.drafts(store.db).map(\.id), [draft])
    }
}

private extension KDB {
    func addSampleDraft(_ id: String) {
        run("INSERT INTO draft (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)", id, id, "2026-11-21", "2026-11-21")
    }
}
