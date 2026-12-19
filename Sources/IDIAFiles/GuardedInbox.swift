import CryptoKit
import Darwin
import Foundation
import IDIACore

/// Errors intentionally do not include filenames, paths, terms or extracted text.
public enum GuardedInboxError: Error, LocalizedError, Equatable, Sendable {
    case invalidFolders, overlap, invalidFile, unsupported, tooLarge, hiddenContent
    case unreadable, changed, alreadyPublished, writeFailed

    public var errorDescription: String? {
        switch self {
        case .invalidFolders:
            return localized("请选择两个可读取的本机文件夹，不可使用链接。", "Choose two readable local folders without links.")
        case .overlap:
            return localized("收件目录与 Agent 目录必须分开，不能相同或互相嵌套。", "The inbox and Agent folder must be separate and cannot be nested.")
        case .invalidFile:
            return localized("仅处理首层普通文件，已拒绝链接、隐藏文件或云端占位文件。", "Only local top-level regular files are accepted. Links, hidden files and cloud placeholders are blocked.")
        case .unsupported:
            return localized("仅接受 TXT、MD 和简单 DOCX。", "Only TXT, MD and simple DOCX files are accepted.")
        case .tooLarge:
            return localized("文件超过 8 MiB，或解压后的正文过大。", "The file exceeds 8 MiB or its expanded content is too large.")
        case .hiddenContent:
            return localized("含隐藏内容、嵌入对象、外部链接或无法核实的结构，请手动检查。", "Hidden content, embedded objects, external links or unverifiable structures require manual review.")
        case .unreadable:
            return localized("未能完整读取、脱敏或验证文件，已停止发布。", "The file could not be fully read, redacted or verified. Nothing was published.")
        case .changed:
            return localized("原件或目标目录已变化，请重新扫描。", "The original or destination changed. Scan again.")
        case .alreadyPublished:
            return localized("此版本已经发布，未覆盖现有副本。", "This version was already published. No file was overwritten.")
        case .writeFailed:
            return localized("无法安全写入 Agent 目录，请检查权限和剩余空间。", "Could not safely publish to the Agent folder. Check permissions and free space.")
        }
    }
}

/// A prepared item holds the protected payload and a reference for later revalidation.
/// Only the anonymous identifier, format and count belong in UI or audit logs.
public struct GuardedItem: Identifiable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let id: String
    public let submissionID: String
    public var folderIdentity: String { folders.identityKey }
    public let count: Int
    public let outputExtension: String
    fileprivate let file: URL
    fileprivate let output: URL
    fileprivate let folders: FolderPair
    fileprivate let original: FileStamp
    fileprivate let digest: Data
    fileprivate let payload: Data

    public var description: String { "IDIA-\(id).\(outputExtension)" }
    public var debugDescription: String { description }
    /// Record consumption before asking or publishing. Persist only an opaque
    /// version marker. Pausing or changing a tag must never release a denied file.
    public func claimOnce(in ledger: URL) throws -> Bool {
        let dir = try InboxFolders.directory(ledger)
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw GuardedInboxError.invalidFolders
        }
        let fd = openat(dir, submissionID, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd < 0 && errno == EEXIST { return false }
        guard fd >= 0 else { throw GuardedInboxError.writeFailed }
        defer { close(fd) }
        guard fsync(fd) == 0 else { throw GuardedInboxError.writeFailed }
        return true
    }
    public var customMirror: Mirror { Mirror(self, children: ["id": id, "count": count, "outputExtension": outputExtension]) }

    /// False if an unrelated file, symlink or changed directory occupies the destination.
    public var isPublished: Bool {
        guard let dirs = try? InboxFolders(source: file.deletingLastPathComponent(), output: output),
              dirs.identity == folders else { return false }
        return dirs.matches(description, data: payload)
    }

    /// Always re-checks the source and both directories. The caller must prepare a fresh
    /// item if the enabled term set changes while the review UI is open.
    @discardableResult public func publish() throws -> URL {
        try Task.checkCancellation()
        let dirs = try InboxFolders(source: file.deletingLastPathComponent(), output: output)
        guard dirs.identity == folders else { throw GuardedInboxError.changed }
        let name = description
        if dirs.matches(name, data: payload) { throw GuardedInboxError.alreadyPublished }
        let stage = ".idia-" + UUID().uuidString + ".partial"
        let fd = openat(dirs.output, stage, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw GuardedInboxError.writeFailed }
        var committed = false
        defer {
            if !committed && dirs.sameEntry(stage, as: fd) { _ = unlinkat(dirs.output, stage, 0) }
            close(fd)
        }
        do {
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: payload)
        } catch { throw GuardedInboxError.writeFailed }
        guard fsync(fd) == 0, dirs.sameEntry(stage, as: fd) else { throw GuardedInboxError.writeFailed }
        try Task.checkCancellation()
        // Re-read *after* staging. Only the immutable, scanned payload can ever be committed.
        guard let check = try? dirs.snapshot(file.lastPathComponent),
              check.stamp == original, Data(SHA256.hash(data: check.bytes)) == digest,
              let current = try? InboxFolders(source: file.deletingLastPathComponent(), output: output),
              current.identity == folders, dirs.sameEntry(stage, as: fd) else { throw GuardedInboxError.changed }
        try Task.checkCancellation()
        guard renameatx_np(dirs.output, stage, dirs.output, name, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST, dirs.matches(name, data: payload) { throw GuardedInboxError.alreadyPublished }
            throw GuardedInboxError.writeFailed
        }
        committed = true
        guard dirs.sameEntry(name, as: fd) else { throw GuardedInboxError.writeFailed }
        return output.appendingPathComponent(name)
    }
}

