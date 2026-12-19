import Foundation
import IDIACore
import UniformTypeIdentifiers

/// Maps styled runs to one logical string, using paragraph/cell boundaries instead of run boundaries.
/// XML is re-parsed from the same immutable snapshot for each export so edits remain repeatable.
struct OfficeContent: Sendable {
    let archive: OfficeArchive
    let text: String
    let warnings: [String]
    let images: [Int: ImageContent]
    let parts: [Int: NSRange]
    let ext: String

    init(data: Data, ext: String, restoring: Bool = false) throws {
        self.ext = ext
        var archive = try OfficeArchive(data)
        archive.entries.removeAll { $0.name.lowercased() == "customxml/idia-v2.xml" }
        if let index = archive.entries.firstIndex(where: { $0.name == "[Content_Types].xml" }),
           let types = String(data: archive.entries[index].data, encoding: .utf8),
           types.contains("/customXml/idia-v2.xml") {
            let cleaned = types.replacingOccurrences(of: #"<Override PartName="/customXml/idia-v2.xml" ContentType="application/xml"/>"#, with: "")
            archive.entries[index].data = Data(cleaned.utf8)
        }
        self.archive = archive
        let names = Set(archive.entries.map(\.name))
        guard names.contains("[Content_Types].xml"),
              names.contains(ext == "docx" ? "word/document.xml" : "xl/workbook.xml"),
              ext != "xlsx" || names.contains(where: { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") })
        else { throw DocumentError.damaged }
        var text = "", images = [Int: ImageContent](), parts = [Int: NSRange]()
        var formula = false, noOCR = false, hyperlinks = false
        for (index, entry) in archive.entries.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                let name = entry.name.lowercased()
                guard !name.contains("/embeddings/"), !name.contains("/activex/"),
                      !name.contains("/externallinks/"), !name.hasPrefix("_xmlsignatures/"),
                      !name.hasSuffix(".bin") else { throw DocumentError.unsupported }
                if name.hasSuffix(".xml") || name.hasSuffix(".rels") || name.hasSuffix(".vml") {
                    let part = try TextPart(entry.data, ext: ext, name: name)
                    if !part.text.isEmpty { parts[index] = appendPart(part.text, to: &text) }
                    formula = formula || part.hasFormula
                    hyperlinks = hyperlinks || part.hasLink
                } else if name.hasSuffix(".png") || name.hasSuffix(".jpg") || name.hasSuffix(".jpeg") {
                    guard !restoring else { return }
                    guard images.count < 500 else { throw DocumentError.tooLarge }
                    let scan = try ImageContent(data: entry.data, text: &text)
                    images[index] = scan
                    if scan.regions.isEmpty { noOCR = true }
                } else if name.hasSuffix(".odttf") || name.hasSuffix(".ttf") {
                    return // embedded font
                } else {
                    throw DocumentError.unsupported
                }
            }
        }
        self.text = text
        self.parts = parts
        self.images = images
        var warnings: [String] = []
        if !images.isEmpty { warnings.append(ImageContent.warning) }
        if noOCR { warnings.append(localized("部分内嵌图片未提取到文字，请手动检查。", "Some embedded images yielded no readable text. Check them manually.")) }
        if formula { warnings.append(localized("替换公式单元格时会改为静态文本，其他公式请检查引用。", "Redacted formula cells become static text. Check references in other formulas.")) }
        if hyperlinks { warnings.append(localized("文档含外部链接，请检查目标和编码内容。", "External links are present. Check their destinations and encoded content.")) }
        self.warnings = warnings
    }

    func replacing(_ findings: [Finding]) throws -> Data {
        var output = archive
        for (index, entry) in archive.entries.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                if let range = parts[index] {
                    let relevant = findings.filter { NSIntersectionRange(range, $0.range).length > 0 }
                    if !relevant.isEmpty {
                        let part = try TextPart(entry.data, ext: ext, name: entry.name.lowercased())
                        guard part.text == (text as NSString).substring(with: range) else { throw DocumentError.cannotRender }
                        output.entries[index].data = try part.applying(relevant, offset: range.location)
                    }
                } else if let image = images[index] {
                    let type: UTType = entry.name.lowercased().hasSuffix(".png") ? .png : .jpeg
                    output.entries[index].data = try image.replacing(findings, format: type)
                }
            }
        }
        return try output.encoded()
    }
}

private final class TextPart {
    struct Span {
        let node: XMLNode
        let range: NSRange
        let cell: XMLElement?
    }

    private let document: XMLDocument
    private var spans: [Span] = []
    private var separate = true
    private var utf16Offset = 0
    private let spreadsheet: Bool
    private let metadata: Bool
    private(set) var text = ""
    private(set) var hasFormula = false
    private(set) var hasLink = false

