import Foundation
import XCTest
import IDIACore
@testable import IDIAFiles

final class GuardedInboxTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var inbox: URL!
    private var output: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("IDIA-inbox-" + UUID().uuidString, isDirectory: true)
        inbox = root.appendingPathComponent("inbox", isDirectory: true)
        output = root.appendingPathComponent("agent", isDirectory: true)
        try fm.createDirectory(at: inbox, withIntermediateDirectories: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try fm.removeItem(at: root) }

    @discardableResult private func fixture(_ name: String, _ value: String) throws -> URL {
        let path = inbox.appendingPathComponent(name, isDirectory: false)
        try Data(value.utf8).write(to: path)
        return path
    }

    private func visible() throws -> [String] { try fm.contentsOfDirectory(atPath: output.path) }

    func testAWithheldSubmissionStaysWithheldAfterTagsChange() throws {
        let file = try fixture("case.txt", "Project Birch")
        let ledger = root.appendingPathComponent("ledger")
        try fm.createDirectory(at: ledger, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let first = try GuardedInbox.prepare(file, output: output, terms: ["Project Birch"])
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(try first.claimOnce(in: ledger))
        let second = try GuardedInbox.prepare(file, output: output, terms: [])
        XCTAssertEqual(second.count, 0)
        XCTAssertFalse(try second.claimOnce(in: ledger))
        XCTAssertEqual(first.submissionID, second.submissionID)
        XCTAssertTrue(try visible().isEmpty)
        try fm.moveItem(at: output, to: root.appendingPathComponent("old"))
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        XCTAssertNotEqual(first.folderIdentity, try GuardedInbox.identity(inbox, output: output))
        XCTAssertThrowsError(try first.publish())
    }

    private func reject<T>(_ expected: GuardedInboxError, _ action: @autoclosure () throws -> T,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try action(), file: file, line: line) {
            XCTAssertEqual($0 as? GuardedInboxError, expected, file: file, line: line)
            XCTAssertFalse($0.localizedDescription.contains(self.inbox.path), file: file, line: line)
        }
    }

    func testExplicitApprovalRedactsEveryMatchAndPreservesOriginal() throws {
        let original = "Hello Project Birch\nalex@example.com,+1 (202) 555-0147\nProject Birch"
        let source = try fixture("private-alex@example.com.MD", original)
        let item = try GuardedInbox.prepare(source, output: output, terms: ["Project Birch"])
        XCTAssertEqual(item.count, 4)
        XCTAssertEqual(item.outputExtension, "md")
        XCTAssertFalse(item.isPublished)
        XCTAssertFalse(String(reflecting: item).contains("alex"))
        XCTAssertTrue(try visible().isEmpty)
        let out = try item.publish()
        XCTAssertTrue(item.isPublished)
        XCTAssertNotNil(out.lastPathComponent.range(of: #"^IDIA-[a-f0-9]{32}\.md$"#, options: .regularExpression))
        let safe = try String(contentsOf: out, encoding: .utf8)
        XCTAssertEqual(safe, "Hello [CUSTOM_1]\n[EMAIL_2],[PHONE_3]\n[CUSTOM_1]")
        XCTAssertThrowsError(try RecoveryAttachment.extract(Data(safe.utf8), ext: "md"))
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), original)
        XCTAssertEqual(try visible().count, 1)
        XCTAssertEqual((try fm.attributesOfItem(atPath: out.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testStableVersionsIncludeRulesAndBytes() throws {
        let file = try fixture("item.txt", "Project Birch alex@example.com")
        let a = try GuardedInbox.prepare(file, output: output, terms: ["Project Birch", "Alpha"])
        let b = try GuardedInbox.prepare(file, output: output, terms: ["Alpha", "Project Birch", "Alpha"])
        XCTAssertEqual(a.id, b.id)
        try a.publish()
        XCTAssertTrue(b.isPublished)
        reject(.alreadyPublished, try b.publish())
        let updated = try GuardedInbox.prepare(file, output: output, terms: ["Alpha"])
        XCTAssertNotEqual(a.id, updated.id)
        XCTAssertEqual(updated.count, 1)
        try updated.publish()
        try fixture("item.txt", "Revised Project Birch alex@example.com")
        let next = try GuardedInbox.prepare(file, output: output, terms: ["Alpha"])
        XCTAssertNotEqual(updated.id, next.id)
        try next.publish()
        XCTAssertEqual(try visible().count, 3)
    }

    func testCredentialsAndBOMAreCheckedWithoutAuxiliaryRecoveryData() throws {
        let file = try fixture("internal-contact.txt", "\u{feff}🦊 password=DemoOnly! for today's meeting")
        let item = try GuardedInbox.prepare(file, output: output, terms: [])
        XCTAssertEqual(item.count, 1)
        var debug = ""
        dump(item, to: &debug)
        XCTAssertFalse(debug.contains("internal-contact"))
        XCTAssertFalse(debug.contains("DemoOnly"))
        let saved = try item.publish()
        XCTAssertEqual(try String(contentsOf: saved, encoding: .utf8), "🦊 password=[SECRET_1] for today's meeting")
    }

    func testOnlyTopLevelRegularFilesAndNoLinkedRoots() throws {
        let safe = try fixture("direct.txt", "Clean")
        try fixture(".invisible.txt", "Hidden")
        let dir = inbox.appendingPathComponent("child", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        try Data("Secret".utf8).write(to: dir.appendingPathComponent("nested.txt"))
        let alias = inbox.appendingPathComponent("symlink.txt")
        try fm.createSymbolicLink(at: alias, withDestinationURL: safe)
        let linked = try fixture("ordinary.txt", "Secret")
        try fm.linkItem(at: linked, to: root.appendingPathComponent("hard.txt"))
        XCTAssertEqual(try GuardedInbox.enumerate(inbox, output: output).map(\.lastPathComponent), ["direct.txt"])
        for path in [linked, alias, inbox.appendingPathComponent(".invisible.txt")] {
            reject(.invalidFile, try GuardedInbox.prepare(path, output: output, terms: []))
        }
        let rootLink = root.appendingPathComponent("root-alias")
        try fm.createSymbolicLink(at: rootLink, withDestinationURL: inbox)
        reject(.invalidFolders, try GuardedInbox.enumerate(rootLink, output: output))
        reject(.invalidFolders, try GuardedInbox.enumerate(rootLink.appendingPathComponent("child"), output: output))
        reject(.invalidFolders, try GuardedInbox.enumerate(output, output: rootLink))
        reject(.overlap, try GuardedInbox.enumerate(inbox, output: inbox))
        reject(.overlap, try GuardedInbox.enumerate(dir, output: inbox))
        reject(.overlap, try GuardedInbox.enumerate(inbox, output: dir))
        XCTAssertTrue(try visible().isEmpty)
    }

    func testSourceChangedAfterReviewAndDestinationSwaps() throws {
        let file = try fixture("changed.txt", "alex@example.com")
        let old = try GuardedInbox.prepare(file, output: output, terms: [])
        try fixture("changed.txt", "bob@example.com")
        reject(.changed, try old.publish())
        let swapped = try GuardedInbox.prepare(file, output: output, terms: [])
        try fm.moveItem(at: output, to: root.appendingPathComponent("previous"))
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        reject(.changed, try swapped.publish())
        let linked = try GuardedInbox.prepare(file, output: output, terms: [])
        let another = try fixture("another.txt", "bob@example.com")
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: another)
        reject(.changed, try linked.publish())
        XCTAssertTrue(try visible().isEmpty)
    }

    func testExistingOrLinkedOutputIsNeverOverwritten() throws {
        let file = try fixture("original.txt", "alex@example.com")
        let item = try GuardedInbox.prepare(file, output: output, terms: [])
        let destination = output.appendingPathComponent(item.description)
        try Data("owner data".utf8).write(to: destination)
        XCTAssertFalse(item.isPublished)
        reject(.writeFailed, try item.publish())
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "owner data")
        try fm.removeItem(at: destination)
        try fm.createSymbolicLink(at: destination, withDestinationURL: file)
        reject(.writeFailed, try item.publish())
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "alex@example.com")
        XCTAssertEqual(try visible(), [item.description])
    }

    func testConcurrentPublishCommitsExactlyOnce() async throws {
        let source = try fixture("same.txt", "alex@example.com")
        let item = try GuardedInbox.prepare(source, output: output, terms: [])
        let success = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<10 {
                group.addTask { (try? item.publish()) != nil }
            }
            var count = 0
            for await result in group where result { count += 1 }
            return count
        }
        XCTAssertEqual(success, 1)
        XCTAssertEqual(try visible(), [item.description])
        XCTAssertTrue(item.isPublished)
    }

    func testRejectsOpaqueInputsAndEmbeddedRecovery() throws {
        for (name,text) in [
            ("secret.md", "[link](https://example.com/x)"),
            ("comment.md", "hello <!-- private -->"),
            ("binary.txt", "hello\0world"),
            ("hidden.txt", "alex@\u{200b}example.com"),
            ("backup.txt", Recovery.wrap("hello", blob: Data("secret".utf8)))
        ] {
            let file = try fixture(name, text)
            reject(.hiddenContent, try GuardedInbox.prepare(file, output: output, terms: []))
        }
        reject(.unsupported, try GuardedInbox.prepare(fixture("other.pdf", "input"), output: output, terms: []))
        reject(.unreadable, try GuardedInbox.prepare(fixture("empty.txt", "   "), output: output, terms: []))
        let tooLarge = inbox.appendingPathComponent("large.txt")
        try Data(count: GuardedInbox.maximumBytes + 1).write(to: tooLarge)
        reject(.tooLarge, try GuardedInbox.prepare(tooLarge, output: output, terms: []))
        XCTAssertTrue(try visible().isEmpty)
    }

    private func package(_ body: String, extra: [OfficeArchive.Entry] = []) throws -> URL {
        let url = inbox.appendingPathComponent("personal.docx")
        let document = #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>"# + body + "</w:body></w:document>"
        try OfficeArchive(entries: [
            .init(name: "[Content_Types].xml", data: Data("<Types/>".utf8)),
            .init(name: "word/document.xml", data: Data(document.utf8))
        ] + extra).encoded().write(to: url)
        return url
    }

    func testWordRunBoundaryRebuildAndMetadataRemoval() throws {
        let body = "<w:p><w:r><w:t>Alpha &amp; Beta</w:t></w:r></w:p><w:p><w:r><w:t>alex@</w:t></w:r><w:r><w:t>example.com</w:t></w:r></w:p>"
        let file = try package(body, extra: [.init(name: "docProps/core.xml", data: Data("<meta>private author</meta>".utf8))])
        let item = try GuardedInbox.prepare(file, output: output, terms: ["Beta"])
        XCTAssertEqual(item.count, 2)
        let result = try item.publish()
        XCTAssertEqual(try DocumentEngine.scan(result).text, "Alpha & [CUSTOM_1]\n[EMAIL_2]")
        let unpacked = try OfficeArchive(Data(contentsOf: result))
        XCTAssertEqual(unpacked.entries.count, 3)
        XCTAssertFalse(unpacked.entries.contains(where: { $0.data.range(of: Data("private author".utf8)) != nil }))
        XCTAssertThrowsError(try RecoveryAttachment.extract(Data(contentsOf: result), ext: "docx"))
        XCTAssertTrue(try GuardedInbox.prepare(file, output: output, terms: ["Beta"]).isPublished)
    }

    func testWordHiddenAndIncompleteInputsBlocked() throws {
        let visible = "<w:p><w:r><w:t>visible</w:t></w:r></w:p>"
        for unsafe in ["<w:r><w:rPr><w:vanish/></w:rPr><w:t>private</w:t></w:r>", "<w:ins/>", "<w:drawing/>", "<w:fldSimple/>"] {
            let path = try package(visible + unsafe)
            reject(.hiddenContent, try GuardedInbox.prepare(path, output: output, terms: []))
        }
        for extra in ["word/media/image.png", "word/comments.xml", "customXml/idia-v2.xml", "word/header1.xml"] {
            let path = try package(visible, extra: [.init(name: extra, data: Data("hidden".utf8))])
            reject(.hiddenContent, try GuardedInbox.prepare(path, output: output, terms: []))
        }
        let links = #"<Relationships><Relationship TargetMode="External" Target="https://example.com" /></Relationships>"#
        let url = try package(visible, extra: [.init(name: "word/_rels/document.xml.rels", data: Data(links.utf8))])
        reject(.hiddenContent, try GuardedInbox.prepare(url, output: output, terms: []))
        XCTAssertTrue(try self.visible().isEmpty)
    }
}
