import Foundation
import CryptoKit

// The unified vocabulary every connector and importer translates into.
// Counts are optional: nil means "the source did not say", which is not zero.

enum KPlatform: String, CaseIterable, Codable, Identifiable {
    case videoSite, shortVideo, photoApp, microblog, other
    var id: String { rawValue }
    var label: String { ["videoSite": "Video site", "shortVideo": "Short-video app", "photoApp": "Photo app", "microblog": "Microblog app", "other": "Other"][rawValue]! }
}

enum KPostKind: String, CaseIterable, Codable { case video, short, clip, story, image, carousel, text, live }
enum KSource: String { case api, `import`, sample }
enum KStream: String, CaseIterable { case profile, posts, metrics, comments, audience }

struct KAccount: Identifiable, Hashable {
    var id: String
    var platform: KPlatform
    var externalId: String
    var handle: String
    var displayName: String
    var linkKind: String
    var vaultRef: String?
    var health: String
    var healthNote: String?
    var meta: [String: String]
    var createdAt: String
}

struct KPostDraft {
    var externalId: String
    var kind: KPostKind
    var title: String
    var caption: String
    var permalink: String?
    var thumbnailUrl: String?
    var publishedAt: String
    var durationS: Double?
    var expiresAt: String? = nil
}

struct KMetrics: Equatable {
    var views: Int?, likes: Int?, comments: Int?, shares: Int?, saves: Int?, watchSeconds: Int?
    static let none = KMetrics(views: nil, likes: nil, comments: nil, shares: nil, saves: nil, watchSeconds: nil)
}

struct KCommentDraft {
    var externalId: String
    var postExternalId: String?
    var parentExternalId: String?
    var authorName: String
    var authorExternalId: String?
    var body: String
    var likeCount: Int?
    var replyCount: Int?
    var publishedAt: String
    var editedAt: String?
}

struct KProfileDraft { var followers: Int?, following: Int?, totalViews: Int?, postCount: Int? }

struct KSliceDraft {
    var dimension: String
    var bucket: String
    var share: Double
    var windowStart: String
    var windowEnd: String
}

struct KApply { var seen = 0, changed = 0, fresh = 0 }

// MARK: - small shared helpers

enum KT {
    static let minute: Double = 60, hour: Double = 3600, day: Double = 86400
    private static let isoF: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain = ISO8601DateFormatter()
    static func iso(_ d: Date) -> String { isoF.string(from: d) }
    static func iso(_ t: Double) -> String { isoF.string(from: Date(timeIntervalSince1970: t)) }
    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        if let d = isoF.date(from: s) ?? isoPlain.date(from: s) { return d }
        // "+0000" offsets (no colon) are common in platform APIs.
        if let m = s.range(of: #"([+-]\d{2})(\d{2})$"#, options: .regularExpression) {
            let fixed = s.replacingCharacters(in: m, with: String(s[m].prefix(3)) + ":" + String(s[m].suffix(2)))
            return isoF.date(from: fixed) ?? isoPlain.date(from: fixed)
        }
        return nil
    }
    static func secs(_ s: String?) -> Double { parse(s)?.timeIntervalSince1970 ?? 0 }
    static func dayKey(_ d: Date) -> String { String(iso(d).prefix(10)) }
}

enum KID {
    // Row ids derive from the platform's own ids, so re-pulling or re-importing
    // the same item always lands on the same row.
    static func stable(_ prefix: String, _ parts: String...) -> String {
        let h = SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8))
        return prefix + "_" + String(Data(h).base64URL.prefix(20))
    }
    static func random(_ prefix: String) -> String {
        var b = [UInt8](repeating: 0, count: 12)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return prefix + "_" + Data(b).base64URL
    }
    static func shape(_ parts: [Any?]) -> String {
        let s = parts.map { $0.map { "\($0)" } ?? "∅" }.joined(separator: "\u{1}")
        return String(Data(SHA256.hash(data: Data(s.utf8))).base64URL.prefix(22))
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

func kCompact(_ n: Double?) -> String {
    guard let n else { return "—" }
    let a = abs(n)
    // 999,999 is "1.0M", not "1000K".
    if a >= 999.5e6 { return String(format: a >= 1e10 ? "%.0fB" : "%.1fB", n / 1e9) }
    if a >= 999.5e3 { return String(format: a >= 1e7 ? "%.0fM" : "%.1fM", n / 1e6) }
    if a >= 1e4 { return String(format: "%.0fK", n / 1e3) }
    if a >= 1e3 { return String(format: "%.1fK", n / 1e3) }
    return String(Int(n.rounded()))
}
func kCompact(_ n: Int?) -> String { kCompact(n.map(Double.init)) }
func kPct(_ r: Double?, _ digits: Int = 1) -> String { r.map { String(format: "%.\(digits)f%%", $0 * 100) } ?? "—" }
func kLikes<N: BinaryInteger>(_ n: N) -> String { n == 1 ? "1 like" : "\(n) likes" }

func kAgo(_ iso: String?) -> String {
    guard let d = KT.parse(iso) else { return "never" }
    let s = Date().timeIntervalSince(d)
    if s < 0 {
        let f = -s
        return f < 3600 ? "in \(max(1, Int(f / 60))) min" : f < 86400 ? "in \(Int(f / 3600)) h" : "in \(Int(f / 86400)) d"
    }
    if s < 90 { return "just now" }
    if s < 3600 { return "\(Int(s / 60)) min ago" }
    if s < 86400 { return "\(Int(s / 3600)) h ago" }
    return "\(Int(s / 86400)) d ago"
}
func kMedian(_ xs: [Double]) -> Double? {
    guard !xs.isEmpty else { return nil }
    let s = xs.sorted(); let m = s.count / 2
    return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
}
