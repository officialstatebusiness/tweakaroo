import XCTest
@testable import Tweakaroo

/// Everything here works inside a fresh temporary folder that is removed afterwards.
final class FileSafetyTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("tweakaroo-tests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func folder(_ name: String) throws -> URL {
        let u = root.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func file(_ dir: URL, _ name: String, _ text: String) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try text.write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    private func read(_ u: URL) -> String? { try? String(contentsOf: u, encoding: .utf8) }

    func testStashMovesADroppedFileIn() throws {
        let stash = try folder("stash"), other = try folder("other")
        let dropped = try file(other, "note.txt", "hello")
        StashModel(path: stash.path, group: "").accept([dropped])
        XCTAssertFalse(fm.fileExists(atPath: dropped.path))
        XCTAssertEqual(read(stash.appendingPathComponent("note.txt")), "hello")
    }

    func testStashNeverOverwritesAFileWithTheSameName() throws {
        let stash = try folder("stash"), one = try folder("one"), two = try folder("two")
        _ = try file(stash, "note.txt", "original")
        let first = try file(one, "note.txt", "first"), second = try file(two, "note.txt", "second")
        StashModel(path: stash.path, group: "").accept([first, second])
        XCTAssertEqual(read(stash.appendingPathComponent("note.txt")), "original")
        XCTAssertEqual(read(stash.appendingPathComponent("note 2.txt")), "first")
        XCTAssertEqual(read(stash.appendingPathComponent("note 3.txt")), "second")
    }

    func testStashLeavesItsOwnFilesAlone() throws {
        let stash = try folder("stash")
        let inside = try file(stash, "note.txt", "stay")
        StashModel(path: stash.path, group: "").accept([inside])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: stash.path), ["note.txt"])
        XCTAssertEqual(read(inside), "stay")
    }

    func testStashWithoutAFolderMovesNothing() throws {
        let other = try folder("other")
        let dropped = try file(other, "note.txt", "hello")
        StashModel(path: "", group: "").accept([dropped])
        XCTAssertEqual(read(dropped), "hello")
    }

    func testVaultTreatsADamagedFileAsEmpty() throws {
        let path = try file(root, "vault.json", "{ not json")
        let vault = KVault(path: path, service: "tweakaroo.tests.unused")
        XCTAssertFalse(vault.has("a"))
        // Opening it must not rewrite it.
        XCTAssertEqual(read(path), "{ not json")
    }

    func testVaultRemoveSavesWithoutLeavingATemporaryFile() throws {
        let path = try file(root, "vault.json", #"{"format":{"v":"kristal-vault-1"},"entries":{"a":"AAAA","b":"BBBB"}}"#)
        let vault = KVault(path: path, service: "tweakaroo.tests.unused")
        XCTAssertTrue(vault.has("a"))
        vault.remove("a")
        let again = KVault(path: path, service: "tweakaroo.tests.unused")
        XCTAssertFalse(again.has("a"))
        XCTAssertTrue(again.has("b"))
        XCTAssertFalse(fm.fileExists(atPath: path.appendingPathExtension("tmp").path))
    }

    func testImportingTheSameFileTwiceChangesNothing() throws {
        let store = try KStore(path: root.appendingPathComponent("store.db").path)
        let account = store.upsertAccount(platform: .shortVideo, externalId: "manual:sample", handle: "@sample", displayName: "Sample", linkKind: "import")
        let csv = try file(root, "clips.csv", "Video link,Post time,Video views,Likes\nhttps://example.test/video/111,2026-11-01 10:00,12.5K,900\nhttps://example.test/video/222,2026-11-05 18:30,3400,210\n")
        let first = try KImport.commit(store, csv, accountId: account.id)
        XCTAssertEqual(first.status, "imported")
        XCTAssertEqual(first.applied, 2)
        let second = try KImport.commit(store, csv, accountId: account.id)
        XCTAssertEqual(second.status, "duplicate")
        XCTAssertEqual(second.applied, 0)
        // Importing only reads the file: it is still there, byte for byte.
        XCTAssertEqual(read(csv), "Video link,Post time,Video views,Likes\nhttps://example.test/video/111,2026-11-01 10:00,12.5K,900\nhttps://example.test/video/222,2026-11-05 18:30,3400,210\n")
    }

    func testImportRefusesAnUnknownAccount() throws {
        let store = try KStore(path: root.appendingPathComponent("store.db").path)
        let csv = try file(root, "a.csv", "username\nsample\n")
        XCTAssertThrowsError(try KImport.commit(store, csv, accountId: "missing"))
    }

    func testImportRecognisesTheShapeOfAFile() throws {
        XCTAssertEqual(try KImport.read(file(root, "p.csv", "Video link,Post time,Video views\nx,2026-11-01,5\n")).shape, "posts")
        XCTAssertEqual(try KImport.read(file(root, "a.csv", "Age,Percentage\n18-24,40%\n")).shape, "audience")
        XCTAssertEqual(try KImport.read(file(root, "f.csv", "Username,Timestamp\nsample,1700000000\n")).shape, "followers")
        XCTAssertEqual(try KImport.read(file(root, "u.csv", "Colour,Flavour\nred,plum\n")).shape, "unknown")
    }
}
