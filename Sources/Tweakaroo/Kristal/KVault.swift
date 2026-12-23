import Foundation
import CryptoKit
import Security

// Credential vault, Tweakaroo edition. The standalone app asked for a
// passphrase; here the 256-bit data key lives in the macOS Keychain (this
// device only, available once the Mac has been unlocked after boot), so the
// login password already protects it and there is nothing extra to type.
// Every entry is sealed with AES-GCM using its own name as associated data,
// so an entry copied into another slot fails to open instead of being misread.
final class KVault {
    private let path: URL
    private let service: String
    private var key: SymmetricKey?
    private var entries: [String: String] = [:]
    private let lock = NSLock()

    init(path: URL, service: String = "local.tweakaroo.kristal") {
        self.path = path
        self.service = service
        if let d = try? Data(contentsOf: path), let m = try? JSONDecoder().decode([String: [String: String]].self, from: d) { entries = m["entries"] ?? [:] }
    }

    private func dataKey() throws -> SymmetricKey {
        if let key { return key }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: "vault-key", kSecReturnData as String: true]
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
            key = SymmetricKey(data: d)
            return key!
        }
        let fresh = SymmetricKey(size: .bits256)
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: "vault-key", kSecValueData as String: fresh.withUnsafeBytes { Data($0) },
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                  kSecAttrLabel as String: "Tweakaroo Kristal Command vault key"]
        let st = SecItemAdd(add as CFDictionary, nil)
        guard st == errSecSuccess else { throw KDBError(description: "Keychain refused to store the vault key (\(st))") }
        key = fresh
        return fresh
    }

    func get<T: Decodable>(_ name: String, as: T.Type) -> T? {
        lock.lock(); defer { lock.unlock() }
        guard let b64 = entries[name], let blob = Data(base64Encoded: b64), let k = try? dataKey(),
              let box = try? AES.GCM.SealedBox(combined: blob),
              let plain = try? AES.GCM.open(box, using: k, authenticating: Data("entry:\(name)".utf8)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: plain)
    }

    func put<T: Encodable>(_ name: String, _ value: T) throws {
        lock.lock(); defer { lock.unlock() }
        let plain = try JSONEncoder().encode(value)
        let box = try AES.GCM.seal(plain, using: dataKey(), authenticating: Data("entry:\(name)".utf8))
        entries[name] = box.combined!.base64EncodedString()
        try persist()
    }

    func remove(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        entries[name] = nil
        try? persist()
    }

    func has(_ name: String) -> Bool { lock.lock(); defer { lock.unlock() }; return entries[name] != nil }

    // Write-then-rename so a crash mid-save never leaves a half-written file.
    private func persist() throws {
        let d = try JSONEncoder().encode(["format": ["v": "kristal-vault-1"], "entries": entries])
        let tmp = path.appendingPathExtension("tmp")
        try d.write(to: tmp, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        _ = try FileManager.default.replaceItemAt(path, withItemAt: tmp)
    }
}
