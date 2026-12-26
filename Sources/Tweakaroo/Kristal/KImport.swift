import Foundation
import CryptoKit

// Manual import: the way in for anything a live connection doesn't cover
// (the microblog app, personal photo-app accounts, short-video app comments and
// audience, DMs). A file
// is read, its columns are matched to model fields by name, the preview is
// shown, and rows go through the same apply functions a live sync uses.
// The file's SHA-256 is recorded per account, so importing the same export
// twice changes nothing.

typealias KTRow = [String: String]

enum KTabular {
    // A small state machine: quotes, doubled quotes, embedded newlines, BOM,
    // and whichever of , ; or tab dominates the header line.
    static func csv(_ text: String) -> [KTRow] {
        var src = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        if src.last != "\n" { src.append("\n") }
        let first = String(src.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" })
        let delim: Character = ([",", ";", "\t"] as [Character]).max { a, b in first.filter { $0 == a }.count < first.filter { $0 == b }.count }!
        var records: [[String]] = [], rec: [String] = [], field = "", quoted = false
        var i = 0
        while i < src.count {
            let ch = src[i]
            if quoted {
                if ch == "\"" { if i + 1 < src.count && src[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false } }
                else { field.append(ch) }
            } else if ch == "\"" && field.isEmpty { quoted = true }
            else if ch == delim { rec.append(field); field = "" }
            else if ch == "\n" || ch == "\r" || ch == "\r\n" {
                if ch == "\r" && i + 1 < src.count && src[i + 1] == "\n" { i += 1 }
                rec.append(field); records.append(rec); rec = []; field = ""
            } else { field.append(ch) }
            i += 1
        }
        let rows = records.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let header = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces) }) else { return [] }
        return rows.dropFirst().map { r in
            Dictionary(header.enumerated().map { col, name in (name, col < r.count ? r[col].trimmingCharacters(in: .whitespaces) : "") }, uniquingKeysWith: { a, _ in a })
        }
    }

    // JSON exports: take the largest array of objects anywhere in the
    // document and flatten nested objects and one-item arrays to dotted keys.
    static func json(_ data: Data) -> [KTRow] {
        guard let doc = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var best: [[String: Any]] = []
        func visit(_ v: Any, _ depth: Int) {
            guard depth <= 6 else { return }
            if let a = v as? [Any] {
                let objs = a.compactMap { $0 as? [String: Any] }
                if objs.count > best.count { best = objs }
                for x in a.prefix(3) { visit(x, depth + 1) }
            } else if let o = v as? [String: Any] { for x in o.values { visit(x, depth + 1) } }
        }
        visit(doc, 0)
        return best.map { o in var r = KTRow(); flatten(o, "", &r, 0); return r }
    }

    private static func flatten(_ v: Any, _ prefix: String, _ out: inout KTRow, _ depth: Int) {
        if let a = v as? [Any] {
            if a.count == 1 { flatten(a[0], prefix, &out, depth + 1) }
            else if a.allSatisfy({ !($0 is [String: Any]) && !($0 is [Any]) }) { out[prefix] = a.map { "\($0)" }.joined(separator: " ") }
            return
        }
        if let o = v as? [String: Any], depth < 5 {
            for (k, x) in o { flatten(x, prefix.isEmpty ? k : "\(prefix).\(k)", &out, depth + 1) }
            return
        }
        if v is NSNull { return }
        out[prefix] = (v as? NSNumber).map { $0.stringValue } ?? "\(v)"
    }

    static func count(_ raw: String?) -> Int? {
        guard var s = raw?.lowercased().replacingOccurrences(of: " ", with: ""), !s.isEmpty, s != "-", s != "n/a", s != "—" else { return nil }
        if s.hasSuffix("%") { s.removeLast() }
        guard let m = s.range(of: #"^([\d.,]+)([kmb])?$"#, options: .regularExpression), m == s.startIndex..<s.endIndex else { return nil }
        let suffix = s.last.flatMap { "kmb".contains($0) ? $0 : nil }
        var body = suffix == nil ? s : String(s.dropLast())
        var v: Double?
        if suffix != nil { v = Double(body.replacingOccurrences(of: ",", with: ".")) }
        else if body.range(of: #"^\d{1,3}([.,]\d{3})+$"#, options: .regularExpression) != nil { body = body.filter(\.isNumber); v = Double(body) }
        else { v = Double(body.replacingOccurrences(of: ",", with: ".")) }
        guard let v else { return nil }
        let mult: Double = suffix == "k" ? 1e3 : suffix == "m" ? 1e6 : suffix == "b" ? 1e9 : 1
        // nil, not a crash, for a number too large to hold.
        return Int(exactly: (v * mult).rounded())
    }

    static func share(_ raw: String?) -> Double? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty,
              let n = Double(raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".")), n.isFinite else { return nil }
        return raw.contains("%") || n > 1 ? n / 100 : n
    }

    static func duration(_ raw: String?) -> Double? {
        guard let s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let seconds: Double?
        if s.range(of: #"^\d+(:\d{1,2}){1,2}$"#, options: .regularExpression) != nil {
            seconds = s.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        } else {
            seconds = Double(s.hasSuffix("s") ? String(s.dropLast()) : s)
        }
        // Double() also reads "nan" and "inf", which crash the app where a duration is made into an Int.
        return seconds.flatMap { $0 >= 0 && $0 < 1e9 ? $0 : nil }
    }

    static func date(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.count == 10, let n = Double(s), s.allSatisfy(\.isNumber) { return KT.iso(n) }
        if s.count == 13, let n = Double(s), s.allSatisfy(\.isNumber) { return KT.iso(n / 1000) }
        // Month first, with "/" or "-". [0-9], not \d: \d also matches other scripts' digits, which Int() can't read.
        let us = try! NSRegularExpression(pattern: #"^([0-9]{1,2})[/-]([0-9]{1,2})[/-]([0-9]{2,4})(?:[ ,T]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?\s*([ap]m)?)?$"#, options: .caseInsensitive)
        if let m = us.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) {
            func g(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
            guard var year = g(3).flatMap({ Int($0) }), var hour = Int(g(4) ?? "0") else { return nil }
            if year < 100 { year += 2000 }
            let ap = g(7)?.lowercased()
            if ap == "pm" && hour < 12 { hour += 12 }
            if ap == "am" && hour == 12 { hour = 0 }
            var c = DateComponents(); c.year = year; c.month = Int(g(1)!); c.day = Int(g(2)!); c.hour = hour; c.minute = Int(g(5) ?? "0"); c.second = Int(g(6) ?? "0")
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            // The calendar is lenient: month 25 or 30 February would roll over into a real but wrong
            // date. A date that cannot exist is rejected instead, so that row is skipped.
            guard let d = cal.date(from: c) else { return nil }
            let back = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
            guard back.year == c.year, back.month == c.month, back.day == c.day,
                  back.hour == c.hour, back.minute == c.minute, back.second == c.second else { return nil }
            return KT.iso(d)
        }
        if let d = KT.parse(s) { return KT.iso(d) }
        for f in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "MMM d, yyyy", "d MMM yyyy", "EEE MMM dd HH:mm:ss Z yyyy"] {
            let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.timeZone = TimeZone(identifier: "UTC"); df.dateFormat = f
            if let d = df.date(from: s) { return KT.iso(d) }
        }
        return nil
    }
}

