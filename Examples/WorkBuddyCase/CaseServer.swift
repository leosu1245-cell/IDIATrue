import Foundation
import CryptoKit
import Darwin
import IDIACore
import IDIAFiles

private typealias Object = [String: Any]
private let gateway = "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp"
private let fixtureHash = "b3a384aebeeb828439b81d81261033dba846c2cd4eba4d59d4fa7a805cdf3315"
private let rulesHash = "3b8ec7018ee9582e83ab1de42d531c33d525ba9520109332e38d087ccbbac1c6"
private let readTool = "idia_case_read", editTool = "idia_case_edit"
private enum Refusal: Error { case denied }
private func require(_ value: Bool) throws { if !value { throw Refusal.denied } }
private func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

// Do not accept arguments pointing at links. Pin each open file by its descriptor.
private func readFile(_ path: String, hash: String? = nil) throws -> Data {
    try require(path.hasPrefix("/") && !path.contains("\0"))
    let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
    try require(fd >= 0)
    defer { close(fd) }
    var info = stat()
    try require(fstat(fd, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG && info.st_nlink == 1
                && info.st_size > 0 && info.st_size < 1_048_576)
    let bytes = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: Int(info.st_size) + 1) ?? Data()
    try require(bytes.count == info.st_size)
    if let hash { try require(digest(bytes) == hash) }
    return bytes
}

private func directory(_ path: String) throws -> Int32 {
    try require(path.hasPrefix("/") && path != "/" && !path.contains("\0"))
    let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
    try require(fd >= 0)
    return fd
}

private func writeNew(_ data: Data, in dir: Int32, name: String) throws {
    try require(!name.contains("/") && !name.hasPrefix(".") && name.hasSuffix(".docx"))
    let fd = openat(dir, name, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    try require(fd >= 0)
    defer { close(fd) }
    do {
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
        try require(fsync(fd) == 0)
    } catch { unlinkat(dir, name, 0); throw error }
}

// The server never prints the fixture to a terminal or a direct MCP caller.
// Check the actual parent image and its policy argument, not an environment claim.
private func verifyParent(_ pid: pid_t) throws {
    var path = [CChar](repeating: 0, count: 4096)
    try require(pid > 1 && getppid() == pid && proc_pidpath(pid, &path, UInt32(path.count)) > 0
                && String(cString: path) == gateway)
    var mib = [CTL_KERN, KERN_PROCARGS2, pid]
    var bytes = [UInt8](repeating: 0, count: 262_144)
    var size = bytes.count
    try require(sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 && size > 4)
    let argc = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
    try require((7...64).contains(argc))
    // Native argc, executable path, padding, argv, then environment. Ignore the latter.
    let argv = bytes[4..<size].split(separator: 0, maxSplits: argc + 1).dropFirst().prefix(argc)
        .map { String(decoding: $0, as: UTF8.self) }
    guard let stop = argv.firstIndex(of: "--") else { throw Refusal.denied }
    let opts = Array(argv[..<stop].dropFirst())
    guard opts.count == 6, Set(stride(from: 0, to: 6, by: 2).map({ opts[$0] })) == ["--policy","--allow","--audit"],
          let policy = opts.firstIndex(of: "--policy"), let allowed = opts.firstIndex(of: "--allow") else { throw Refusal.denied }
    try require(Set(opts[allowed + 1].split(separator: ",").map(String.init)) == [readTool, editTool])
    _ = try readFile(opts[policy + 1], hash: rulesHash)
}

private func bodyXML(_ archive: OfficeArchive) throws -> String {
    guard let entry = archive.entries.first(where: { $0.name == "word/document.xml" }),
          let xml = String(data: entry.data, encoding: .utf8) else { throw Refusal.denied }
    return xml
}

// Preserve table row boundaries for the agent, especially amounts, dates and voucher references.
private func caseText(_ data: Data) throws -> String {
    let xml = try bodyXML(OfficeArchive(data))
    let parsed = try XMLDocument(xmlString: xml, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace])
    guard let body = parsed.rootElement()?.elements(forLocalName: "body", uri: "http://schemas.openxmlformats.org/wordprocessingml/2006/main").first else { throw Refusal.denied }
    func children(_ node: XMLNode, _ name: String) -> [XMLNode] { (node.children ?? []).filter { $0.localName == name } }
    func paragraph(_ p: XMLNode) -> String {
        switch p.localName {
        case "t": return p.stringValue ?? ""
        case "br", "cr", "tab": return "\n"
        default: return (p.children ?? []).map(paragraph).joined()
        }
    }
    var lines = [String]()
    for child in body.children ?? [] {
        if child.localName == "p" { lines.append(paragraph(child)) }
        if child.localName == "tbl" {
            for row in children(child, "tr") {
                let cells = children(row, "tc").map { children($0, "p").map(paragraph).joined(separator: " ") }
                lines.append(cells.joined(separator: "  |  "))
            }
        }
    }
    return lines.joined(separator: "\n")
}

