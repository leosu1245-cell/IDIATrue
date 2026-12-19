import XCTest
import CryptoKit
import ImageIO
import PDFKit
import IDIACore
@testable import IDIAFiles

final class DocumentTests: XCTestCase {
    private let address = "alex@example.com"
    private let embedded = "image.person@example.com"
    private let archiveTypes = OfficeArchive.Entry(name: "[Content_Types].xml", data: Data(#"<Types><Default Extension="xml" ContentType="application/xml"/></Types>"#.utf8))

    private func word(_ body: String, extra: [OfficeArchive.Entry] = []) throws -> Data {
        let xml = #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>"# + body + "</w:body></w:document>"
        return try OfficeArchive(entries: [archiveTypes, .init(name: "word/document.xml", data: Data(xml.utf8))] + extra).encoded()
    }
    private func temporary(_ ext: String) -> URL {
        let result = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        addTeardownBlock { try? FileManager.default.removeItem(at: result) }
        return result
    }

    func testTXTSelectionSnapshotAndInvalidIDs() throws {
        let url = temporary("txt")
        let input = "唐 🐈 \(address) / 13800138000"
        try Data(input.utf8).write(to: url)
        let scan = try DocumentEngine.scan(url)
        XCTAssertEqual(scan.findings.count, 2)
        let email = try XCTUnwrap(scan.findings.first { $0.kind == "email" })
        try Data("edited".utf8).write(to: url)
        let copy = try scan.sanitized(selecting: [email.id])
        XCTAssertEqual(String(decoding: copy, as: UTF8.self), "唐 🐈 \(email.token) / 13800138000")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "edited")
        XCTAssertEqual(try scan.sanitized(selecting: []), Data(input.utf8))
        XCTAssertThrowsError(try scan.sanitized(selecting: [UUID()]))
        let edited = temporary("txt")
        try (Data("Revised ".utf8) + copy).write(to: edited)
        XCTAssertEqual(try DocumentEngine.restore(edited, mapping: [email.token: address]), Data(("Revised " + input).utf8))
        XCTAssertThrowsError(try DocumentEngine.restore(edited, mapping: [:]))
    }

    func testBlockedTypesAndLinks() throws {
        let target = temporary("txt"), link = temporary("txt")
        try Data(address.utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try DocumentEngine.scan(link))
        XCTAssertThrowsError(try DocumentEngine.scan(data: Data([0xFF]), filename: "input.txt"))
        XCTAssertThrowsError(try DocumentEngine.scan(data: Data([0x13]), filename: "input.docx"))
        XCTAssertThrowsError(try DocumentEngine.scan(data: Data(address.utf8), filename: "input.exe"))
        XCTAssertThrowsError(try DocumentEngine.scan(URL(string: "https://example.com/file.txt")!))
    }

    func testRunSplitsUnicodeAndRepeatedRendering() throws {
        let xml = "<w:p><w:r><w:t>🦊 会议 </w:t></w:r><w:r><w:t>alex@</w:t></w:r><w:r><w:t>example.com + 13800138000</w:t></w:r></w:p>"
        let data = try word(xml)
        let doc = try DocumentEngine.scan(data: data, filename: "input.docx")
        XCTAssertEqual(doc.findings.map(\.value), [address, "13800138000"])
        let hit = try XCTUnwrap(doc.findings.first)
        let protected = try doc.sanitized(selecting: [hit.id])
        let repeated = try doc.sanitized(selecting: [])
        XCTAssertEqual(try DocumentEngine.scan(data: repeated, filename: "retry.docx").text, doc.text)
        let processed = try DocumentEngine.scan(data: protected, filename: "output.docx")
        XCTAssertEqual(processed.text, "🦊 会议 \(hit.token) + 13800138000")
        let edited = temporary("docx")
        try protected.write(to: edited)
        let restored = try DocumentEngine.restore(edited, mapping: [hit.token: address])
        XCTAssertEqual(try DocumentEngine.scan(data: restored, filename: "restored.docx").text, doc.text)
    }

    func testXLSXSharedStringsNumericCellsAndFormulas() throws {
        let sheet = #"<worksheet><sheetData><row><c t="s"><v>0</v></c><c><v>13800138000</v></c><c t="str"><f>"alex@example.com"</f><v>alex@example.com</v></c></row></sheetData></worksheet>"#
        let shared = "<sst><si><r><t>alex@</t></r><r><t>example.com</t></r></si></sst>"
        let data = try OfficeArchive(entries: [
            archiveTypes, .init(name: "xl/workbook.xml", data: Data("<workbook/>".utf8)),
            .init(name: "xl/worksheets/sheet1.xml", data: Data(sheet.utf8)),
            .init(name: "xl/sharedStrings.xml", data: Data(shared.utf8))
        ]).encoded()
        let scan = try DocumentEngine.scan(data: data, filename: "table.xlsx")
        XCTAssertEqual(scan.findings.count, 4)
        let copy = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
        let blob = Data(repeating: 0x18, count: 1777)
        let recoverable = try RecoveryAttachment.attach(blob, to: copy, ext: "xlsx")
        XCTAssertEqual(try RecoveryAttachment.extract(recoverable, ext: "xlsx"), blob)
        let protected = try DocumentEngine.scan(data: recoverable, filename: "copy.xlsx")
        XCTAssertFalse(protected.text.contains(address))
        XCTAssertFalse(protected.text.contains("13800138000"))
        let xml = try XCTUnwrap(OfficeArchive(copy).entries.first(where: { $0.name.contains("sheet1") }))
        let output = String(decoding: xml.data, as: UTF8.self)
        XCTAssertTrue(output.contains("inlineStr"))
        XCTAssertFalse(output.contains("<f>"))
    }

    func testLargeUnicodeWorksheet() throws {
        var rows = ""
        for i in 1...10_000 {
            let value = i.isMultiple(of: 1000) ? address : "客户编号 🐈 \(i)"
            rows += #"<row><c t="inlineStr"><is><t>"# + value + "</t></is></c></row>"
        }
        let sheet = "<worksheet><sheetData>" + rows + "</sheetData></worksheet>"
        let data = try OfficeArchive(entries: [
            archiveTypes, .init(name: "xl/workbook.xml", data: Data("<workbook/>".utf8)),
            .init(name: "xl/worksheets/sheet1.xml", data: Data(sheet.utf8))
        ]).encoded()
        let scan = try DocumentEngine.scan(data: data, filename: "large.xlsx")
        XCTAssertEqual(scan.findings.count, 10)
        let output = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
        let copy = try DocumentEngine.scan(data: output, filename: "copy.xlsx")
        XCTAssertFalse(copy.text.contains(address))
        XCTAssertTrue(copy.text.contains("客户编号 🐈 9999"))
        XCTAssertTrue(copy.text.hasSuffix(try XCTUnwrap(scan.findings.last).token))
    }

    func testRejectsAmbiguousOrUnsafeZIPMembers() throws {
        let base = "<w:p><w:r><w:t>plain</w:t></w:r></w:p>"
        for path in ["../outside.xml", "word/../bad.xml", "/root.xml", "word/DOCUMENT.xml", "word/embeddings/evil.bin", "word\\evil.xml"] {
            let data = try word(base, extra: [.init(name: path, data: Data("<x/>".utf8))])
            XCTAssertThrowsError(try DocumentEngine.scan(data: data, filename: "input.docx"), path)
        }
        let xml = try word(base, extra: [.init(name: "word/notes.xml", data: Data(#"<!DOCTYPE x SYSTEM "file:///tmp/ignore"><x/>"#.utf8))])
        XCTAssertThrowsError(try DocumentEngine.scan(data: xml, filename: "input.docx"))
        let valid = try word(base)
        let sliced = (Data([0]) + valid).dropFirst()
        XCTAssertEqual(try OfficeArchive(sliced).entries.count, 2)
        let central = try XCTUnwrap(valid.range(of: Data([0x50,0x4b,0x01,0x02])))
        var symlink = valid
        symlink[central.lowerBound + 41] = 0xA0
        XCTAssertThrowsError(try OfficeArchive(symlink))
        var bomb = valid
        bomb[central.lowerBound + 27] = 0x7F
        XCTAssertThrowsError(try OfficeArchive(bomb))
        var corrupted = valid
        corrupted[56] ^= 1
        XCTAssertThrowsError(try OfficeArchive(corrupted))
        XCTAssertThrowsError(try OfficeArchive(Data(valid.dropLast())))
    }

    func testRecoveryAttachmentsDoNotPersistOnRescan() throws {
        let doc = try word("<w:p><w:r><w:t>\(address)</w:t></w:r></w:p>")
        let blob = Data(repeating: 11, count: 250)
        for (data,ext) in [(doc,"docx"),(Data(address.utf8),"txt")] {
            let protected = try RecoveryAttachment.attach(blob, to: data, ext: ext)
            XCTAssertEqual(try RecoveryAttachment.extract(protected, ext: ext), blob)
            let scan = try DocumentEngine.scan(data: protected, filename: "sample." + ext)
            XCTAssertEqual(scan.text, address)
            let output = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
            XCTAssertThrowsError(try RecoveryAttachment.extract(output, ext: ext))
        }
    }

    private func checkEnvelope(_ scan: ScannedDocument, copy: Data) throws -> Data {
        let key = SymmetricKey(size: .bits256)
        let saved = RecoveryRecord(filename: scan.source.lastPathComponent, original: scan.originalData, selected: scan.findings)
        let blob = try Recovery.seal(saved, key: key)
        let result = try RecoveryAttachment.attach(blob, to: copy, ext: scan.outputExtension)
        let recovered = try Recovery.open(RecoveryAttachment.extract(result, ext: scan.outputExtension), key: key)
        XCTAssertEqual(recovered.original, scan.originalData)
        XCTAssertEqual(recovered.mapping, saved.mapping)
        return result
    }

    func testBetaTextAndOfficeEncryptedRoundTrip() throws {
        for ext in ["txt", "docx", "xlsx"] {
            let scan = try DocumentEngine.scan(samples().appendingPathComponent("SAMPLE." + ext))
            XCTAssertEqual(scan.findings.map(\.value), ["alice@example.com"])
            let copy = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
            let wrapped = try checkEnvelope(scan, copy: copy)
            let processed = try DocumentEngine.scan(data: wrapped, filename: "protected." + ext)
            XCTAssertTrue(processed.findings.isEmpty, "\(ext): \(processed.text) — \(processed.findings.map(\.kind))")
            XCTAssertFalse(processed.text.contains("alice@example.com"))
            let unwrapped = try processed.sanitized(selecting: [])
            XCTAssertThrowsError(try RecoveryAttachment.extract(unwrapped, ext: ext))
        }
    }

    private func samples() throws -> URL {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Reference/Samples")
        guard FileManager.default.fileExists(atPath: dir.path) else { throw XCTSkip("Beta samples not present.") }
        return dir
    }

    func testBetaPDFFlattenAndRecovery() throws {
        let input = try samples().appendingPathComponent("SAMPLE.pdf")
        let scan = try DocumentEngine.scan(input)
        XCTAssertEqual(scan.findings.map(\.value), ["alice@example.com"])
        let output = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
        let protected = try checkEnvelope(scan, copy: output)
        let copy = try XCTUnwrap(PDFDocument(data: protected))
        XCTAssertEqual(copy.pageCount, 1)
        XCTAssertFalse(copy.string?.contains("alice@example.com") == true)
    }

    /// The system Vision service must be available to the test process.
    func testVisionAndEmbeddedOfficeImages() throws {
        guard ProcessInfo.processInfo.environment["IDIA_TEST_VISION"] == "1" else {
            throw XCTSkip("Use IDIA_TEST_VISION=1 outside a restricted shell for on-device OCR.")
        }
        let folder = try samples()
        for name in ["SAMPLE.png", "EMBEDDED-PICTURE.docx", "EMBEDDED-PICTURE.xlsx", "EMBEDDED-PICTURE-JPEG.docx", "EMBEDDED-PICTURE-JPEG.xlsx"] {
            let scan = try DocumentEngine.scan(folder.appendingPathComponent(name))
            XCTAssertTrue(scan.findings.contains(where: { $0.value == (name == "SAMPLE.png" ? "alice@example.com" : embedded) }))
            let copy = try scan.sanitized(selecting: Set(scan.findings.map(\.id)))
            let checked = try DocumentEngine.scan(data: copy, filename: name)
            XCTAssertTrue(checked.findings.isEmpty)
            XCTAssertTrue(checked.text.contains("agenda"))
            if name == "SAMPLE.png" {
                let protected = try checkEnvelope(scan, copy: copy)
                let source = try XCTUnwrap(CGImageSourceCreateWithData(protected as CFData, nil))
                XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
            }
        }
    }
}