// MARK: - Direct messages from data exports
//
// Recognised by structure, not file name: per-conversation files with
// `participants` + `messages[{sender_name, timestamp_ms, content}]`; an archive
// script assigning a `direct_messages` array to a global; or a nested
// "Chat History with <name>:" map of {Date, From, Content}. Text that was
// double-encoded (UTF-8 read as Latin-1, "Ã©") is repaired.
enum KMessages {
    struct Msg { var sender: String; var at: String; var body: String }
    struct Thread { var id: String; var label: String; var participants: [String]; var messages: [Msg] }

    static func repair(_ s: String) -> String {
        guard s.range(of: "[ÃÂâð][\u{80}-\u{ff}]", options: .regularExpression) != nil, s.unicodeScalars.allSatisfy({ $0.value <= 0xff }) else { return s }
        let bytes = s.unicodeScalars.map { UInt8($0.value) }
        guard let fixed = String(bytes: bytes, encoding: .utf8), !fixed.contains("\u{FFFD}") else { return s }
        return fixed
    }

    static func parse(_ data: Data) -> [Thread] {
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if let r = text.range(of: #"^\s*window\.YTD\.direct_messages(?:_group)?\.part\d+\s*=\s*"#, options: .regularExpression) {
            guard let arr = try? JSONSerialization.jsonObject(with: Data(text[r.upperBound...].utf8)) as? [[String: Any]] else { return [] }
            return arr.compactMap { $0.obj("dmConversation").isEmpty ? nil : $0.obj("dmConversation") }.map { conv in
                let msgs = conv.arr("messages").map { $0.obj("messageCreate") }.filter { !$0.isEmpty }
                var people: [String] = []
                for m in msgs { for k in ["senderId", "recipientId"] { if let p = m.str(k), !people.contains(p) { people.append(p) } } }
                return Thread(id: conv.str("conversationId") ?? "", label: "Conversation \(conv.str("conversationId") ?? "")", participants: people,
                              messages: msgs.map { Msg(sender: $0.str("senderId") ?? "", at: KT.iso(KT.parse($0.str("createdAt")) ?? Date()), body: $0.str("text") ?? "") })
            }
        }
        guard let doc = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [] }
        let msgs = doc.arr("messages")
        if msgs.contains(where: { $0["sender_name"] != nil }) {
            let parts = doc.arr("participants").map { repair($0.str("name") ?? "") }
            let label = repair(doc.str("title") ?? parts.joined(separator: ", "))
            return [Thread(id: doc.str("thread_path") ?? doc.str("thread_id") ?? label, label: label, participants: parts, messages: msgs.compactMap { m in
                let body: String
                if let c = m["content"] as? String { body = repair(c) }
                else if let l = m.obj("share").str("link") { body = "[shared] \(l)" }
                else if m["photos"] != nil || m["videos"] != nil || m["audio_files"] != nil { body = "[attachment]" }
                else { return nil }
                return Msg(sender: repair(m.str("sender_name") ?? ""), at: KT.iso(Double(m.num("timestamp_ms") ?? 0) / 1000), body: body)
            })]
        }
        var found: [Thread] = []
        func visit(_ v: Any, _ depth: Int) {
            guard depth <= 6, let o = v as? [String: Any] else { return }
            for (k, x) in o {
                if let r = k.range(of: #"^(?i)chat history with (.+?):?$"#, options: .regularExpression), let rows = x as? [[String: Any]] {
                    _ = r
                    let name = k.replacingOccurrences(of: #"^(?i)chat history with "#, with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: ":"))
                    let list = rows.filter { $0["From"] != nil }
                    var people: [String] = []
                    for r in list { if let f = r.str("From"), !people.contains(f) { people.append(f) } }
                    found.append(Thread(id: name, label: name, participants: people, messages: list.map {
                        let d = ($0.str("Date") ?? "").replacingOccurrences(of: " ", with: "T")
                        return Msg(sender: $0.str("From") ?? "", at: KT.iso(KT.parse(d.contains("Z") || d.contains("+") ? d : d + "Z") ?? Date()), body: $0.str("Content") ?? $0.str("Message") ?? "")
                    }))
                } else { visit(x, depth + 1) }
            }
        }
        visit(doc, 0)
        return found
    }