public enum GuardedInbox {
    public static let maximumBytes = 8 * 1024 * 1024

    public static func identity(_ source: URL, output: URL) throws -> String {
        try InboxFolders(source: source, output: output).identity.identityKey
    }

    /// Enumerate exactly one level using the validated directory descriptor.
    public static func enumerate(_ source: URL, output: URL) throws -> [URL] {
        let dirs = try InboxFolders(source: source, output: output)
        let duplicate = dup(dirs.source)
        guard duplicate >= 0 else { throw GuardedInboxError.invalidFolders }
        guard let cursor = fdopendir(duplicate) else {
            close(duplicate)
            throw GuardedInboxError.invalidFolders
        }
        defer { closedir(cursor) }
        var files: [URL] = []
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(cursor) else {
                if errno != 0 { throw GuardedInboxError.invalidFolders }
                break
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(bytes: $0.prefix(length), encoding: .utf8) }
            guard let name, goodName(name) else { continue }
            var info = stat()
            guard fstatat(dirs.source, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  regular(info), info.st_dev == dirs.identity.source.device else { continue }
            files.append(source.appendingPathComponent(name, isDirectory: false))
        }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static func prepare(_ file: URL, output: URL, terms: [String]) throws -> GuardedItem {
        try Task.checkCancellation()
        guard local(file), goodName(file.lastPathComponent) else { throw GuardedInboxError.invalidFile }
        let ext = file.pathExtension.lowercased()
        guard ["txt", "md", "docx"].contains(ext) else { throw GuardedInboxError.unsupported }
        let dirs = try InboxFolders(source: file.deletingLastPathComponent(), output: output)
        let snapshot = try dirs.snapshot(file.lastPathComponent)
        let unique = Array(Set(terms.filter { !$0.isEmpty })).sorted()
        let digest = Data(SHA256.hash(data: snapshot.bytes))
        var hash = SHA256()
        // Version the publication policy. Identical rescans and term reordering remain stable.
        hash.update(data: Data("IDIA-inbox-v1\0".utf8))
        hash.update(data: Data("\(dirs.identity.source.device)-\(dirs.identity.source.inode)\0".utf8))
        hash.update(data: Data(file.lastPathComponent.utf8))
        hash.update(data: digest)
        let submission = hash.finalize().map { String(format: "%02x", $0) }.joined()
        hash.update(data: try JSONEncoder().encode(unique))
        let id = hash.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
        do {
            let content = try InboxContent.protect(snapshot.bytes, ext: ext, terms: unique)
            try Task.checkCancellation()
            return GuardedItem(id: id, submissionID: submission, count: content.count, outputExtension: ext,
                               file: file, output: output, folders: dirs.identity,
                               original: snapshot.stamp, digest: digest, payload: content.data)
        } catch is CancellationError { throw CancellationError() }
        catch let error as GuardedInboxError { throw error }
        catch { throw GuardedInboxError.unreadable }
    }
}

private func local(_ url: URL) -> Bool {
    url.isFileURL && (url.host == nil || url.host == "" || url.host == "localhost") &&
    !url.path.contains("\0") && !url.pathComponents.contains("..") && !url.pathComponents.contains(".")
}

private func goodName(_ name: String) -> Bool {
    !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") &&
        !name.contains(":") && name.rangeOfCharacter(from: .controlCharacters) == nil
}

private func regular(_ info: stat) -> Bool {
    info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1 && info.st_flags & UInt32(UF_HIDDEN | SF_DATALESS) == 0
}

fileprivate struct Node: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    init(_ info: stat) { device = info.st_dev; inode = info.st_ino }
}

