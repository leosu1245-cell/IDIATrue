import Foundation
import CryptoKit
import Security

public enum VaultError: Error, LocalizedError {
    case key(Int32), invalid, noMatch
    public var errorDescription: String? {
        switch self {
        case .key(let status): return "Keychain · \(status) · 请在创建这份副本的 Mac 上解锁钥匙串。"
        case .invalid: return "IDIA · 无法验证恢复数据。请使用本机创建的完整副本。"
        case .noMatch: return "IDIA · 未找到匹配的替换标记。"
        }
    }
}

public struct RecoveryRecord: Codable, Sendable {
    public let filename: String
    public let original: Data
    public let mapping: [String:String]

    public init(filename: String, original: Data, selected: [Finding]) {
        self.filename = (filename as NSString).lastPathComponent
        self.original = original
        mapping = Dictionary(selected.map { ($0.token, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    public func resolve(_ edited: String) throws -> String {
        let tokens = try NSRegularExpression(pattern: #"\[[A-Z]+_[0-9A-F]{12}\]"#)
        let ns = edited as NSString
        let out = NSMutableString(string: edited)
        var hits = 0
        for match in tokens.matches(in: edited, range: NSRange(location: 0, length: ns.length)).reversed() {
            if let replacement = mapping[ns.substring(with: match.range)] {
                out.replaceCharacters(in: match.range, with: replacement)
                hits += 1
            }
        }
        guard hits > 0 else { throw VaultError.noMatch }
        return out as String
    }
}

public enum Recovery {
    public static let marker = "-----BEGIN IDIA V2-----"
    public static let end = "-----END IDIA V2-----"
    private static let context = Data("cc.idia.iora.mac.envelope.v2".utf8)
    public static func key(create: Bool) throws -> SymmetricKey {
        let base: [String:Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "cc.idia.iora.mac.recovery",
            kSecAttrAccount as String: "IDIA by IORA · AES-256 v2",
            kSecAttrSynchronizable as String: false
        ]
        var item: CFTypeRef?
        var search = base
        search[kSecReturnData as String] = true
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 { return SymmetricKey(data: data) }
        guard create && status == errSecItemNotFound else { throw VaultError.key(status) }
        let newKey = SymmetricKey(size: .bits256)
        var add = base
        add[kSecValueData as String] = newKey.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let saved = SecItemAdd(add as CFDictionary, nil)
        if saved == errSecDuplicateItem { return try key(create: false) }
        guard saved == errSecSuccess else { throw VaultError.key(saved) }
        return newKey
    }

    public static func seal(_ record: RecoveryRecord, key: SymmetricKey) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try AES.GCM.seal(encoder.encode(record), using: key, authenticating: context).combined else { throw VaultError.invalid }
        return data
    }

    public static func open(_ blob: Data, key: SymmetricKey) throws -> RecoveryRecord {
        let (inner, derived) = try unwrap(blob, master: key)
        let payload = try AES.GCM.open(AES.GCM.SealedBox(combined: inner), using: derived, authenticating: context)
        let record = try PropertyListDecoder().decode(RecoveryRecord.self, from: payload)
        guard !record.filename.isEmpty, record.filename.utf8.count <= 1024,
              (record.filename as NSString).lastPathComponent == record.filename,
              !record.filename.contains(":"), !record.filename.contains("\\"),
              ![".",".."].contains(record.filename),
              record.filename.rangeOfCharacter(from:.controlCharacters) == nil else { throw VaultError.invalid }
        return record
    }

    public static func wrap(_ protected: String, blob: Data) -> String {
        protected + "\n\n" + marker + "\n" + blob.base64EncodedString() + "\n" + end
    }

    public static func extract(_ wrapped: String) throws -> Data {
        guard let start = wrapped.range(of: marker, options: .backwards),
              let stop = wrapped.range(of: end, range: start.upperBound..<wrapped.endIndex),
              let data = Data(base64Encoded: wrapped[start.upperBound..<stop.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)) else { throw VaultError.invalid }
        return data
    }
}

extension Recovery {
    private static var publicURL: URL { RuleStore.folder.appendingPathComponent("browser-recipient.pub") }
    private static var signature: Data { Data("IDIA-PUBLIC-V2\0".utf8) }

    private static func recipient(_ master: SymmetricKey) throws -> Curve25519.KeyAgreement.PrivateKey {
        let bytes = HKDF<SHA256>.deriveKey(inputKeyMaterial: master, salt: context, info: signature, outputByteCount: 32)
        return try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: bytes.withUnsafeBytes { Data($0) })
    }

    /// Called only by the app. Browser helpers can seal new records but cannot open old ones.
    public static func prepareBrowserKey() throws {
        let recipientKey = try recipient(key(create: true))
        try FileManager.default.createDirectory(at: RuleStore.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try recipientKey.publicKey.rawRepresentation.write(to: publicURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: publicURL.path)
    }

    public static func sealForApp(_ record: RecoveryRecord) throws -> Data {
        try sealForRecipient(record, publicKey: Data(contentsOf: publicURL))
    }

    static func publicKey(for master: SymmetricKey) throws -> Data { try recipient(master).publicKey.rawRepresentation }

    static func sealForRecipient(_ record: RecoveryRecord, publicKey: Data) throws -> Data {
        let target = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey)
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let header = signature + ephemeral.publicKey.rawRepresentation
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: target)
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: context, sharedInfo: header + publicKey, outputByteCount: 32)
        return try header + seal(record, key: key)
    }

    static func unwrap(_ input: Data, master: SymmetricKey) throws -> (Data,SymmetricKey) {
        guard input.starts(with: signature) else { return (input,master) }
        let boundary = signature.count + 32
        guard input.count > boundary else { throw VaultError.invalid }
        let recipientKey = try recipient(master)
        let ephemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: input[signature.count..<boundary])
        let shared = try recipientKey.sharedSecretFromKeyAgreement(with: ephemeral)
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: context, sharedInfo: input.prefix(boundary) + recipientKey.publicKey.rawRepresentation, outputByteCount: 32)
        return (Data(input.dropFirst(boundary)),key)
    }
}
