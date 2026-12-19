import Darwin
import Foundation
import IDIACore

public enum DocumentError: LocalizedError, Equatable {
    case unsupported, unsafeArchive, tooLarge, damaged, unreadable, noText, cannotRender, noTokens
    public var errorDescription: String? {
        switch self {
        case .unsupported: return localized("暂不支持此文件类型或文档结构。", "Unsupported file type or document structure.")
        case .unsafeArchive: return localized("Office 文件损坏、加密或存在不安全的压缩项，已停止处理。", "Stopped on a damaged, encrypted or unsafe Office archive.")
        case .tooLarge: return localized("文件超出本机处理上限。原文件最大 150 MB，另有页面、解压和像素限制。", "Processing limit exceeded. Input limit is 150 MB. Page, archive and pixel limits also apply.")
        case .damaged: return localized("文件损坏、受密码保护或无法解析，未生成副本。", "This file is damaged, locked or unreadable. No copy was generated.")
        case .unreadable: return localized("请选择本机可读的普通文件，不能使用符号链接。", "Select a readable local regular file. Symbolic links are not allowed.")
        case .noText: return localized("未能提取文字，请手动核对文件。", "No text could be read. Review this file manually.")
        case .cannotRender: return localized("无法可靠定位或写入遮盖区域，已取消导出。", "Export stopped because the redaction could not be placed safely.")
        case .noTokens: return localized("文档中没有与本机映射匹配的标记。", "No tokens matched this Mac’s local mapping.")
        }
    }
}

func localized(_ zh: String, _ en: String) -> String {
    let locale = UserDefaults.standard.string(forKey:"language") ?? (Bundle.main.bundleIdentifier == "cc.idia.iora.mac" ? "zh-Hans" : Locale.preferredLanguages.first ?? "en")
    if locale.hasPrefix("zh-Hant") { return zh.applyingTransform(StringTransform("Hans-Hant"), reverse:false) ?? zh }
    return locale.hasPrefix("zh") ? zh : en
}

/// The renderer captures only immutable data from the scan. It never re-opens the original path.
public struct ScannedDocument: Sendable {
    public let source: URL
    public let originalData: Data
    public let text: String
    public let findings: [Finding]
    public let warnings: [String]
    public let outputExtension: String
    private let render: @Sendable ([Finding]) throws -> Data

    init(source: URL, originalData: Data, text: String, terms: [String], warnings: [String],
         outputExtension: String, render: @escaping @Sendable ([Finding]) throws -> Data) throws {
        self.source = source
        self.originalData = originalData
        self.text = text
        self.warnings = warnings
        self.outputExtension = outputExtension
        self.render = render
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DocumentError.noText }
        try Task.checkCancellation()
        findings = ScannerEngine(terms: terms).scan(text)
        try Task.checkCancellation()
    }

    public func sanitized(selecting selected: Set<UUID>) throws -> Data {
        try Task.checkCancellation()
        let chosen = findings.filter { selected.contains($0.id) }
        guard chosen.count == selected.count else { throw DocumentError.cannotRender }
        return try render(chosen)
    }
}