    init(_ data: Data, ext: String, name: String) throws {
        guard data.count <= 96 * 1024 * 1024 else { throw DocumentError.tooLarge }
        guard let xml = String(data: data, encoding: .utf8), !xml.contains("\0"),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw DocumentError.unsafeArchive }
        document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace, .nodePreservePrefixes])
        spreadsheet = ext == "xlsx"
        metadata = name.hasPrefix("docprops/") || name.hasPrefix("customxml/")
        guard document.dtd == nil, let root = document.rootElement() else { throw DocumentError.unsafeArchive }
        try walk(root, cell: nil, depth: 0)
    }

    private func push(_ node: XMLNode, cell: XMLElement? = nil, isolated: Bool = false) {
        guard let value = node.stringValue, !value.isEmpty else { return }
        // Walking the full UTF-16 prefix for each non-ASCII cell is quadratic.
        if (separate || isolated) && !text.isEmpty {
            text.append("\n")
            utf16Offset += 1
        }
        let range = NSRange(location: utf16Offset, length: value.utf16.count)
        text.append(value)
        utf16Offset = NSMaxRange(range)
        spans.append(Span(node: node, range: range, cell: cell))
        separate = isolated
    }

    private func walk(_ node: XMLElement, cell: XMLElement?, depth: Int) throws {
        guard depth < 192, spans.count < 1_000_000 else { throw DocumentError.tooLarge }
        if spans.count.isMultiple(of: 1024) { try Task.checkCancellation() }
        let key = node.localName ?? ""
        let boundary = ["p", "c", "si", "tab", "br", "cr", "comment", "row", "rPh"].contains(key)
        if boundary { separate = true }
        defer { if boundary { separate = true } }
        switch key {
        case "Relationship":
            if node.attribute(forName: "TargetMode")?.stringValue?.lowercased() == "external" {
                guard node.attribute(forName: "Type")?.stringValue?.hasSuffix("/hyperlink") == true,
                      let link = node.attribute(forName: "Target") else { throw DocumentError.unsupported }
                hasLink = true
                push(link, isolated: true)
            }
            return
        case "altChunk", "object", "oleObject", "externalReference":
            throw DocumentError.unsupported
        case "t", "delText", "instrText", "delInstrText":
            if node.childCount > 0 && node.children?.contains(where: { $0.kind == .element }) == true {
                throw DocumentError.unsupported
            }
            push(node)
            return
        case "f" where spreadsheet:
            hasFormula = true
            push(node, cell: cell, isolated: true)
            return
        case "v" where spreadsheet:
            if let cell, cell.attribute(forName: "t")?.stringValue != "s" {
                push(node, cell: cell, isolated: true)
            } else if cell == nil { push(node, isolated: true) }
            return
        default:
            break
        }
        for attribute in node.attributes ?? [] where ["descr", "title", "author", "tooltip", "display", "initials"].contains(attribute.localName ?? "") {
            push(attribute, isolated: true)
        }
        let children = (node.children ?? []).compactMap { $0 as? XMLElement }
        if children.isEmpty && (metadata || ["author", "oddHeader", "oddFooter", "evenHeader", "evenFooter", "firstHeader", "firstFooter"].contains(key)) {
            push(node, isolated: true)
        }
        for child in children { try walk(child, cell: key == "c" ? node : cell, depth: depth + 1) }
    }

    func applying(_ findings: [Finding], offset: Int) throws -> Data {
        var start = 0
        var touched = Set<UUID>()
        var cells: [ObjectIdentifier: (XMLElement, String)] = [:]
        for span in spans {
            let range = NSRange(location: offset + span.range.location, length: span.range.length)
            while start < findings.count && NSMaxRange(findings[start].range) <= range.location { start += 1 }
            if start == findings.count { break }
            var end = start
            while end < findings.count && findings[end].range.location < NSMaxRange(range) { end += 1 }
            guard end > start, let original = span.node.stringValue else { continue }
            let value = NSMutableString(string: original)
            for finding in findings[start..<end].reversed() {
                let cut = NSIntersectionRange(range, finding.range)
                guard cut.length > 0 else { continue }
                touched.insert(finding.id)
                let local = NSRange(location: cut.location - range.location, length: cut.length)
                value.replaceCharacters(in: local, with: cut.location == finding.range.location ? finding.token : "")
            }
            if let cell = span.cell {
                cells[ObjectIdentifier(cell)] = (cell, value as String)
            } else {
                span.node.stringValue = value as String
            }
        }
        guard touched.count == findings.count else { throw DocumentError.cannotRender }
        for (_, entry) in cells {
            let (cell, value) = entry
            let prefix = cell.prefix.map { $0.isEmpty ? "" : $0 + ":" } ?? ""
            cell.removeAttribute(forName: "t")
            cell.addAttribute(XMLNode.attribute(withName: "t", stringValue: "inlineStr") as! XMLNode)
            let content = XMLElement(name: prefix + "is")
            content.addChild(XMLElement(name: prefix + "t", stringValue: value))
            cell.setChildren([content])
        }
        return document.xmlData(options: [.nodeCompactEmptyElement, .nodePreserveWhitespace, .nodePreservePrefixes])
    }
}
