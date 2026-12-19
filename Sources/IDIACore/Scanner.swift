import Foundation

public struct Finding: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let kind: String
    public let value: String
    public let range: NSRange
    public let token: String
    public init(id: UUID = UUID(), kind: String, value: String, range: NSRange, token: String) {
        self.id = id
        self.kind = kind
        self.value = value
        self.range = range
        self.token = token
    }
}

public struct ScannerEngine: Sendable {
    private let terms: [String]
    public init(terms: [String] = []) {
        self.terms = Array(Set(terms.filter { !$0.isEmpty })).sorted { $0.count > $1.count }
    }

    private static let rules: [(String, NSRegularExpression)] = [
        ("secret", #"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----[\s\S]*?(?:-----END (?:[A-Z0-9 ]+ )?PRIVATE KEY-----|\z)"#),
        ("secret", #"(?:\b(?:password|passwd|pwd|api[ _-]?key|client[ _-]?secret|access[ _-]?token|secret|auth[ _-]?token|token|authorization)|密码|密碼|口令|密钥|金鑰)["']?\h{0,12}[:=：]\h{0,12}(?:bearer\h+)?("[^"\r\n]+"|'[^'\r\n]+'|[^\s,;，；}\]]+)"#),
        ("secret", #"\bbearer\h+([a-z0-9._~+/=-]{6,})"#),
        ("secret", #"(?<![a-z0-9])(?:sk-(?:proj-|ant-)?[a-z0-9_-]{10,}|gh[pousr]_[a-z0-9_]{12,}|github_pat_[a-z0-9_]{12,}|AKIA[A-Z0-9]{16}|AIza[A-Za-z0-9_-]{35}|xox[baprs]-[a-z0-9-]{10,}|eyJ[a-z0-9_-]{6,}\.[a-z0-9_-]{6,}\.[a-z0-9_-]{6,})"#),
        ("email", #"(?<![A-Z0-9._%+'-])[A-Z0-9._%+'-]{1,128}@(?:[A-Z0-9-]{1,63}\.)+[A-Z]{2,63}(?![A-Z0-9-])"#),
        ("id", #"(?<!\d)[1-9]\d{5}(?:18|19|20)\d\d(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[0-9X](?!\d)"#),
        ("ssn", #"(?<!\d)(?!000|666|9\d\d)\d{3}-(?!00)\d\d-(?!0000)\d{4}(?!\d)"#),
        ("card", #"(?<!\d)(?:[0-9][ -]?){12,18}[0-9](?!\d)"#),
        ("ip", #"(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?!\d|\.\d)"#),
        ("phone", #"(?<!\d)(?:(?:\+?86[- ]?)?1[3-9]\d[- ]?\d{4}[- ]?\d{4}|(?:\+?1[-. ]?)?(?:\([2-9]\d\d\)|[2-9]\d\d)[-. ]?\d{3}[-. ]?\d{4}|0\d{2,3}[- ]\d{7,8}|\+[2-9]\d{0,2}(?:[ -]?\d){7,12})(?!\d)"#)
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }

    private static func validCard(_ value: String) -> Bool {
        let digits = value.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }
        return digits.reversed().enumerated().reduce(0) { total, pair in
            let digit = pair.element * (pair.offset % 2 == 1 ? 2 : 1)
            return total + (digit > 9 ? digit - 9 : digit)
        } % 10 == 0
    }

    public func scan(_ text: String) -> [Finding] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var candidates = [(NSRange, String)]()
        for (kind, rule) in Self.rules {
            rule.enumerateMatches(in: text, range: all) { match, _, _ in
                guard let match else { return }
                let range = match.range(at: match.numberOfRanges - 1)
                if kind == "card" && !Self.validCard(ns.substring(with: range)) { return }
                candidates.append((range, kind))
            }
        }
        for term in terms {
            var start = 0
            while start < all.length {
                let hit = ns.range(of: term, options: [.caseInsensitive, .literal], range: NSRange(location: start, length: all.length - start))
                guard hit.location != NSNotFound && hit.length > 0 else { break }
                candidates.append((hit, "custom"))
                start = NSMaxRange(hit)
            }
        }
        // Merge intersections so a short custom term cannot expose the tail of a credential.
        candidates.sort { a,b in a.0.location == b.0.location ? a.0.length > b.0.length : a.0.location < b.0.location }
        var spans = [(NSRange, String)]()
        for candidate in candidates {
            if let last = spans.last, NSMaxRange(last.0) > candidate.0.location {
                spans[spans.count-1] = (NSUnionRange(last.0, candidate.0), last.1)
            } else { spans.append(candidate) }
        }
        var tokens: [String:String] = [:]
        return spans.map { range, kind in
            let original = ns.substring(with: range)
            var suffix: String
            repeat { suffix = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)) }
            while suffix.range(of: #"[0-9]{10}"#, options: .regularExpression) != nil
            let token = tokens[original] ?? "[\(kind.uppercased())_\(suffix)]"
            tokens[original] = token
            return Finding(kind: kind, value: original, range: range, token: token)
        }
    }
}

public func redact(_ text: String, findings: [Finding]) -> String {
    let ns = text as NSString
    var result = ""
    var offset = 0
    for f in findings.sorted(by: { $0.range.location < $1.range.location }) {
        guard f.range.location >= offset, f.range.location <= ns.length, f.range.length <= ns.length - f.range.location,
              ns.substring(with: f.range) == f.value else { return "[IDIA_BLOCKED]" }
        result += ns.substring(with: NSRange(location: offset, length: f.range.location - offset)) + f.token
        offset = NSMaxRange(f.range)
    }
    return result + ns.substring(from: offset)
}

public struct TagGroup: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var terms: [String]
    public var enabled: Bool
    public init(name: String, terms: [String], enabled: Bool = true) {
        self.name = name
        self.terms = terms
        self.enabled = enabled
    }
}

public enum RuleStore {
    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("IDIA by IORA", isDirectory: true)
    }
    static var file: URL { folder.appendingPathComponent("groups.json") }
    public static func load() throws -> [TagGroup] {
        do { return try JSONDecoder().decode([TagGroup].self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }
    public static func save(_ groups: [TagGroup]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(groups).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    public static func enabledTerms() throws -> [String] { try load().filter(\.enabled).flatMap(\.terms) }
}