fileprivate struct FolderPair: Equatable, Sendable {
    let source: Node
    let output: Node
    var identityKey: String { "\(source.device)-\(source.inode)/\(output.device)-\(output.inode)" }
}

fileprivate struct FileStamp: Equatable, Sendable {
    let node: Node
    let size: off_t
    let modified: Int
    let nanos: Int
    let changed: Int
    let changeNanos: Int
    init(_ info: stat) {
        node = Node(info)
        size = info.st_size
        modified = info.st_mtimespec.tv_sec
        nanos = info.st_mtimespec.tv_nsec
        changed = info.st_ctimespec.tv_sec
        changeNanos = info.st_ctimespec.tv_nsec
    }
}

private final class InboxFolders {
    let source: Int32
    let output: Int32
    let identity: FolderPair

    init(source: URL, output: URL) throws {
        let src = try Self.directory(source)
        do {
            let dst = try Self.directory(output)
            do {
                let pair = FolderPair(source: try Self.node(src), output: try Self.node(dst))
                guard try !Self.contains(src, ancestor: pair.output), try !Self.contains(dst, ancestor: pair.source) else {
                    throw GuardedInboxError.overlap
                }
                self.source = src
                self.output = dst
                identity = pair
            } catch { close(dst); throw error }
        } catch { close(src); throw error }
    }

    deinit { close(source); close(output) }

