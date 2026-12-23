import Foundation
import SQLite3

// Kristal Command's storage runs on the SQLite that ships with macOS, so the
// feature adds no database engine to Tweakaroo. One connection, opened in
// serialized mode, guarded by a recursive lock so sync (background) and the
// window (main thread) can share it; prepared statements are cached by SQL.

typealias KRow = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func s(_ k: String) -> String { (self[k] as? String) ?? "" }
    func os(_ k: String) -> String? { self[k] as? String }
    func i(_ k: String) -> Int { (self[k] as? Int64).map(Int.init) ?? (self[k] as? Double).map { Int($0) } ?? 0 }
    func oi(_ k: String) -> Int? { (self[k] as? Int64).map(Int.init) ?? (self[k] as? Double).map { Int($0) } }
    func d(_ k: String) -> Double { (self[k] as? Double) ?? (self[k] as? Int64).map(Double.init) ?? 0 }
    func od(_ k: String) -> Double? { (self[k] as? Double) ?? (self[k] as? Int64).map(Double.init) }
}

struct KDBError: Error, CustomStringConvertible { let description: String }

private let TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class KDB {
    private var h: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    private let lock = NSRecursiveLock()
    private var depth = 0

    init(path: String) throws {
        guard sqlite3_open_v2(path, &h, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw KDBError(description: "Could not open \(path)")
        }
        try exec("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA synchronous = NORMAL;")
    }

    deinit {
        for (_, st) in cache { sqlite3_finalize(st) }
        sqlite3_close_v2(h)
    }

    func exec(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(h, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw KDBError(description: msg)
        }
    }

    private func statement(_ sql: String) -> OpaquePointer {
        if let st = cache[sql] { sqlite3_reset(st); sqlite3_clear_bindings(st); return st }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK, let st else {
            fatalError("SQL error: \(String(cString: sqlite3_errmsg(h))) in \(sql)")
        }
        cache[sql] = st
        return st
    }

    private func bind(_ st: OpaquePointer, _ args: [Any?]) {
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case nil, is NSNull: sqlite3_bind_null(st, idx)
            case let v as Int: sqlite3_bind_int64(st, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(st, idx, v)
            case let v as Bool: sqlite3_bind_int64(st, idx, v ? 1 : 0)
            case let v as Double: sqlite3_bind_double(st, idx, v)
            case let v as String: sqlite3_bind_text(st, idx, v, -1, TRANSIENT)
            default: sqlite3_bind_text(st, idx, "\(a!)", -1, TRANSIENT)
            }
        }
    }

    @discardableResult
    func run(_ sql: String, _ args: Any?...) -> Int { runA(sql, args) }

    @discardableResult
    func runA(_ sql: String, _ args: [Any?]) -> Int {
        lock.lock(); defer { lock.unlock() }
        let st = statement(sql)
        bind(st, args)
        let rc = sqlite3_step(st)
        if rc != SQLITE_DONE && rc != SQLITE_ROW { fatalError("SQL step failed: \(String(cString: sqlite3_errmsg(h))) in \(sql)") }
        sqlite3_reset(st)
        return Int(sqlite3_changes(h))
    }

    func rows(_ sql: String, _ args: Any?...) -> [KRow] { rowsA(sql, args) }

    func rowsA(_ sql: String, _ args: [Any?]) -> [KRow] {
        lock.lock(); defer { lock.unlock() }
        let st = statement(sql)
        bind(st, args)
        var out: [KRow] = []
        let n = sqlite3_column_count(st)
        while sqlite3_step(st) == SQLITE_ROW {
            var r = KRow(minimumCapacity: Int(n))
            for c in 0..<n {
                let name = String(cString: sqlite3_column_name(st, c))
                switch sqlite3_column_type(st, c) {
                case SQLITE_INTEGER: r[name] = sqlite3_column_int64(st, c)
                case SQLITE_FLOAT: r[name] = sqlite3_column_double(st, c)
                case SQLITE_TEXT: r[name] = String(cString: sqlite3_column_text(st, c))
                default: break
                }
            }
            out.append(r)
        }
        sqlite3_reset(st)
        return out
    }

    func one(_ sql: String, _ args: Any?...) -> KRow? { rowsA(sql, args).first }

    var lastRowId: Int { Int(sqlite3_last_insert_rowid(h)) }

    // Nested calls become savepoints, so store helpers can each be atomic
    // and still compose into one larger transaction.
    func tx<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        let name = "sp\(depth)"
        try? exec(depth == 0 ? "BEGIN IMMEDIATE" : "SAVEPOINT \(name)")
        depth += 1
        do {
            let v = try body()
            depth -= 1
            try? exec(depth == 0 ? "COMMIT" : "RELEASE \(name)")
            return v
        } catch {
            depth -= 1
            try? exec(depth == 0 ? "ROLLBACK" : "ROLLBACK TO \(name); RELEASE \(name)")
            throw error
        }
    }

    var userVersion: Int {
        get { one("PRAGMA user_version")?.i("user_version") ?? 0 }
        set { try? exec("PRAGMA user_version = \(newValue)") }
    }
}
