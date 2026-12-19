import XCTest
import CryptoKit
@testable import IDIACore

final class CoreTests: XCTestCase {
    func testKinds() {
        let samples = ["email":"alex.s+test@example.com", "ip":"192.168.1.1", "phone":"+1 (202) 555-0147", "card":"4111 1111 1111 1111", "ssn":"123-45-6789", "id":"11010519491231002X", "secret":"sk-abcdefghiklmnopqrstuv", "custom":"魔术墙"]
        let engine = ScannerEngine(terms:["魔术墙"])
        for (kind, text) in samples {
            XCTAssertEqual(engine.scan(text).first?.kind,kind,text)
            XCTAssertEqual(engine.scan(text).first?.value,text,text)
        }
        for negative in ["999.15.2.1", "2026-12-18","4111 1111 1111 1112","12:34:56"] {
            XCTAssertTrue(engine.scan(negative).isEmpty,negative)
        }
    }

    func testSelective() {
        let text = "🛡️ 你好，alex@example.com / 13812345678 / alex@example.com"
        let items = ScannerEngine(terms:["alex"]).scan(text)
        XCTAssertEqual(items.count,3)
        XCTAssertEqual(items.first?.token,items.last?.token)
        let output = redact(text,findings:items.filter { $0.kind != "phone" })
        XCTAssertFalse(output.contains("alex"))
        XCTAssertTrue(output.contains("13812345678"))
        XCTAssertEqual(redact("x",findings:items),"[IDIA_BLOCKED]")
    }

    func testKeys() {
        for sample in ["password: 'something complex'", "api_key = private-key", "Authorization: Bearer abcdefghijkl", "密码：你好1234", "{\"password\":\"sensitive\"}"] {
            let findings = ScannerEngine().scan(sample)
            XCTAssertFalse(findings.isEmpty,sample)
            XCTAssertTrue(findings.allSatisfy { $0.kind == "secret" })
        }
    }
    func testEncryptedRestore() throws {
        let text = "Email alex@example.com"
        let findings = ScannerEngine().scan(text)
        let record = RecoveryRecord(filename:"demo.txt", original: Data(text.utf8), selected:findings)
        let key = SymmetricKey(size:.bits256)
        var encrypted = try Recovery.seal(record,key:key)
        let censored = redact(text,findings:findings)
        let mixed = Recovery.wrap(censored,blob:encrypted)
        XCTAssertFalse(mixed.contains("alex@example.com"))
        let decoded = try Recovery.open(Recovery.extract(mixed),key:key)
        XCTAssertEqual(try decoded.resolve("Revised: "+censored),"Revised: "+text)
        XCTAssertEqual(decoded.original,Data(text.utf8))
        XCTAssertThrowsError(try Recovery.open(encrypted,key:SymmetricKey(size:.bits256)))
        encrypted[15] ^= 1
        XCTAssertThrowsError(try Recovery.open(encrypted,key:key))
        XCTAssertThrowsError(try decoded.resolve("no matching tokens"))
    }
}

extension CoreTests {
    func testBrowserCanSealUsingPublicKey() throws {
        let master = SymmetricKey(size: .bits256)
        let recipient = try Recovery.publicKey(for:master)
        let record = RecoveryRecord(filename:"sample.txt", original:Data("Private draft".utf8),selected:[])
        let a = try Recovery.sealForRecipient(record,publicKey:recipient)
        let b = try Recovery.sealForRecipient(record,publicKey:recipient)
        XCTAssertNotEqual(a,b)
        XCTAssertEqual(try Recovery.open(a,key:master).original,record.original)
        XCTAssertThrowsError(try Recovery.open(a,key:SymmetricKey(size:.bits256)))
        XCTAssertThrowsError(try Recovery.open(a.dropLast(2),key:master))
    }
}

extension CoreTests {
    func testPortableBackup() throws {
        let source = RecoveryRecord(filename:"contact.txt",original:Data("sample".utf8),selected:[])
        let passphrase = "example-only-🔒-fictional"
        let sealed = try PortableBackup.create(source,password:passphrase)
        XCTAssertEqual(try PortableBackup.open(sealed,password:passphrase).original,source.original)
        XCTAssertThrowsError(try PortableBackup.open(sealed,password:"wrong-password"))
        XCTAssertThrowsError(try PortableBackup.create(source,password:"short"))
    }
}
