import Foundation

typealias KJSON = [String: Any]

private func n(_ v: Any?) -> Int? {
    if let x = v as? NSNumber { return x.intValue }
    if let s = v as? String { return Int(s) }
    return nil
}

// MARK: - Video site (data API v3 + analytics API v2)
//
// Data API quota: channels/playlistItems/videos/commentThreads cost 1 unit
// each, comments.insert 50. Analytics is metered separately. Sync only reads;
// the force-ssl scope exists only so replies can be posted from the Inbox.

struct KVideoSiteClient: Codable { var clientId: String; var clientSecret: String; var testingMode: Bool }
struct KVideoSiteTokens: Codable { var accessToken: String; var refreshToken: String; var expiresAt: Double; var scope: String; var grantedAt: Double }

final class KVideoSite: KConnector {
    static let clientEntry = "client:videoSite"
    static let scopes = ["https://www.googleapis.com/auth/youtube.readonly", "https://www.googleapis.com/auth/yt-analytics.readonly",
                         "https://www.googleapis.com/auth/youtube.force-ssl"]
    let platform = KPlatform.videoSite
    let streams: [KStream] = [.profile, .posts, .metrics, .comments, .audience]
    let cadence: [KStream: Double] = [.profile: 6 * KT.hour, .posts: KT.hour, .metrics: KT.hour, .comments: 2 * KT.hour, .audience: KT.day]
    private let vault: KVault
    private let quota: KQuota?
    private let api = "https://www.googleapis.com/youtube/v3"

    init(vault: KVault, quota: KQuota?) { self.vault = vault; self.quota = quota }

    func pull(_ stream: KStream, _ p: KPull) async throws {
        switch stream {
        case .profile: _ = try p.commit(try await profile(p))
        case .posts: try await posts(p)
        case .metrics: try await metrics(p)
        case .comments: try await comments(p)
        case .audience: _ = try p.commit(try await audience(p))
        }
    }