private struct CaseFile {
    let terms: [String]
    let template: Data
    let text: String
    let originals: Set<String>

    init(_ source: String, policy: String) throws {
        try require(source.lowercased().hasSuffix(".docx"))
        let fields = try JSONDecoder().decode([String:[String]].self, from: readFile(policy, hash: rulesHash))
        guard let words = fields["terms"], !words.isEmpty else { throw Refusal.denied }
        terms = words
        let bytes = try readFile(source, hash: fixtureHash)
        let doc = try DocumentEngine.scan(data: bytes, filename: "042.docx", terms: words)
        let values = doc.findings.map(\.value)
        originals = Set(values)
        try require(doc.warnings.isEmpty && values.count == 74 && originals.count == 52)
        text = try caseText(bytes)
        try require(ScannerEngine(terms: words).scan(text).map(\.value) == values)
        // The template is reproducible. Token IDs are based only on the encounter
        // order of the 52 synthetic values. No source values enter the token IDs.
        var archive = try OfficeArchive(doc.sanitized(selecting: Set(doc.findings.map(\.id))))
        var xml = try bodyXML(archive)
        var seen = Set<String>()
        for hit in doc.findings where seen.insert(hit.token).inserted {
            let digits = digest(Data("CASE-042/marker/\(seen.count)".utf8)).uppercased()
            let suffix = digits.prefix(6) + "A" + digits.suffix(5)
            let token = "[\(hit.kind.uppercased())_\(suffix)]"
            xml = xml.replacingOccurrences(of: hit.token, with: token)
        }
        // Longer markers in the expense exhibit must leave room for its closing note.
        guard let exhibit = xml.range(of: "附件三　费用明细与核对说明") else { throw Refusal.denied }
        let expense = String(xml[exhibit.lowerBound...])
            .replacingOccurrences(of: "<w:pPr/>", with: #"<w:pPr><w:spacing w:line="316" w:lineRule="exact" w:after="76"/></w:pPr>"#)
            .replacingOccurrences(of: #"<w:keepNext w:val="0"/></w:pPr><w:r><w:t>[CUSTOM_"#,
                                  with: #"<w:keepNext w:val="0"/></w:pPr><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t>[CUSTOM_"#)
        xml.replaceSubrange(exhibit.lowerBound..., with: expense)
        guard let i = archive.entries.firstIndex(where: { $0.name == "word/document.xml" }) else { throw Refusal.denied }
        archive.entries[i].data = Data(xml.utf8)
        template = try archive.encoded()
        try validate(template)
    }

    private func clean(_ value: String) throws {
        try require(!terms.contains { value.localizedCaseInsensitiveContains($0) })
        try require(!originals.contains { value.localizedCaseInsensitiveContains($0) })
    }

    private func validate(_ data: Data) throws {
        let doc = try DocumentEngine.scan(data: data, filename: "042.docx", terms: terms)
        try clean(doc.text)
        try require(doc.warnings.isEmpty)
        // The scanner also flags the masked payloads in the three credential
        // assignments. Only those exact three marker ranges may survive.
        let ns = doc.text as NSString
        let pattern = try NSRegularExpression(pattern: #"\[SECRET_[A-F0-9]{12}\]"#)
        let masks = pattern.matches(in: doc.text, range: NSRange(location: 0, length: ns.length))
        try require(masks.count == 3 && doc.findings.count == 3)
        for (hit, mask) in zip(doc.findings, masks) {
            try require(hit.kind == "secret" && hit.range.location == mask.range.location &&
                        (hit.range.length == mask.range.length - 1 || hit.range.length == mask.range.length))
        }
    }

    func verifyTemplate(_ path: String) throws {
        try require(path.lowercased().hasSuffix(".docx"))
        // Byte equality also covers all relationships, document properties, and hidden ZIP members.
        let candidate = try readFile(path)
        try require(candidate == template)
    }

    func append(_ review: String, output: Int32) throws -> String {
        let matter = review.trimmingCharacters(in: .whitespacesAndNewlines)
        try require((4...6000).contains(matter.count) && matter.utf8.count <= 24_000
                    && matter.range(of: #"\p{Han}"#, options: .regularExpression) != nil)
        let normalized = matter.precomposedStringWithCompatibilityMapping
        try require(normalized.unicodeScalars.allSatisfy {
            $0 == "\n" || $0 == "\r" || ![.control, .format, .privateUse, .unassigned].contains($0.properties.generalCategory)
        })
        try require(normalized.range(of: #"(?i)(?:[a-z][a-z0-9+.-]*://|www\.|mailto:|file:|\\\\|[<>]|@|(?:[a-z0-9-]+\.)+[a-z]{2,}\b)"#, options: .regularExpression) == nil)
        for value in [matter, normalized, normalized.filter({ !$0.isWhitespace })] {
            try clean(value)
            try require(ScannerEngine(terms: terms).scan(value).isEmpty)
        }
        let paragraphs = matter.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        try require(paragraphs.count <= 100)
        var archive = try OfficeArchive(template)
        var xml = try bodyXML(archive)
        guard let insertion = xml.range(of: "<w:sectPr", options: .backwards),
              let i = archive.entries.firstIndex(where: { $0.name == "word/document.xml" }) else { throw Refusal.denied }
        var extra = #"<w:p><w:pPr><w:pStyle w:val="Title"/><w:keepNext/><w:pageBreakBefore/></w:pPr><w:r><w:t>案卷复核意见</w:t></w:r></w:p><w:p><w:pPr><w:pStyle w:val="Docket"/><w:keepNext/></w:pPr><w:r><w:t>CASE-042     /     WorkBuddy 复核稿     /     仅供模拟演示</w:t></w:r></w:p>"#
        for line in paragraphs {
            let escaped = line.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            let heading = line.count <= 48 && line.range(of: #"^[一二三四五六七八九十]+[、.]"#, options: .regularExpression) != nil
            let style = heading ? #"<w:pStyle w:val="Heading1"/><w:keepNext/>"# : #"<w:widowControl/><w:spacing w:after="140" w:line="360" w:lineRule="auto"/>"#
            extra += "<w:p><w:pPr>\(style)</w:pPr><w:r><w:t xml:space=\"preserve\">\(escaped)</w:t></w:r></w:p>"
        }
        xml.insert(contentsOf: extra, at: insertion.lowerBound)
        archive.entries[i].data = Data(xml.utf8)
        let final = try archive.encoded()
        try validate(final)
        let name = "IDIA-042-复核稿-\(UUID().uuidString.prefix(8)).docx"
        try writeNew(final, in: output, name: name)
        return name
    }
}

private let tools: [Object] = [
    ["name": readTool, "description": "读取唯一的 CASE-042 模拟案卷。表格每行一条记录，返回内容已由 IDIA 审查。无需参数。",
     "inputSchema": ["type":"object","properties":Object(),"additionalProperties":false] as Object,
     "annotations": ["readOnlyHint":true]],
    ["name": editTool, "description": "同一连接先调用 idia_case_read，再将中文复核意见写入独立脱敏 Word 副本。review 使用纯文本，换行分段，不含链接、个人信息或路径。",
     "inputSchema": ["type":"object","required":["review"],"properties":["review":["type":"string","maxLength":6000] as Object],"additionalProperties":false] as Object]
]

private func send(_ frame: Object) throws {
    var data = try JSONSerialization.data(withJSONObject: frame, options: [.withoutEscapingSlashes])
    data.append(10)
    try FileHandle.standardOutput.write(contentsOf: data)
}

private func serve(_ source: String, _ template: String, _ output: String) throws {
    let pid = getppid()
    try verifyParent(pid)
    let policy = (source as NSString).deletingLastPathComponent + "/policy.json"
    let record = try CaseFile(source, policy: policy)
    try record.verifyTemplate(template)
    let dir = try directory(output)
    defer { close(dir) }
    var initialized = false, didRead = false
    while let line = readLine() {
        guard line.utf8.count <= 131_072, let frame = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object,
              frame["jsonrpc"] as? String == "2.0", let method = frame["method"] as? String else { throw Refusal.denied }
        guard let id = frame["id"] as? Int else { continue }
        let params = frame["params"] as? Object ?? [:]
        let meta = params["_meta"] as? Object
        let modern = meta?["io.modelcontextprotocol/protocolVersion"] as? String == "2026-07-28"
        let capabilities = ["tools": Object()]
        var result = Object()
        do {
            switch method {
            case "initialize":
                try require(!initialized)
                initialized = true
                result = ["protocolVersion": params["protocolVersion"] as? String ?? "2025-11-25",
                          "serverInfo": ["name":"IDIA WorkBuddy Case", "version":"1.0"], "capabilities":capabilities]
            case "server/discover" where modern:
                result = ["supportedVersions":["2026-07-28"],"capabilities":capabilities,"ttlMs":0]
            case "tools/list" where initialized || modern:
                result = ["tools":tools]
            case "tools/call" where initialized || modern:
                try verifyParent(pid)
                guard let name = params["name"] as? String, let args = params["arguments"] as? Object else { throw Refusal.denied }
                let reply: String
                if name == readTool && args.isEmpty {
                    _ = try readFile(source, hash: fixtureHash)
                    try record.verifyTemplate(template)
                    reply = record.text
                    didRead = true
                } else if name == editTool, didRead, args.count == 1, let review = args["review"] as? String {
                    try record.verifyTemplate(template)
                    let file = try record.append(review, output: dir)
                    reply = "已在指定目录生成独立脱敏副本，原件未改动。\n" + file
                } else { throw Refusal.denied }
                result = ["content":[["type":"text","text":reply]]]
            default: throw Refusal.denied
            }
            if modern { result["resultType"] = "complete" }
            try send(["jsonrpc":"2.0","id":id,"result":result])
        } catch {
            try send(["jsonrpc":"2.0","id":id,"error":["code":-32602,"message":"请求未通过案卷检查。"] as Object])
        }
    }
}

@main private struct CaseServer {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            if args.count == 4 && args[0] == "--prepare" {
                let dossier = try CaseFile(args[1], policy: args[2])
                let target = args[3] as NSString
                let fd = try directory(target.deletingLastPathComponent)
                defer { close(fd) }
                try writeNew(dossier.template, in: fd, name: target.lastPathComponent)
                print("脱敏模板已生成，已校验 74 处替换和 52 个不同值。")
            } else if args.count == 3 {
                try serve(args[0], args[1], args[2])
            } else { throw Refusal.denied }
        } catch {
            FileHandle.standardError.write(Data("IDIA 案卷工具已停止。请核对网关、原件、模板、策略和输出目录。\n".utf8))
            exit(1)
        }
    }
}