    fileprivate static func directory(_ url: URL) throws -> Int32 {
        guard local(url), url.path.hasPrefix("/"), url.path != "/" else { throw GuardedInboxError.invalidFolders }
        // macOS exposes /tmp and /var as fixed aliases for the physical /private hierarchy.
        // Do not resolve any user-selected link, including intermediate components.
        var path = url.path
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") { path = "/private" + path }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw GuardedInboxError.invalidFolders }
        var volume = statfs()
        guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            close(fd)
            throw GuardedInboxError.invalidFolders
        }
        return fd
    }

    private static func node(_ fd: Int32) throws -> Node {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw GuardedInboxError.invalidFolders }
        return Node(info)
    }

    private static func contains(_ start: Int32, ancestor: Node) throws -> Bool {
        var cursor = dup(start)
        guard cursor >= 0 else { throw GuardedInboxError.invalidFolders }
        defer { close(cursor) }
        var previous = try node(cursor)
        for _ in 0..<512 {
            if previous == ancestor { return true }
            let parent = openat(cursor, "..", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard parent >= 0 else { throw GuardedInboxError.invalidFolders }
            close(cursor)
            cursor = parent
            let next = try node(cursor)
            if next == previous { return false }
            previous = next
        }
        throw GuardedInboxError.invalidFolders
    }

    func snapshot(_ name: String) throws -> (bytes: Data, stamp: FileStamp) {
        var before = stat()
        guard goodName(name), fstatat(source, name, &before, AT_SYMLINK_NOFOLLOW) == 0,
              regular(before), before.st_dev == identity.source.device else { throw GuardedInboxError.invalidFile }
        guard before.st_size > 0 else { throw GuardedInboxError.unreadable }
        guard before.st_size <= GuardedInbox.maximumBytes else { throw GuardedInboxError.tooLarge }
        let fd = openat(source, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_NOCTTY | O_CLOEXEC)
        guard fd >= 0 else { throw GuardedInboxError.invalidFile }
        defer { close(fd) }
        let stamp = FileStamp(before)
        var current = stat()
        guard fstat(fd, &current) == 0, regular(current), FileStamp(current) == stamp else { throw GuardedInboxError.changed }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let result = try? handle.read(upToCount: Int(stamp.size) + 1), result.count == stamp.size,
              fstat(fd, &current) == 0, regular(current), FileStamp(current) == stamp,
              fstatat(source, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
              regular(current), FileStamp(current) == stamp else { throw GuardedInboxError.changed }
        return (result, stamp)
    }

    func sameEntry(_ name: String, as fd: Int32) -> Bool {
        var entry = stat(), descriptor = stat()
        return fstat(fd, &descriptor) == 0 && regular(descriptor) &&
            fstatat(output, name, &entry, AT_SYMLINK_NOFOLLOW) == 0 && regular(entry) && Node(entry) == Node(descriptor)
    }

    func matches(_ name: String, data: Data) -> Bool {
        let fd = openat(output, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_NOCTTY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard sameEntry(name, as: fd), fstat(fd, &info) == 0, info.st_size == data.count else { return false }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        return (try? file.read(upToCount: data.count + 1)) == data && sameEntry(name, as: fd)
    }
}

private enum InboxContent {
    static func protect(_ bytes: Data, ext: String, terms: [String]) throws -> (data: Data, count: Int) {
        let input: String
        if ext == "docx" {
            input = try wordText(bytes)
        } else {
            let encoding: String.Encoding = bytes.starts(with: [0xff, 0xfe]) || bytes.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
            guard let decoded = String(data: bytes, encoding: encoding) else { throw GuardedInboxError.unreadable }
            input = decoded.hasPrefix("\u{feff}") ? String(decoded.dropFirst()) : decoded
        }
        let text = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard text.utf8.count <= GuardedInbox.maximumBytes else { throw GuardedInboxError.tooLarge }
        // Exclude invisible control sequences and unreviewable mixed-content containers.
        let controls = CharacterSet.controlCharacters.union(.illegalCharacters).subtracting(CharacterSet(charactersIn: "\t\n"))
        guard text.rangeOfCharacter(from: controls) == nil, !text.contains("\u{fffd}"),
              !text.contains(Recovery.marker), !text.contains(Recovery.end),
              text.range(of: #"(?i)<!--|<\s*(?:script|iframe|object|embed|img|svg|style|html|a)\b|data:[^,\s]{0,100};base64,"#, options: .regularExpression) == nil
        else { throw GuardedInboxError.hiddenContent }
        if ext == "md" {
            guard text.range(of: #"(?im)\]\s*\(|^\s*\[[^\]\n]{1,512}\]\s*:|(?:https?|file)://|<[^>\n]{1,512}>"#, options: .regularExpression) == nil else {
                throw GuardedInboxError.hiddenContent
            }
        }
        // Use the exact same scanner as the app. Deterministic, non-reversible tokens make
        // an already published copy byte-comparable on the next scan without a sidecar.
        let scan = try DocumentEngine.scan(data: Data(text.utf8), filename: "inbox.txt", terms: terms)
        guard scan.warnings.isEmpty, scan.text == text else { throw GuardedInboxError.hiddenContent }
        try Task.checkCancellation()
        var labels = [String: String]()
        let redactions = scan.findings.map { hit -> Finding in
            let token = labels[hit.value] ?? "[\(hit.kind.uppercased())_\(labels.count + 1)]"
            labels[hit.value] = token
            return Finding(id: hit.id, kind: hit.kind, value: hit.value, range: hit.range, token: token)
        }
        let protected = redact(text, findings: redactions)
        guard protected != "[IDIA_BLOCKED]", !protected.isEmpty else { throw GuardedInboxError.unreadable }
        // Verify the actual outgoing text. A password label may still trigger on its
        // replacement token, but a match extending into original text is never safe.
        var offset = 0
        let placeholders = redactions.map { item -> NSRange in
            let span = NSRange(location: item.range.location + offset, length: item.token.utf16.count)
            offset += span.length - item.range.length
            return span
        }
        var index = 0
        for match in ScannerEngine(terms: terms).scan(protected) {
            while index < placeholders.count && NSMaxRange(placeholders[index]) <= match.range.location { index += 1 }
            guard index < placeholders.count, match.range.location >= placeholders[index].location,
                  NSMaxRange(match.range) <= NSMaxRange(placeholders[index]) else { throw GuardedInboxError.unreadable }
        }
        let result = ext == "docx" ? try wordFile(protected) : Data(protected.utf8)
        guard result.count <= 16 * 1024 * 1024 else { throw GuardedInboxError.tooLarge }
        return (result, redactions.count)
    }

    // Do not copy the source ZIP. Only plain, visible paragraphs can enter the new DOCX;
    // metadata, package relationships, document properties, filenames and styles never do.
    private static func wordText(_ bytes: Data) throws -> String {
        let archive = try OfficeArchive(bytes)
        let permitted: Set<String> = [
            "[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/_rels/document.xml.rels",
            "word/styles.xml", "word/stylesWithEffects.xml", "word/fontTable.xml", "word/webSettings.xml",
            "word/settings.xml", "word/theme/theme1.xml", "word/numbering.xml", "docProps/core.xml", "docProps/app.xml"
        ]
        guard archive.entries.contains(where: { $0.name == "[Content_Types].xml" }),
              archive.entries.allSatisfy({ permitted.contains($0.name) }),
              archive.entries.reduce(0, { $0 + $1.data.count }) <= 24 * 1024 * 1024 else {
            throw GuardedInboxError.hiddenContent
        }
        var bodyText: String?
        for entry in archive.entries {
            try Task.checkCancellation()
            guard let xml = String(data: entry.data, encoding: .utf8), !xml.contains("\0"),
                  !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), !xml.contains("<!--") else {
                throw GuardedInboxError.hiddenContent
            }
            let doc = try XMLDocument(data: entry.data, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace, .nodePreservePrefixes])
            guard doc.dtd == nil, let root = doc.rootElement() else { throw GuardedInboxError.unreadable }
            if entry.name.hasSuffix(".rels") {
                for rel in root.children?.compactMap({ $0 as? XMLElement }) ?? [] {
                    guard rel.localName == "Relationship",
                          rel.attribute(forName: "TargetMode")?.stringValue?.lowercased() != "external",
                          let target = rel.attribute(forName: "Target")?.stringValue, !target.contains(":"),
                          !target.hasPrefix("//"), !target.contains(".."), !target.contains("\\"),
                          rel.attribute(forName: "Type")?.stringValue?.hasSuffix("/hyperlink") != true
                    else { throw GuardedInboxError.hiddenContent }
                }
            }
            if entry.name.hasPrefix("word/") {
                try rejectHidden(root, depth: 0)
            }
            if entry.name == "word/document.xml" {
                guard root.localName == "document",
                      let body = root.children?.compactMap({ $0 as? XMLElement }).first(where: { $0.localName == "body" }),
                      root.children?.compactMap({ $0 as? XMLElement }).count == 1
                else { throw GuardedInboxError.unreadable }
                var text = ""
                try extract(body, into: &text, depth: 0)
                bodyText = text
            }
        }
        guard let bodyText else { throw GuardedInboxError.unreadable }
        return bodyText
    }

    private static let disallowed: Set<String> = [
        "vanish", "webHidden", "specVanish", "hidden", "object", "pict", "drawing", "altChunk",
        "fldSimple", "instrText", "fldChar", "delText", "delInstrText", "ins", "del", "moveFrom", "moveTo",
        "hyperlink", "subDoc", "sdt", "headerReference", "footerReference", "footnoteReference",
        "endnoteReference", "commentReference", "AlternateContent", "textBox", "txbxContent", "oleObject"
    ]

    private static func rejectHidden(_ element: XMLElement, depth: Int) throws {
        guard depth < 128, !disallowed.contains(element.localName ?? "") else { throw GuardedInboxError.hiddenContent }
        for child in element.children ?? [] {
            if let nested = child as? XMLElement { try rejectHidden(nested, depth: depth + 1) }
        }
    }

    private static func extract(_ element: XMLElement, into text: inout String, depth: Int) throws {
        guard depth < 128 else { throw GuardedInboxError.hiddenContent }
        let name = element.localName ?? ""
        switch name {
        case "pPr", "rPr", "tblPr", "trPr", "tcPr", "tblGrid", "sectPr", "bookmarkStart", "bookmarkEnd", "proofErr":
            // Formatting structures are omitted entirely. They must not conceal text.
            guard (element.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw GuardedInboxError.hiddenContent
            }
            return
        case "t":
            guard (element.children ?? []).allSatisfy({ $0.kind == .text }) else { throw GuardedInboxError.hiddenContent }
            text.append(element.stringValue ?? "")
            return
        case "br", "cr", "tab":
            guard element.childCount == 0 else { throw GuardedInboxError.hiddenContent }
            text.append(name == "tab" ? "\t" : "\n")
            return
        case "p":
            if !text.isEmpty { text.append("\n") }
        case "body", "r", "tbl", "tr", "tc": break
        default: throw GuardedInboxError.hiddenContent
        }
        for child in element.children ?? [] {
            if let nested = child as? XMLElement { try extract(nested, into: &text, depth: depth + 1) }
            else if child.kind != .text || !(child.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw GuardedInboxError.hiddenContent
            }
        }
    }

    private static func wordFile(_ text: String) throws -> Data {
        let types = #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#
        let rels = #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#
        var document = #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>"#
        for line in text.components(separatedBy: "\n") {
            let escaped = line.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            document += #"<w:p><w:r><w:t xml:space="preserve">"# + escaped + "</w:t></w:r></w:p>"
        }
        document += "</w:body></w:document>"
        let bytes = try OfficeArchive(entries: [
            .init(name: "[Content_Types].xml", data: Data(types.utf8)),
            .init(name: "_rels/.rels", data: Data(rels.utf8)),
            .init(name: "word/document.xml", data: Data(document.utf8))
        ]).encoded()
        // Round-trip through a fresh parser before presenting this item for publication.
        guard try wordText(bytes) == text else { throw GuardedInboxError.unreadable }
        return bytes
    }
}