    static func duration(_ s: String?) -> Double? {
        guard let s, let m = s.range(of: #"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#, options: .regularExpression) else { return nil }
        let rx = try! NSRegularExpression(pattern: #"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#)
        guard let r = rx.firstMatch(in: s, range: NSRange(m, in: s)) else { return nil }
        func g(_ i: Int) -> Double { Range(r.range(at: i), in: s).flatMap { Double(s[$0]) } ?? 0 }
        return g(1) * 86400 + g(2) * 3600 + g(3) * 60 + g(4)
    }

    // No "is a Short" flag exists: 60 s or less, or tagged #shorts up to 3 min.
    static func video(_ v: KJSON) -> (KPostDraft, KMetrics) {
        let sn = v.obj("snippet"), st = v.obj("statistics")
        let dur = duration(v.obj("contentDetails").str("duration"))
        let tagged = "\(sn.str("title") ?? "") \(sn.str("description") ?? "")".range(of: #"#shorts\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let live = (sn.str("liveBroadcastContent") ?? "none") != "none"
        let kind: KPostKind = live ? .live : (dur.map { $0 <= 60 || (tagged && $0 <= 180) } ?? false) ? .short : .video
        let id = v.str("id") ?? ""
        let th = sn.obj("thumbnails")
        let thumb = (th.obj("medium").str("url") ?? th.obj("default").str("url") ?? th.obj("high").str("url"))
        return (KPostDraft(externalId: id, kind: kind, title: sn.str("title") ?? "", caption: sn.str("description") ?? "",
                           permalink: kind == .short ? "https://www.youtube.com/shorts/\(id)" : "https://www.youtube.com/watch?v=\(id)",
                           thumbnailUrl: thumb, publishedAt: sn.str("publishedAt") ?? KT.iso(0), durationS: dur),
                KMetrics(views: n(st["viewCount"]), likes: n(st["likeCount"]), comments: n(st["commentCount"]), shares: nil, saves: nil, watchSeconds: nil))
    }

    func profile(_ p: KPull) async throws -> KBatch {
        try p.spend(1)
        let r = try await get(p.account, "\(api)/channels", ["part": "snippet,statistics,contentDetails", "mine": "true"])
        guard let ch = r.arr("items").first else { throw KSyncError.auth("This provider sign-in has no video site channel") }
        let st = ch.obj("statistics")
        var b = KBatch()
        b.profile = KProfileDraft(followers: (st["hiddenSubscriberCount"] as? Bool) == true ? nil : n(st["subscriberCount"]), following: nil,
                                  totalViews: n(st["viewCount"]), postCount: n(st["videoCount"]))
        b.handle = ch.obj("snippet").str("customUrl")
        b.displayName = ch.obj("snippet").str("title")
        if let u = ch.obj("contentDetails").obj("relatedPlaylists").str("uploads") { b.meta = ["uploadsPlaylistId": u] }
        return b
    }

    // Newest first; routine runs stop at the first page of known videos, an
    // interrupted backfill resumes from its saved page token.
    private func posts(_ p: KPull) async throws {
        var uploads = p.account.meta["uploadsPlaylistId"]
        if uploads == nil { let b = try await profile(p); _ = try p.commit(b); uploads = b.meta["uploadsPlaylistId"] }
        guard let uploads else { return }
        let resuming = p.cursor != nil
        var token = p.cursor
        repeat {
            try p.spend(1)
            var q = ["part": "contentDetails", "playlistId": uploads, "maxResults": "50"]
            if let token { q["pageToken"] = token }
            let page = try await get(p.account, "\(api)/playlistItems", q)
            let ids = page.arr("items").compactMap { $0.obj("contentDetails").str("videoId") }
            let next = page.str("nextPageToken")
            if !resuming && !ids.isEmpty && p.knownPosts(ids).count == ids.count { return }
            var b = KBatch(cursor: next)
            if !ids.isEmpty {
                try p.spend(1)
                let vids = try await get(p.account, "\(api)/videos", ["part": "snippet,statistics,contentDetails", "id": ids.joined(separator: ",")])
                let mapped = vids.arr("items").map(Self.video)
                b.posts = mapped.map(\.0)
                b.metrics = mapped.map { ($0.0.externalId, $0.1) }
            }
            _ = try p.commit(b)
            token = next
        } while token != nil
    }

    private func metrics(_ p: KPull) async throws {
        for _ in 0..<10 {
            let due = p.duePosts(50)
            if due.isEmpty { return }
            try p.spend(1)
            let vids = try await get(p.account, "\(api)/videos", ["part": "statistics", "id": due.joined(separator: ",")])
            let got = Dictionary(vids.arr("items").map { ($0.str("id") ?? "", $0) }, uniquingKeysWith: { a, _ in a })
            _ = try p.commit(KBatch(metrics: due.map { id in (id, got[id].map { Self.video($0).1 } ?? .none) }))
        }
    }

    private func comments(_ p: KPull) async throws {
        let resuming = p.cursor != nil
        var token = p.cursor
        for _ in 0..<20 {
            try p.spend(1)
            var q = ["part": "snippet,replies", "allThreadsRelatedToChannelId": p.account.externalId, "maxResults": "100", "order": "time", "textFormat": "plainText"]
            if let token { q["pageToken"] = token }
            let r = try await get(p.account, "\(api)/commentThreads", q)
            var drafts: [KCommentDraft] = []
            for t in r.arr("items") {
                let sn = t.obj("snippet"), top = sn.obj("topLevelComment"), ts = top.obj("snippet"), vid = sn.str("videoId")
                func c(_ id: String, _ s: KJSON, parent: String?, replies: Int?) -> KCommentDraft {
                    let up = s.str("updatedAt"), pub = s.str("publishedAt") ?? KT.iso(Date())
                    return KCommentDraft(externalId: id, postExternalId: vid, parentExternalId: parent, authorName: s.str("authorDisplayName") ?? "unknown",
                                         authorExternalId: s.obj("authorChannelId").str("value"), body: s.str("textOriginal") ?? s.str("textDisplay") ?? "",
                                         likeCount: n(s["likeCount"]), replyCount: replies, publishedAt: pub, editedAt: up != pub ? up : nil)
                }
                if let tid = top.str("id") { drafts.append(c(tid, ts, parent: nil, replies: n(sn["totalReplyCount"]))) }
                for rp in t.obj("replies").arr("comments") { if let rid = rp.str("id") { drafts.append(c(rid, rp.obj("snippet"), parent: top.str("id"), replies: nil)) } }
            }
            let next = r.str("nextPageToken")
            let fb = try p.commit(KBatch(comments: drafts, cursor: next))
            guard let next else { return }
            if !resuming && fb.comments.fresh == 0 && fb.comments.changed == 0 { return }
            token = next
        }
    }

    private func audience(_ p: KPull) async throws -> KBatch {
        let end = Date(timeIntervalSince1970: p.now().timeIntervalSince1970 - 2 * KT.day)
        let start = Date(timeIntervalSince1970: end.timeIntervalSince1970 - 27 * KT.day)
        let ws = KT.dayKey(start), we = KT.dayKey(end)
        let base = ["ids": "channel==MINE", "startDate": ws, "endDate": we]
        let url = "https://youtubeanalytics.googleapis.com/v2/reports"
        func rows(_ r: KJSON) -> [KJSON] {
            let names = r.arr("columnHeaders").compactMap { $0.str("name") }
            return (r["rows"] as? [[Any]] ?? []).map { row in Dictionary(zip(names, row).map { ($0, $1) }, uniquingKeysWith: { a, _ in a }) }
        }
        let ag = rows(try await get(p.account, url, base.merging(["metrics": "viewerPercentage", "dimensions": "ageGroup,gender"]) { $1 }))
        let total = Double(n(rows(try await get(p.account, url, base.merging(["metrics": "views"]) { $1 })).first?["views"]) ?? 0)
        let countries = rows(try await get(p.account, url, base.merging(["metrics": "views", "dimensions": "country", "sort": "-views", "maxResults": "25"]) { $1 }))
        var out: [KSliceDraft] = []
        var byAge: [String: Double] = [:], byGender: [String: Double] = [:]
        let gname = ["female": "female", "male": "male", "user_specified": "other"]
        for r in ag {
            let age = (r.str("ageGroup") ?? "").replacingOccurrences(of: "age", with: "").replacingOccurrences(of: "-", with: "–")
            let g = gname[r.str("gender") ?? ""] ?? (r.str("gender") ?? "")
            let share = ((r["viewerPercentage"] as? NSNumber)?.doubleValue ?? 0) / 100
            out.append(KSliceDraft(dimension: "age_gender", bucket: "\(age)|\(g)", share: share, windowStart: ws, windowEnd: we))
            byAge[age, default: 0] += share; byGender[g, default: 0] += share
        }
        for (k, v) in byAge { out.append(KSliceDraft(dimension: "age", bucket: k, share: v, windowStart: ws, windowEnd: we)) }
        for (k, v) in byGender { out.append(KSliceDraft(dimension: "gender", bucket: k, share: v, windowStart: ws, windowEnd: we)) }
        if total > 0 {
            for r in countries { out.append(KSliceDraft(dimension: "country", bucket: r.str("country") ?? "", share: Double(n(r["views"]) ?? 0) / total, windowStart: ws, windowEnd: we)) }
        }
        return KBatch(audience: out)
    }

    // Posts a public reply under a comment; the caller confirms the text first.
    func reply(_ account: KAccount, parent: String, text: String) async throws -> (id: String, at: String, author: String) {
        guard let t = vault.get(account.vaultRef ?? "oauth:\(account.id)", as: KVideoSiteTokens.self), t.scope.contains("youtube.force-ssl") else {
            throw KSyncError.auth("This video site sign-in can't post replies yet. Reconnect the channel in Kristal › Accounts.")
        }
        try quota?.spend(.videoSite, 50, now: Date(), manual: true)
        let r = try await call(account, "\(api)/comments", ["part": "snippet"], method: "POST", body: ["snippet": ["parentId": parent, "textOriginal": text]])
        return (r.str("id") ?? KID.random("reply"), r.obj("snippet").str("publishedAt") ?? KT.iso(Date()), r.obj("snippet").str("authorDisplayName") ?? account.displayName)
    }

    // MARK: transport

    static func exchange(_ form: [String: String], prior: KVideoSiteTokens?) async throws -> KVideoSiteTokens {
        let r = try await KHTTP.send(KHTTP.request("https://oauth2.googleapis.com/token", method: "POST", form: form))
        guard r.status == 200, let at = r.json.str("access_token") else {
            let reason = r.json.str("error") ?? String(r.status)
            throw KSyncError.auth(reason == "invalid_grant" ? "The provider revoked or expired this sign-in; reconnect the channel" : "Provider sign-in failed: \(reason)")
        }
        let now = Date().timeIntervalSince1970
        return KVideoSiteTokens(accessToken: at, refreshToken: r.json.str("refresh_token") ?? prior?.refreshToken ?? "",
                             expiresAt: now + Double(n(r.json["expires_in"]) ?? 3600), scope: r.json.str("scope") ?? prior?.scope ?? "",
                             grantedAt: r.json.str("refresh_token") != nil ? now : (prior?.grantedAt ?? now))
    }

    private func token(_ a: KAccount, force: Bool) async throws -> String {
        let ref = a.vaultRef ?? "oauth:\(a.id)"
        guard let c = vault.get(Self.clientEntry, as: KVideoSiteClient.self), let t = vault.get(ref, as: KVideoSiteTokens.self) else {
            throw KSyncError.auth("No saved sign-in for this channel; reconnect it")
        }
        if !force && t.expiresAt - Date().timeIntervalSince1970 > 120 { return t.accessToken }
        let fresh = try await Self.exchange(["grant_type": "refresh_token", "refresh_token": t.refreshToken, "client_id": c.clientId, "client_secret": c.clientSecret], prior: t)
        try vault.put(ref, fresh)
        return fresh.accessToken
    }

    private func get(_ a: KAccount, _ url: String, _ q: [String: String]) async throws -> KJSON { try await call(a, url, q) }

    private func call(_ a: KAccount, _ url: String, _ q: [String: String], method: String = "GET", body: Any? = nil) async throws -> KJSON {
        for attempt in 0..<2 {
            let tok = try await token(a, force: attempt > 0)
            let r = try await KHTTP.send(KHTTP.request(url, method: method, query: q, headers: ["Authorization": "Bearer \(tok)"], json: body))
            if r.status == 401 && attempt == 0 { continue }
            if (200..<300).contains(r.status) { return r.json }
            let err = r.json.obj("error")
            let reason = err.arr("errors").first?.str("reason") ?? err.str("status") ?? String(r.status)
            if r.status == 401 { throw KSyncError.auth("The provider rejected the saved sign-in; reconnect the channel") }
            if reason == "quotaExceeded" || reason == "dailyLimitExceeded" {
                let until = quota?.exhaust(.videoSite, now: Date()) ?? Date().timeIntervalSince1970 + 6 * KT.hour
                throw KSyncError.rate(after: until - Date().timeIntervalSince1970, "The video site reports the daily quota is used up")
            }
            if r.status == 429 || reason.hasSuffix("ateLimitExceeded") {
                throw KSyncError.rate(after: Double(r.headers.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 15 * KT.minute, "The video site asked us to slow down")
            }
            if reason == "commentsDisabled" && method == "GET" { return ["items": []] }
            if reason == "forbidden" || reason == "insufficientPermissions" { throw KSyncError.auth("Missing permission (\(reason)); reconnect and approve all requested access") }
            throw KSyncError.failed("Video site \(r.status): \(err.str("message") ?? reason)")
        }
        throw KSyncError.auth("The provider rejected the refreshed sign-in")
    }

    static func connect(store: KStore, vault: KVault, open: @escaping (URL) -> Void) async throws -> KAccount {
        guard let c = vault.get(clientEntry, as: KVideoSiteClient.self) else { throw KSyncError.failed("Add your cloud OAuth client first") }
        let res = try await KLoopback.authorize(hexChallenge: false, open: open) { redirect, state, challenge in
            var u = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            u.queryItems = [("client_id", c.clientId), ("redirect_uri", redirect), ("response_type", "code"), ("scope", scopes.joined(separator: " ")),
                            ("code_challenge", challenge), ("code_challenge_method", "S256"), ("state", state), ("access_type", "offline"), ("prompt", "consent")]
                .map { URLQueryItem(name: $0.0, value: $0.1) }
            return u.url!
        }
        let tokens = try await exchange(["grant_type": "authorization_code", "code": res.code, "code_verifier": res.verifier, "redirect_uri": res.redirectUri,
                                         "client_id": c.clientId, "client_secret": c.clientSecret], prior: nil)
        let r = try await KHTTP.send(KHTTP.request("https://www.googleapis.com/youtube/v3/channels", query: ["part": "snippet,contentDetails", "mine": "true"],
                                                   headers: ["Authorization": "Bearer \(tokens.accessToken)"]))
        guard let ch = r.json.arr("items").first, let cid = ch.str("id") else { throw KSyncError.failed("Signed in, but that provider account has no video site channel") }
        let id = KID.stable("a", "videoSite", cid)
        try vault.put("oauth:\(id)", tokens)
        let a = store.upsertAccount(platform: .videoSite, externalId: cid, handle: ch.obj("snippet").str("customUrl") ?? cid,
                                    displayName: ch.obj("snippet").str("title") ?? cid, linkKind: "oauth", vaultRef: "oauth:\(id)",
                                    meta: ["uploadsPlaylistId": ch.obj("contentDetails").obj("relatedPlaylists").str("uploads") ?? ""])
        store.setHealth(a.id, "ok", nil)
        return a
    }
}

// MARK: - Short-video app (desktop login + display API v2)
//
// Offered: profile and follower counts, public videos with view/like/comment/
// share counts. Not offered: comments, saves, demographics (import those).
// Access tokens last 2 h; refresh tokens 180 days and rotate on every
// refresh, so the new pair is saved before anything else happens.

struct KShortVideoClient: Codable { var clientKey: String; var clientSecret: String }
struct KShortVideoTokens: Codable { var accessToken: String; var refreshToken: String; var expiresAt: Double; var refreshExpiresAt: Double; var scope: String; var openId: String; var grantedAt: Double }

final class KShortVideo: KConnector {
    static let clientEntry = "client:shortVideo"
    static let scopes = ["user.info.basic", "user.info.profile", "user.info.stats", "video.list"]
    let platform = KPlatform.shortVideo
    let streams: [KStream] = [.profile, .posts, .metrics]
    let cadence: [KStream: Double] = [.profile: 6 * KT.hour, .posts: KT.hour, .metrics: KT.hour]
    private let vault: KVault
    private let api = "https://open.tiktokapis.com/v2"
    private static let fields = "id,title,video_description,duration,cover_image_url,share_url,create_time,like_count,comment_count,share_count,view_count"

    init(vault: KVault) { self.vault = vault }

    func pull(_ stream: KStream, _ p: KPull) async throws {
        switch stream {
        case .profile: _ = try p.commit(try await profile(p.account))
        case .posts: try await posts(p)
        case .metrics: try await metrics(p)
        default: return
        }
    }

    func profile(_ a: KAccount) async throws -> KBatch {
        let d = try await call(a, "GET", "/user/info/?fields=open_id,display_name,username,avatar_url,follower_count,following_count,likes_count,video_count").obj("user")
        var b = KBatch(profile: KProfileDraft(followers: n(d["follower_count"]), following: n(d["following_count"]), totalViews: nil, postCount: n(d["video_count"])))
        b.handle = d.str("username").map { "@\($0)" }
        b.displayName = d.str("display_name")
        if let l = n(d["likes_count"]) { b.meta = ["totalLikes": String(l)] }
        return b
    }

    static func post(_ v: KJSON) -> KPostDraft {
        KPostDraft(externalId: v.str("id") ?? "", kind: .short, title: v.str("title") ?? "", caption: v.str("video_description") ?? "",
                   permalink: v.str("share_url"), thumbnailUrl: v.str("cover_image_url"), publishedAt: KT.iso(Double(n(v["create_time"]) ?? 0)),
                   durationS: n(v["duration"]).map(Double.init))
    }
    static func counts(_ v: KJSON) -> KMetrics {
        KMetrics(views: n(v["view_count"]), likes: n(v["like_count"]), comments: n(v["comment_count"]), shares: n(v["share_count"]), saves: nil, watchSeconds: nil)
    }

    private func posts(_ p: KPull) async throws {
        let resuming = p.cursor != nil
        var cursor = p.cursor
        for _ in 0..<100 {
            var body: KJSON = ["max_count": 20]
            if let c = cursor, let v = Int64(c) { body["cursor"] = v }
            let d = try await call(p.account, "POST", "/video/list/?fields=\(Self.fields)", body: body)
            let vids = d.arr("videos")
            let next = (d["has_more"] as? Bool) == true ? d.str("cursor") : nil
            let ids = vids.compactMap { $0.str("id") }
            if !resuming && !ids.isEmpty && p.knownPosts(ids).count == ids.count { return }
            _ = try p.commit(KBatch(posts: vids.map(Self.post), metrics: vids.map { ($0.str("id") ?? "", Self.counts($0)) }, cursor: next))
            guard let next else { return }
            cursor = next
        }
    }

    private func metrics(_ p: KPull) async throws {
        for _ in 0..<15 {
            let due = p.duePosts(20)
            if due.isEmpty { return }
            let d = try await call(p.account, "POST", "/video/query/?fields=id,like_count,comment_count,share_count,view_count", body: ["filters": ["video_ids": due]])
            let got = Dictionary(d.arr("videos").map { ($0.str("id") ?? "", $0) }, uniquingKeysWith: { a, _ in a })
            _ = try p.commit(KBatch(metrics: due.map { ($0, got[$0].map(Self.counts) ?? .none) }))
        }
    }

    static func tokens(_ form: [String: String]) async throws -> KShortVideoTokens {
        let r = try await KHTTP.send(KHTTP.request("https://open.tiktokapis.com/v2/oauth/token/", method: "POST", form: form))
        guard r.status == 200, let at = r.json.str("access_token") else {
            throw KSyncError.auth("Short-video app sign-in failed: \(r.json.str("error_description") ?? r.json.str("error") ?? String(r.status)). Reconnect the account.")
        }
        let now = Date().timeIntervalSince1970
        return KShortVideoTokens(accessToken: at, refreshToken: r.json.str("refresh_token") ?? "", expiresAt: now + Double(n(r.json["expires_in"]) ?? 7200),
                             refreshExpiresAt: now + Double(n(r.json["refresh_expires_in"]) ?? 180 * 86400), scope: r.json.str("scope") ?? "",
                             openId: r.json.str("open_id") ?? "", grantedAt: now)
    }

    private func token(_ a: KAccount, force: Bool) async throws -> String {
        let ref = a.vaultRef ?? "oauth:\(a.id)"
        guard let t = vault.get(ref, as: KShortVideoTokens.self), let c = vault.get(Self.clientEntry, as: KShortVideoClient.self) else {
            throw KSyncError.auth("No saved short-video app sign-in; reconnect the account")
        }
        let now = Date().timeIntervalSince1970
        if !force && t.expiresAt - now > 300 { return t.accessToken }
        if t.refreshExpiresAt <= now { throw KSyncError.auth("Short-video app sign-in expired after 180 days; reconnect the account") }
        var fresh = try await Self.tokens(["client_key": c.clientKey, "client_secret": c.clientSecret, "grant_type": "refresh_token", "refresh_token": t.refreshToken])
        if fresh.openId.isEmpty { fresh.openId = t.openId }
        fresh.grantedAt = t.grantedAt
        try vault.put(ref, fresh)
        return fresh.accessToken
    }

    private func call(_ a: KAccount, _ method: String, _ path: String, body: Any? = nil) async throws -> KJSON {
        for attempt in 0..<2 {
            let tok = try await token(a, force: attempt > 0)
            let r = try await KHTTP.send(KHTTP.request(api + path, method: method, headers: ["Authorization": "Bearer \(tok)"], json: body))
            let code = r.json.obj("error").str("code") ?? ((200..<300).contains(r.status) ? "ok" : String(r.status))
            if code == "ok" { return r.json.obj("data") }
            if (code == "access_token_invalid" || r.status == 401) && attempt == 0 { continue }
            if code == "rate_limit_exceeded" || r.status == 429 { throw KSyncError.rate(after: 15 * KT.minute, "The short-video app asked us to slow down") }
            if code.hasPrefix("scope_") { throw KSyncError.auth("A short-video app permission is missing; reconnect and approve all requested access") }
            if code == "access_token_invalid" { throw KSyncError.auth("The short-video app rejected the saved sign-in; reconnect the account") }
            throw KSyncError.failed("Short-video app \(code): \(r.json.obj("error").str("message") ?? String(r.status))")
        }
        throw KSyncError.auth("The short-video app rejected the refreshed sign-in")
    }

    static func connect(store: KStore, vault: KVault, open: @escaping (URL) -> Void) async throws -> KAccount {
        guard let c = vault.get(clientEntry, as: KShortVideoClient.self) else { throw KSyncError.failed("Add your short-video app client key and secret first") }
        let res = try await KLoopback.authorize(hexChallenge: true, open: open) { redirect, state, challenge in
            var u = URLComponents(string: "https://www.tiktok.com/v2/auth/authorize/")!
            u.queryItems = [("client_key", c.clientKey), ("response_type", "code"), ("scope", scopes.joined(separator: ",")), ("redirect_uri", redirect),
                            ("state", state), ("code_challenge", challenge), ("code_challenge_method", "S256")].map { URLQueryItem(name: $0.0, value: $0.1) }
            return u.url!
        }
        let t = try await tokens(["client_key": c.clientKey, "client_secret": c.clientSecret, "code": res.code, "grant_type": "authorization_code",
                                  "redirect_uri": res.redirectUri, "code_verifier": res.verifier])
        let id = KID.stable("a", "shortVideo", t.openId)
        try vault.put("oauth:\(id)", t)
        let a = store.upsertAccount(platform: .shortVideo, externalId: t.openId, handle: "Short-video app", displayName: "Short-video app", linkKind: "oauth", vaultRef: "oauth:\(id)")
        let b = try await KShortVideo(vault: vault).profile(a)
        store.patchAccount(a.id, handle: b.handle, displayName: b.displayName, meta: b.meta)
        if let pr = b.profile { store.applyProfile(a.id, pr, source: .api, observedAt: Date()) }
        store.setHealth(a.id, "ok", nil)
        return store.account(a.id)!
    }
}

// MARK: - Photo app (its API with its own login)
//
// Business/Creator accounts, no linked page needed. The provider only accepts
// registered https redirect pages, so instead of a sign-in loop the user
// pastes a long-lived token generated for their own account in the provider's
// app dashboard. It lasts 60 days and is refreshed once a day old with under 50
// days left. `views` replaces the deprecated `impressions`; per-post saves
// are `saved`; albums have no per-post insights; demographics need 100+
// followers and list the top 45 groups.

struct KPhotoAppTokens: Codable { var accessToken: String; var expiresAt: Double; var estimated: Bool; var grantedAt: Double; var userId: String }

struct KGraphError: Error, CustomStringConvertible { let code: Int; let message: String; var description: String { "Photo app \(code): \(message)" } }

final class KPhotoApp: KConnector {
    let platform = KPlatform.photoApp
    let streams: [KStream] = [.profile, .posts, .metrics, .comments, .audience]
    let cadence: [KStream: Double] = [.profile: 6 * KT.hour, .posts: KT.hour, .metrics: KT.hour, .comments: 2 * KT.hour, .audience: KT.day]
    static let graph = "https://graph.instagram.com"
    static let version = "v23.0"
    private let vault: KVault
    private let quota: KQuota?
    private static let mediaFields = "id,caption,media_type,media_product_type,permalink,thumbnail_url,media_url,timestamp,like_count,comments_count"

    init(vault: KVault, quota: KQuota?) { self.vault = vault; self.quota = quota }

    func pull(_ stream: KStream, _ p: KPull) async throws {
        switch stream {
        case .profile:
            try p.spend(1)
            let me = try await call(p.account, "/me", ["fields": "user_id,username,name,followers_count,follows_count,media_count"])
            var b = KBatch(profile: KProfileDraft(followers: n(me["followers_count"]), following: n(me["follows_count"]), totalViews: nil, postCount: n(me["media_count"])))
            b.handle = me.str("username").map { "@\($0)" }
            b.displayName = me.str("name")
            _ = try p.commit(b)
        case .posts: try await posts(p)
        case .metrics: try await metrics(p)
        case .comments: try await comments(p)
        case .audience: try await audience(p)
        }
    }

    static func post(_ m: KJSON) -> KPostDraft {
        let product = m.str("media_product_type"), type = m.str("media_type")
        let kind: KPostKind = product == "STORY" ? .story : product == "REELS" ? .clip : type == "CAROUSEL_ALBUM" ? .carousel : type == "VIDEO" ? .video : .image
        let ts = KT.parse(m.str("timestamp")) ?? Date()
        return KPostDraft(externalId: m.str("id") ?? "", kind: kind, title: "", caption: m.str("caption") ?? "", permalink: m.str("permalink"),
                          thumbnailUrl: m.str("thumbnail_url") ?? (type == "VIDEO" ? nil : m.str("media_url")), publishedAt: KT.iso(ts), durationS: nil,
                          expiresAt: kind == .story ? KT.iso(ts.addingTimeInterval(KT.day)) : nil)
    }

    private func posts(_ p: KPull) async throws {
        let uid = p.account.externalId
        let resuming = p.cursor != nil
        if !resuming {
            // Stories vanish after 24 h, so they're read on every run.
            try p.spend(1)
            let st = (try? await call(p.account, "/\(uid)/stories", ["fields": "id,caption,media_type,permalink,thumbnail_url,media_url,timestamp"])) ?? [:]
            let list = st.arr("data").map { var m = $0; m["media_product_type"] = "STORY"; return m }
            if !list.isEmpty { _ = try p.commit(KBatch(posts: list.map(Self.post))) }
        }
        var after = p.cursor
        for _ in 0..<60 {
            try p.spend(1)
            var q = ["fields": Self.mediaFields, "limit": "50"]
            if let after { q["after"] = after }
            let r = try await call(p.account, "/\(uid)/media", q)
            let items = r.arr("data")
            let next = r.obj("paging")["next"] != nil ? r.obj("paging").obj("cursors").str("after") : nil
            let ids = items.compactMap { $0.str("id") }
            if !resuming && !ids.isEmpty && p.knownPosts(ids).count == ids.count { return }
            _ = try p.commit(KBatch(posts: items.map(Self.post), metrics: items.map {
                ($0.str("id") ?? "", KMetrics(views: nil, likes: n($0["like_count"]), comments: n($0["comments_count"]), shares: nil, saves: nil, watchSeconds: nil))
            }, cursor: next))
            guard let next else { return }
            after = next
        }
    }

    // One insights call per due post, picked by the decaying cadence, so the
    // hourly budget goes to posts that are actually moving.
    private func metrics(_ p: KPull) async throws {
        var out: [(String, KMetrics)] = []
        for id in p.duePosts(40) {
            try p.spend(1)
            let kind = p.postKind(id)
            do {
                if kind == .carousel {
                    let m = try await call(p.account, "/\(id)", ["fields": "like_count,comments_count"])
                    out.append((id, KMetrics(views: nil, likes: n(m["like_count"]), comments: n(m["comments_count"]), shares: nil, saves: nil, watchSeconds: nil)))
                } else {
                    let metric = kind == .story ? "views,reach,shares,replies" : "views,reach,likes,comments,shares,saved"
                    let r = try await call(p.account, "/\(id)/insights", ["metric": metric])
                    func v(_ name: String) -> Int? {
                        guard let row = r.arr("data").first(where: { $0.str("name") == name }) else { return nil }
                        return n((row["values"] as? [KJSON])?.first?["value"]) ?? n(row.obj("total_value")["value"])
                    }
                    out.append((id, KMetrics(views: v("views"), likes: v("likes"), comments: v("comments") ?? v("replies"), shares: v("shares"), saves: v("saved"), watchSeconds: nil)))
                }
            } catch let e as KGraphError where e.code == 10 || e.code == 100 {
                // Too few viewers, deleted media, or an expired story.
                out.append((id, .none))
            }
            if out.count == 10 { _ = try p.commit(KBatch(metrics: out)); out = [] }
        }
        if !out.isEmpty { _ = try p.commit(KBatch(metrics: out)) }
    }

    private func comments(_ p: KPull) async throws {
        let owner = p.account.handle.replacingOccurrences(of: "@", with: "")
        for id in p.recentPosts(days: 30, limit: 40).filter({ p.postKind($0) != .story }).prefix(15) {
            try p.spend(1)
            let r: KJSON
            do { r = try await call(p.account, "/\(id)/comments", ["fields": "id,text,username,timestamp,like_count,replies{id,text,username,timestamp,like_count}", "limit": "50"]) }
            catch let e as KGraphError where e.code == 100 { continue }
            var drafts: [KCommentDraft] = []
            for c in r.arr("data") {
                let cid = c.str("id") ?? ""
                drafts.append(KCommentDraft(externalId: cid, postExternalId: id, parentExternalId: nil, authorName: c.str("username") ?? "unknown",
                                            authorExternalId: c.str("username"), body: c.str("text") ?? "", likeCount: n(c["like_count"]),
                                            replyCount: c.obj("replies").arr("data").count, publishedAt: KT.iso(KT.parse(c.str("timestamp")) ?? Date()), editedAt: nil))
                for x in c.obj("replies").arr("data") {
                    drafts.append(KCommentDraft(externalId: x.str("id") ?? "", postExternalId: id, parentExternalId: cid, authorName: x.str("username") ?? "unknown",
                                                authorExternalId: x.str("username"), body: x.str("text") ?? "", likeCount: n(x["like_count"]), replyCount: nil,
                                                publishedAt: KT.iso(KT.parse(x.str("timestamp")) ?? Date()), editedAt: nil))
                }
            }
            if !drafts.isEmpty { _ = try p.commit(KBatch(comments: drafts, commentOwner: owner)) }
        }
    }

    private func audience(_ p: KPull) async throws {
        let we = KT.dayKey(p.now()), ws = KT.dayKey(p.now().addingTimeInterval(-30 * KT.day))
        var slices: [KSliceDraft] = []
        let gender = ["F": "female", "M": "male", "U": "other"]
        for breakdown in ["age", "gender", "country", "city"] {
            try p.spend(1)
            let r: KJSON
            do {
                r = try await call(p.account, "/\(p.account.externalId)/insights", ["metric": "follower_demographics", "period": "lifetime", "metric_type": "total_value",
                                                                                   "timeframe": "this_month", "breakdown": breakdown])
            } catch let e as KGraphError where e.code == 10 || e.code == 100 { continue }
            let results = (r.arr("data").first?.obj("total_value").arr("breakdowns").first?.arr("results")) ?? []
            let total = results.reduce(0.0) { $0 + Double(n($1["value"]) ?? 0) }
            guard total > 0 else { continue }
            for x in results {
                let raw = (x["dimension_values"] as? [Any])?.first.map { "\($0)" } ?? ""
                let bucket = breakdown == "gender" ? gender[raw] ?? raw : breakdown == "age" ? raw.replacingOccurrences(of: "-", with: "–").replacingOccurrences(of: "+", with: "–") : raw
                slices.append(KSliceDraft(dimension: breakdown, bucket: bucket, share: Double(n(x["value"]) ?? 0) / total, windowStart: ws, windowEnd: we))
            }
        }
        _ = try p.commit(KBatch(audience: slices))
    }

    func reply(_ a: KAccount, comment: String, text: String) async throws -> String {
        try quota?.spend(.photoApp, 1, now: Date(), manual: true)
        return try await call(a, "/\(comment)/replies", ["message": text], method: "POST").str("id") ?? KID.random("reply")
    }

    private func token(_ a: KAccount) async throws -> String {
        let ref = a.vaultRef ?? "oauth:\(a.id)"
        guard var t = vault.get(ref, as: KPhotoAppTokens.self) else { throw KSyncError.auth("No saved photo app token; reconnect the account") }
        let now = Date().timeIntervalSince1970
        if t.expiresAt <= now { throw KSyncError.auth("The photo app token expired; generate a new one in the provider's app dashboard") }
        if now - t.grantedAt > KT.day && t.expiresAt - now < 50 * KT.day {
            let r = try await KHTTP.send(KHTTP.request("\(Self.graph)/refresh_access_token", query: ["grant_type": "ig_refresh_token", "access_token": t.accessToken]))
            if r.status == 200, let fresh = r.json.str("access_token") {
                t = KPhotoAppTokens(accessToken: fresh, expiresAt: now + Double(n(r.json["expires_in"]) ?? 60 * 86400), estimated: false, grantedAt: now, userId: t.userId)
                try vault.put(ref, t)
            }
        }
        return t.accessToken
    }

    static func parse(_ r: KHTTP.Reply) throws -> KJSON {
        if (200..<300).contains(r.status) && r.json["error"] == nil { return r.json }
        let e = r.json.obj("error")
        let code = n(e["code"]) ?? r.status
        let msg = e.str("message") ?? String(r.status)
        if code == 190 { throw KSyncError.auth("The photo app rejected the token (expired or revoked); paste a new one from the provider's app dashboard") }
        if [4, 17, 32, 613].contains(code) || r.status == 429 { throw KSyncError.rate(after: KT.hour, "The photo app hourly call limit reached") }
        if code == 200 || (code == 10 && msg.lowercased().contains("permission")) { throw KSyncError.auth("Photo app permission missing: \(msg)") }
        throw KGraphError(code: code, message: msg)
    }

    private func call(_ a: KAccount, _ path: String, _ q: [String: String], method: String = "GET") async throws -> KJSON {
        var q = q
        q["access_token"] = try await token(a)
        return try Self.parse(try await KHTTP.send(KHTTP.request("\(Self.graph)/\(Self.version)\(path)", method: method, query: q)))
    }

    static func connect(store: KStore, vault: KVault, token: String) async throws -> KAccount {
        let tok = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tok.count >= 20 else { throw KSyncError.failed("That doesn't look like a photo app access token") }
        let me = try parse(try await KHTTP.send(KHTTP.request("\(graph)/\(version)/me", query: ["fields": "user_id,username,name,account_type,followers_count,follows_count,media_count", "access_token": tok])))
        guard let uid = me.str("user_id") else { throw KSyncError.failed("The photo app didn't return an account for this token") }
        let id = KID.stable("a", "photoApp", uid)
        let now = Date().timeIntervalSince1970
        try vault.put("oauth:\(id)", KPhotoAppTokens(accessToken: tok, expiresAt: now + 60 * KT.day, estimated: true, grantedAt: now, userId: uid))
        let a = store.upsertAccount(platform: .photoApp, externalId: uid, handle: "@\(me.str("username") ?? uid)", displayName: me.str("name") ?? me.str("username") ?? uid,
                                    linkKind: "oauth", vaultRef: "oauth:\(id)", meta: ["accountType": me.str("account_type") ?? ""])
        store.applyProfile(a.id, KProfileDraft(followers: n(me["followers_count"]), following: n(me["follows_count"]), totalViews: nil, postCount: n(me["media_count"])), source: .api, observedAt: Date())
        store.setHealth(a.id, "ok", nil)
        return a
    }
}