public enum DocumentEngine {
    public static let supportedExtensions = ["txt", "docx", "xlsx", "pdf", "png", "jpg", "jpeg", "heic", "tiff", "tif", "webp", "md", "csv", "tsv", "json", "log"]
    public static let maximumBytes = 150 * 1024 * 1024
    static let imageExtensions = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "webp"]

    public static func scan(_ url: URL, terms: [String] = []) throws -> ScannedDocument {
        try scan(data: read(url), source: url, terms: terms)
    }

    public static func scan(data: Data, filename: String, terms: [String] = []) throws -> ScannedDocument {
        try scan(data: data, source: URL(fileURLWithPath: filename), terms: terms)
    }

    private static func scan(data: Data, source: URL, terms: [String]) throws -> ScannedDocument {
        guard data.count <= maximumBytes else { throw DocumentError.tooLarge }
        let ext = source.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { throw DocumentError.unsupported }
        switch ext {
        case "docx", "xlsx":
            let office = try OfficeContent(data: data, ext: ext)
            return try ScannedDocument(source: source, originalData: data, text: office.text, terms: terms,
                warnings: office.warnings, outputExtension: ext) { try office.replacing($0) }
        case "pdf":
            let pdf = try PDFContent(data: data)
            return try ScannedDocument(source: source, originalData: data, text: pdf.text, terms: terms,
                warnings: pdf.warnings, outputExtension: ext) { try pdf.replacing($0) }
        case let type where imageExtensions.contains(type):
            var text = ""
            let scan = try ImageContent(data: data, text: &text)
            return try ScannedDocument(source: source, originalData: data, text: text, terms: terms,
                warnings: [ImageContent.warning], outputExtension: "png") { try scan.replacing($0) }
        default:
            let (plain, encoding) = try decode(data)
            let warnings = ext == "json" ? [localized("按纯文本处理，请检查替换后的 JSON 语法。", "Processed as plain text. Verify JSON syntax after replacement.")] : []
            return try ScannedDocument(source: source, originalData: data, text: plain, terms: terms,
                warnings: warnings, outputExtension: ext) { chosen in
                guard let result = redact(plain, findings: chosen).data(using: encoding) else { throw DocumentError.cannotRender }
                return result
            }
        }
    }

    /// Resolve exact known tokens in edited text or Office files, even across adjacent styled runs.
    /// Image and PDF originals are recovered from the encrypted snapshot instead.
    public static func restore(_ url: URL, mapping: [String: String]) throws -> Data {
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext), !imageExtensions.contains(ext), ext != "pdf" else { throw DocumentError.unsupported }
        let data = try read(url)
        if ext == "docx" || ext == "xlsx" {
            let office = try OfficeContent(data: data, ext: ext, restoring: true)
            return try office.replacing(replacements(in: office.text, mapping: mapping))
        }
        let (plain, encoding) = try decode(data)
        let restored = try redact(plain, findings: replacements(in: plain, mapping: mapping))
        guard let result = restored.data(using: encoding) else { throw DocumentError.cannotRender }
        return result
    }

    private static func replacements(in text: String, mapping: [String: String]) throws -> [Finding] {
        let ns = text as NSString
        let pattern = try NSRegularExpression(pattern: #"\[[A-Z0-9_]{1,48}_[0-9A-F]{12}\]"#)
        let found = pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { hit -> Finding? in
            let token = ns.substring(with: hit.range)
            guard let original = mapping[token] else { return nil }
            return Finding(kind: "restore", value: token, range: hit.range, token: original)
        }
        guard !found.isEmpty else { throw DocumentError.noTokens }
        return found
    }

    private static func decode(_ data: Data) throws -> (String, String.Encoding) {
        let encoding: String.Encoding = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
        guard let string = String(data: data, encoding: encoding), !string.contains("\0") else { throw DocumentError.damaged }
        if let start = string.range(of: "\n\n" + Recovery.marker + "\n", options: .backwards),
           string.hasSuffix("\n" + Recovery.end), (try? Recovery.extract(string)) != nil {
            return (String(string[..<start.lowerBound]), encoding)
        }
        return (string, encoding)
    }

    private static func read(_ url: URL) throws -> Data {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { throw DocumentError.unreadable }
        let fd = url.withUnsafeFileSystemRepresentation { ptr in
            ptr.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard fd >= 0 else { throw DocumentError.unreadable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw DocumentError.unreadable }
        guard info.st_size <= maximumBytes else { throw DocumentError.tooLarge }
        let data = try file.read(upToCount: Int(info.st_size) + 1) ?? Data()
        guard data.count == info.st_size else { throw DocumentError.unreadable }
        return data
    }
}

/// Append a text part and remember its position in the shared UTF-16 coordinate space.
@discardableResult func appendPart(_ value: String, to text: inout String, separate: Bool = true) -> NSRange {
    if separate && !text.isEmpty { text.append("\n") }
    let start = text.utf16.count
    text.append(value)
    return NSRange(location: start, length: value.utf16.count)
}