    // The owner is whoever matches the account's handle or name, or else the
    // one participant present in every conversation.
    static func owner(_ threads: [Thread], handle: String, name: String) -> Set<String> {
        let norm = { (s: String) in s.lowercased().replacingOccurrences(of: "@", with: "").trimmingCharacters(in: .whitespaces) }
        let names: Set<String> = [norm(handle), norm(name)]
        let all = Set(threads.flatMap { $0.participants + $0.messages.map(\.sender) })
        let direct = all.filter { names.contains(norm($0)) }
        if !direct.isEmpty { return direct }
        if threads.count >= 2 {
            var counts: [String: Int] = [:]
            for t in threads { for p in Set(t.participants + t.messages.map(\.sender)) { counts[p, default: 0] += 1 } }
            let everywhere = counts.filter { $0.value == threads.count }.map(\.key)
            if everywhere.count == 1 { return Set(everywhere) }
        }
        return []
    }
}

// MARK: - Import pipeline

enum KImport {
    enum Field: String, CaseIterable {
        case externalId, permalink, title, caption, publishedAt, kind, durationS, views, likes, comments, shares, saves, handle, followedAt, share
        case age, gender, country, city, hour, weekday
    }

    // Headers are compared lowercased with everything but letters and digits removed.
    static let synonyms: [Field: [String]] = [
        .externalId: ["id", "postid", "videoid", "mediaid", "contentid", "tweetid", "itemid"],
        .permalink: ["link", "url", "permalink", "postlink", "videolink", "sharelink", "href", "tweetpermalink"],
        .title: ["title", "videotitle", "name"],
        .caption: ["caption", "description", "text", "tweettext", "posttext", "tweet", "body"],
        .publishedAt: ["date", "publishedat", "published", "posttime", "createtime", "createdat", "time", "posted", "publishtime", "datetime", "uploaddate", "videopublishtime", "publishdate"],
        .kind: ["type", "posttype", "mediatype", "format", "kind", "contenttype"],
        .durationS: ["duration", "durationsec", "durationseconds", "length", "videolength", "videoduration"],
        .views: ["views", "videoviews", "plays", "viewcount", "totalplays", "videoplays", "totalviews"],
        .likes: ["likes", "likecount", "hearts", "reactions", "favorites", "favoritecount", "totallikes"],
        .comments: ["comments", "commentcount", "replies", "replycount", "totalcomments"],
        .shares: ["shares", "sharecount", "retweets", "reposts", "retweetcount", "totalshares"],
        .saves: ["saves", "savecount", "bookmarks", "saved", "favoritescollected"],
        .handle: ["username", "handle", "value", "account", "user", "screenname"],
        .followedAt: ["timestamp", "followedat", "followdate", "datefollowed"],
        .share: ["percentage", "percent", "share", "viewerpercentage", "distribution", "pct", "audienceshare"],
        .age: ["age", "agegroup", "agerange", "ages"], .gender: ["gender", "sex"],
        .country: ["country", "territory", "countryregion", "location", "topcountries", "region"], .city: ["city", "topcities"],
        .hour: ["hour", "hourofday", "activehour"], .weekday: ["weekday", "dayofweek"],
    ]

