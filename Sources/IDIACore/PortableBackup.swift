import Foundation
import CommonCrypto
import CryptoKit
import Security

/// Versioned portable backups are separate from copies intended for AI services.
/// The PBKDF work factor is fixed by the version, never controlled by the file.
public enum PortableBackup {
    private static let prefix = Data("IDIA-BACKUP-2\0".utf8)
    private static func derive(_ password:String,_ salt:Data) throws -> SymmetricKey {
        let bytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        guard password.count >= 12, bytes.count <= 1024, salt.count == 16 else { throw VaultError.invalid }
        var output = [UInt8](repeating:0,count:32)
        let status = bytes.withUnsafeBytes { pass in
            salt.withUnsafeBytes { random in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),pass.baseAddress!.assumingMemoryBound(to:CChar.self),pass.count,
                    random.baseAddress!.assumingMemoryBound(to:UInt8.self),random.count,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    600_000,&output,32)
            }
        }
        guard status == kCCSuccess else { throw VaultError.invalid }
        return SymmetricKey(data:output)
    }
    public static func create(_ record:RecoveryRecord,password:String) throws -> Data {
        var bytes = [UInt8](repeating:0,count:16)
        guard SecRandomCopyBytes(kSecRandomDefault,16,&bytes) == errSecSuccess else { throw VaultError.invalid }
        let salt = Data(bytes)
        return try prefix + salt + Recovery.seal(record,key:derive(password,salt))
    }
    public static func open(_ input:Data,password:String) throws -> RecoveryRecord {
        guard input.starts(with:prefix), input.count > prefix.count + 16 + 28 else { throw VaultError.invalid }
        let salt = Data(input.dropFirst(prefix.count).prefix(16))
        return try Recovery.open(Data(input.dropFirst(prefix.count + 16)),key:derive(password,salt))
    }
}
