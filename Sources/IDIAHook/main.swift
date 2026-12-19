import Foundation
import AppKit
import IDIACore

// Synchronous command hook. Never emit an "allow" decision or pass event data to
// another process. Exit 2 blocks both events under the Codex command contract.
private enum HookError: Error { case invalid, unsafe, tooLarge }
private typealias Object = [String: Any]

private enum Event: String {
    case prompt = "UserPromptSubmit"
    case tool = "PreToolUse"
    var auditLabel: String { self == .prompt ? "Codex · Prompt" : "Codex · Tool" }
}

private func validateStore() throws {
    var info = stat()
    if lstat(RuleStore.folder.path, &info) != 0 {
        guard errno == ENOENT else { throw HookError.unsafe }
        return
    }
    guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else {
        throw HookError.unsafe
    }
    let groups = RuleStore.folder.appendingPathComponent("groups.json")
    if lstat(groups.path, &info) != 0 {
        guard errno == ENOENT else { throw HookError.unsafe }
        return
    }
    guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_nlink == 1,
          info.st_mode & 0o022 == 0, info.st_size <= 4 * 1024 * 1024 else { throw HookError.unsafe }
}

private struct Inspection {
    private let scanner: ScannerEngine
    private var remainingNodes = 20_000
    private var remainingBytes = 8 * 1024 * 1024

    init(terms: [String]) { scanner = ScannerEngine(terms: terms) }

    // A bare JSON value in a credential field may have no recognizable prefix.
    // Match the field itself, including dotted names and HTTP header spellings.
    private static let secretFields: Set<String> = [
        "password", "passwd", "pwd", "passphrase", "secret", "apikey", "accesskey", "token",
        "authtoken", "accesstoken", "refreshtoken", "clientsecret", "privatekey", "authorization",
        "cookie", "setcookie", "xapikey", "apitoken", "xauthtoken", "proxyauthorization",
        "secretaccesskey", "bearer", "密码", "密碼", "口令", "密钥", "金鑰"
    ]

    private func credentialKey(_ key: String) -> Bool {
        let part = key.split(whereSeparator: { "./[]:".contains($0) }).last ?? Substring(key)
        return Self.secretFields.contains(part.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private mutating func inspectText(_ value: String, depth: Int) throws -> Int {
        remainingBytes -= value.utf8.count
        guard depth <= 32, remainingBytes >= 0, !value.contains("\0") else { throw HookError.tooLarge }
        // A path or query parameter can contain a percent-encoded address.
        var decoded = value
        var hits = scanner.scan(value).count
        for _ in 0..<3 {
            guard decoded.contains("%"), let next = decoded.removingPercentEncoding, next != decoded else { break }
            decoded = next
            hits = max(hits, scanner.scan(decoded).count)
        }
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
           let nested = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) {
            hits = max(hits, try inspect(nested, depth: depth + 1))
        }
        return hits
    }

    private func scalar(_ value: Any) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.stringValue
        }
        return nil
    }

    mutating func inspect(_ value: Any, depth: Int = 0) throws -> Int {
        remainingNodes -= 1
        guard depth <= 32, remainingNodes >= 0 else { throw HookError.tooLarge }
        if let text = scalar(value) { return try inspectText(text, depth: depth) }
        if let object = value as? Object {
            var hits = 0
            for (key, item) in object {
                hits += try inspectText(key, depth: depth)
                let nested = try inspect(item, depth: depth + 1)
                let credential = credentialKey(key) && !(item is NSNull) && (item as? String) != ""
                hits += max(nested, credential ? 1 : 0)
            }
            return hits
        }
        if let array = value as? [Any] {
            var hits = 0
            var adjacent = [String]()
            for item in array {
                hits += try inspect(item, depth: depth + 1)
                if let part = scalar(item) ?? ((item as? Object)?["text"] as? String) { adjacent.append(part) }
            }
            // Check adjacent text fragments and argv-style credential pairs
            // without replacing or reconstructing an executable command.
            if adjacent.count > 1 {
                for i in 1..<adjacent.count where adjacent[i - 1].hasPrefix("-") && credentialKey(adjacent[i - 1]) {
                    if !adjacent[i].isEmpty { return max(hits, 1) }
                }
                if hits == 0 { hits = try inspectText(adjacent.joined(), depth: depth + 1) }
            }
            return hits
        }
        if value is NSNull || value is NSNumber { return 0 }
        throw HookError.invalid
    }
}

private func audit(_ event: Event, count: Int) throws {
    try FileManager.default.createDirectory(at: RuleStore.folder, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    let directory = open(RuleStore.folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard directory >= 0 else { throw HookError.unsafe }
    defer { close(directory) }
    var info = stat()
    guard fstat(directory, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else {
        throw HookError.unsafe
    }
    let fd = openat(directory, "gateway.jsonl", O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard fd >= 0 else { throw HookError.unsafe }
    defer { close(fd) }
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
          info.st_nlink == 1, info.st_mode & 0o077 == 0 else { throw HookError.unsafe }
    let record: Object = [
        "timestamp": ISO8601DateFormatter().string(from: Date()), "method": "Codex",
        "tool": event.auditLabel, "direction": "request", "decision": "deny", "count": count
    ]
    var line = try JSONSerialization.data(withJSONObject: record)
    line.append(10)
    guard line.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == line.count else {
        throw HookError.unsafe
    }
}

private func showGuard() {
    let app = URL(fileURLWithPath: "/Applications/IDIA by IORA.app", isDirectory: true)
    guard let link = URL(string: "idia-iora://agent-guard"),
          Bundle(url: app)?.bundleIdentifier == "cc.idia.iora.mac" else { return }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    config.addsToRecentItems = false
    NSWorkspace.shared.open([link], withApplicationAt: app, configuration: config, completionHandler: nil)
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("cc.idia.iora.agentGuardHit"), object: nil, userInfo: nil, deliverImmediately: true)
}

private func process() throws -> Bool {
    let limit = 4 * 1024 * 1024
    var input = Data()
    while let part = try FileHandle.standardInput.read(upToCount: min(65_536, limit + 1 - input.count)), !part.isEmpty {
        input.append(part)
        guard input.count <= limit else { throw HookError.tooLarge }
    }
    guard let payload = try JSONSerialization.jsonObject(with: input) as? Object,
          let name = payload["hook_event_name"] as? String, !name.isEmpty else { throw HookError.invalid }
    guard let event = Event(rawValue: name) else { return false }
    let value: Any
    switch event {
    case .prompt:
        guard let prompt = payload["prompt"] as? String else { throw HookError.invalid }
        value = prompt
    case .tool:
        guard let arguments = payload["tool_input"] else { throw HookError.invalid }
        value = arguments
    }
    try validateStore()
    let settings = try GuardSettings.load()
    var inspection = Inspection(terms: try RuleStore.enabledTerms())
    let count = try inspection.inspect(value)
    guard count > 0 else { return false }
    // All three UI policies block a Codex match. An "allow" rewrite would
    // authorize the action. The gateway's redaction and approval are separate.
    defer { if settings.showOnMatch { showGuard() } }
    try audit(event, count: count)
    return true
}

private func block(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

// Codex reports an external timeout as an execution error, not a policy
// denial. Finish with exit 2 before the project's 15-second deadline.
DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 10) {
    block("IDIA could not complete the local privacy check. The request was blocked.")
}

do {
    if try process() { block("IDIA blocked sensitive input. Review and redact it locally before retrying.") }
    FileHandle.standardOutput.write(Data("{}\n".utf8))
} catch {
    block("IDIA could not complete the local privacy check. The request was blocked.")
}