    struct Preview {
        var path: URL
        var fileName: String
        var digest: String
        var shape: String
        var columns: [Field: String]
        var unmatched: [String]
        var rowCount: Int
        var observedAt: Date
        var rows: [KTRow]
        var threads: [KMessages.Thread]
    }

    static func squash(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func read(_ url: URL) throws -> Preview {
        let data = try Data(contentsOf: url)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? Date()
        let ext = url.pathExtension.lowercased()
        let threads = ext == "json" || ext == "js" ? KMessages.parse(data) : []
        if !threads.isEmpty {
            return Preview(path: url, fileName: url.lastPathComponent, digest: digest, shape: "messages", columns: [:], unmatched: [],
                           rowCount: threads.reduce(0) { $0 + $1.messages.count }, observedAt: mtime, rows: [], threads: threads)
        }
        let rows = ext == "json" ? KTabular.json(data) : KTabular.csv(String(decoding: data, as: UTF8.self))
        var headers: [String] = []
        for r in rows { for k in r.keys.sorted() where !headers.contains(k) { headers.append(k) } }
        var cols: [Field: String] = [:]
        for f in Field.allCases {
            for h in headers where !cols.values.contains(h) {
                let leaf = squash(String(h.split(separator: ".").last ?? Substring(h)))
                if synonyms[f, default: []].contains(squash(h)) || synonyms[f, default: []].contains(leaf) { cols[f] = h; break }
            }
        }
        let metricCols = [Field.views, .likes, .comments, .shares, .saves].filter { cols[$0] != nil }.count
        let dims = [Field.age, .gender, .country, .city, .hour, .weekday].filter { cols[$0] != nil }
        let shape: String
        if !dims.isEmpty && cols[.share] != nil && metricCols == 0 { shape = "audience" }
        else if metricCols > 0 || ((cols[.externalId] != nil || cols[.permalink] != nil) && cols[.publishedAt] != nil) { shape = "posts" }
        else if cols[.handle] != nil { shape = "followers" }
        else { shape = "unknown" }
        // Exports rarely say when they were produced; the file's modified time
        // is the closest honest stand-in, and the preview says so.
        return Preview(path: url, fileName: url.lastPathComponent, digest: digest, shape: shape, columns: cols,
                       unmatched: headers.filter { !cols.values.contains($0) }, rowCount: rows.count, observedAt: mtime, rows: rows, threads: [])
    }

    static func kindFrom(_ raw: String?, _ dur: Double?, _ platform: KPlatform) -> KPostKind {
        let s = (raw ?? "").lowercased()
        for (needle, k) in [("story", KPostKind.story), ("reel", .clip), ("carousel", .carousel), ("album", .carousel), ("image", .image), ("photo", .image),
                            ("live", .live), ("short", .short), ("text", .text), ("tweet", .text)] where s.contains(needle) { return k }
        switch platform {
        case .shortVideo: return .short
        case .photoApp: return dur != nil ? .clip : .image
        case .microblog: return .text
        default: return (dur ?? 999) <= 60 ? .short : .video
        }
    }

    /// The post's id as its link gives it: the `v` of a ".../watch?v=" link, else the last part of the path.
    static func linkId(_ link: String) -> String {
        if let c = URLComponents(string: link), c.path.hasSuffix("/watch"), let id = c.queryItems?.first(where: { $0.name == "v" })?.value { return id }
        let path = String(link.split(separator: "?").first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.split(separator: "/").last.map(String.init) ?? ""
    }

    struct Result { var status: String; var shape: String; var applied: Int; var skipped: Int; var note: String }

    static func commit(_ store: KStore, _ url: URL, accountId: String, now: Date = Date()) throws -> Result {
        let p = try read(url)
        guard let account = store.account(accountId) else { throw KDBError(description: "Unknown account") }
        if store.findImport(accountId, p.digest) { return Result(status: "duplicate", shape: p.shape, applied: 0, skipped: p.rowCount, note: "This exact file was already imported for this account") }
        let c = p.columns
        var applied = 0, skipped = 0
        func v(_ r: KTRow, _ f: Field) -> String? { c[f].flatMap { r[$0] } }
        switch p.shape {
        case "posts":
            var posts: [KPostDraft] = [], metrics: [(String, KMetrics)] = []
            for r in p.rows {
                guard let pub = KTabular.date(v(r, .publishedAt)) else { skipped += 1; continue }
                let caption = v(r, .caption) ?? "", title = v(r, .title) ?? ""
                let dur = KTabular.duration(v(r, .durationS))
                var ext = v(r, .externalId) ?? ""
                if ext.isEmpty, let link = v(r, .permalink), !link.isEmpty { ext = linkId(link) }
                if ext.isEmpty { ext = "derived:" + KID.shape([pub, caption.isEmpty ? title : caption]) }
                posts.append(KPostDraft(externalId: ext, kind: kindFrom(v(r, .kind), dur, account.platform),
                                        title: title.isEmpty ? String((caption.split(separator: "\n").first ?? "").prefix(120)) : title, caption: caption,
                                        permalink: v(r, .permalink).flatMap { $0.isEmpty ? nil : $0 }, thumbnailUrl: nil, publishedAt: pub, durationS: dur))
                metrics.append((ext, KMetrics(views: KTabular.count(v(r, .views)), likes: KTabular.count(v(r, .likes)), comments: KTabular.count(v(r, .comments)),
                                              shares: KTabular.count(v(r, .shares)), saves: KTabular.count(v(r, .saves)), watchSeconds: nil)))
                applied += 1
            }
            store.db.tx {
                store.applyPosts(accountId, posts, source: .import, now: now)
                store.applyMetrics(accountId, metrics, source: .import, observedAt: p.observedAt)
            }
            KEcho.link(store.db, now: now)
        case "audience":
            let day = KT.dayKey(p.observedAt)
            let dims: [(Field, String)] = [(.age, "age"), (.gender, "gender"), (.country, "country"), (.city, "city"), (.hour, "hour"), (.weekday, "weekday")].filter { c[$0.0] != nil }
            var slices: [KSliceDraft] = []
            for r in p.rows {
                guard let share = KTabular.share(v(r, .share)) else { skipped += 1; continue }
                if c[.age] != nil && c[.gender] != nil {
                    slices.append(KSliceDraft(dimension: "age_gender", bucket: "\(v(r, .age) ?? "")|\((v(r, .gender) ?? "").lowercased())", share: share, windowStart: day, windowEnd: day))
                } else {
                    for (f, name) in dims { slices.append(KSliceDraft(dimension: name, bucket: v(r, f) ?? "", share: share, windowStart: day, windowEnd: day)) }
                }
                applied += 1
            }
            store.applyAudience(accountId, slices, source: .import, observedAt: p.observedAt)
        case "followers":
            var list: [(id: String, handle: String, at: String?)] = []
            for r in p.rows {
                guard let h = v(r, .handle), !h.isEmpty else { skipped += 1; continue }
                list.append((h.lowercased(), h, KTabular.date(v(r, .followedAt))))
                applied += 1
            }
            store.applyFollowers(accountId, list, source: .import, now: now)
        case "messages":
            let owner = KMessages.owner(p.threads, handle: account.handle, name: account.displayName)
            let r = store.applyMessages(accountId, p.threads.map { t in
                let others = t.participants.filter { !owner.contains($0) }.joined(separator: ", ")
                return (t.id, others.isEmpty ? t.label : others, t.messages.map {
                    KStore.MsgIn(externalId: KID.shape([t.id, $0.sender, $0.at, $0.body]), sender: $0.sender, fromOwner: owner.contains($0.sender), body: $0.body, at: $0.at)
                })
            }, source: .import)
            applied = r.fresh; skipped = r.seen - r.fresh
            store.recordImport(accountId, file: p.fileName, digest: p.digest, shape: p.shape, total: r.seen, applied: applied, now: now)
            return Result(status: "imported", shape: "messages", applied: applied, skipped: skipped,
                          note: owner.isEmpty ? "Couldn't tell which sender is you, so every message counts as incoming. Make the account handle match your username in the export before importing." : "All messages applied")
        default:
            return Result(status: "unusable", shape: "unknown", applied: 0, skipped: p.rowCount, note: "No post, audience, follower or message data was recognised")
        }
        store.recordImport(accountId, file: p.fileName, digest: p.digest, shape: p.shape, total: p.rowCount, applied: applied, now: now)
        return Result(status: "imported", shape: p.shape, applied: applied, skipped: skipped, note: skipped > 0 ? "\(skipped) rows had no usable date or value" : "All rows applied")
    }
}
