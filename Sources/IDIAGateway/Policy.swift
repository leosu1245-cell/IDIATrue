import Foundation
import AppKit
import IDIACore

typealias Object = [String: Any]

enum GateError: Error {
    case config, denied, invalid, transport, audit, unsupported
}

let usage = """
IDIA by IORA · MCP stdio privacy gateway
  idia-mcp [--root /absolute/folder] [--policy /absolute/policy.json] [--audit /absolute/events.jsonl]
  idia-mcp [--allow name,...] [--ask name,...] [--deny name,...]
           [--resource-prefix docs://public/] [--pass-env NAME,...]
           [--policy /absolute/policy.json] [--audit /absolute/events.jsonl] -- /absolute/server [args...]
Without a server, idia_redact is enabled. --root additionally enables read-only idia_read_file.
External tools are denied by default. Allow and ask both sanitize inputs and outputs.
Only launch trusted servers. --root does not apply to external processes.
"""

struct Policy {
    var allow = Set<String>()
    var ask = Set<String>()
    var deny = Set<String>()
    var terms = [String]()
    var prefixes = [String]()
    var passEnv = Set<String>()
    var root: String?
    var audit: String?
    var server = [String]()

    init(_ args: [String]) throws {
        var i = 0
        var loaded = false
        while i < args.count {
            let key = args[i]
            i += 1
            guard i < args.count else { throw GateError.config }
            if key == "--" {
                server = Array(args[i...])
                break
            }
            let value = args[i]
            i += 1
            guard !value.isEmpty, !value.hasPrefix("--") else { throw GateError.config }
            let list = value.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            switch key {
            case "--allow": allow.formUnion(list)
            case "--ask": ask.formUnion(list)
            case "--deny": deny.formUnion(list)
            case "--pass-env": passEnv.formUnion(list)
            case "--resource-prefix": prefixes.append(value)
            case "--root" where root == nil && value.hasPrefix("/"): root = value
            case "--audit" where audit == nil && value.hasPrefix("/"): audit = value
            case "--policy" where !loaded && value.hasPrefix("/"):
                loaded = true
                let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: value))
                defer { try? file.close() }
                guard let data = try file.read(upToCount: 262_145), data.count <= 262_144 else { throw GateError.config }
                let fields = try JSONDecoder().decode([String: [String]].self, from: data)
                guard Set(fields.keys).isSubset(of: ["allow", "ask", "deny", "resourcePrefixes", "terms"]) else {
                    throw GateError.config
                }
                allow.formUnion(fields["allow"] ?? [])
                ask.formUnion(fields["ask"] ?? [])
                deny.formUnion(fields["deny"] ?? [])
                terms = fields["terms"] ?? []
                prefixes += fields["resourcePrefixes"] ?? []
            default: throw GateError.config
            }
        }
        guard allow.union(ask).union(deny).allSatisfy({ $0.range(of: #"\A[A-Za-z0-9_.-]{1,128}\z"#, options: .regularExpression) != nil }),
              passEnv.allSatisfy({ $0.range(of: #"\A[A-Za-z_][A-Za-z0-9_]*\z"#, options: .regularExpression) != nil }),
              prefixes.allSatisfy({ $0.hasSuffix("/") && Self.safeURI($0) }),
              terms.count <= 1024, terms.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 1024 }) else {
            throw GateError.config
        }
        if let command = server.first {
            guard root == nil, command.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: command) else { throw GateError.config }
        } else {
            guard passEnv.isEmpty, prefixes.isEmpty else { throw GateError.config }
            if allow.isEmpty && ask.isEmpty {
                allow.insert("idia_redact")
                if root != nil { allow.insert("idia_read_file") }
            }
        }
    }

    func permits(_ name: String) -> Bool {
        !deny.contains(name) && (allow.contains(name) || ask.contains(name))
    }

    // Reject encoded characters and ambiguous URI normalizations instead of rewriting targets.
    static func safeURI(_ uri: String) -> Bool {
        guard uri.utf8.count <= 4096,
              uri.range(of: #"\A[a-zA-Z][a-zA-Z0-9+.\-]*://[a-zA-Z0-9.\-_:]*/[a-zA-Z0-9.\-_/~]*\z"#, options: .regularExpression) != nil,
              !uri.components(separatedBy: "/").contains(where: { $0 == "." || $0 == ".." }) else { return false }
        return true
    }

    func permitsURI(_ uri: String, scanner: ScannerEngine) -> Bool {
        Self.safeURI(uri) && prefixes.contains(where: { uri.hasPrefix($0) }) && scanner.scan(uri).isEmpty
    }

    func confirm(_ name: String, sanitized: Object, count: Int, response: Bool) -> Bool {
        // A closed or cancelled call, locked session or background agent without
        // a graphical console must never turn into implicit consent.
        func canPresent() -> Bool {
            var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            guard poll(&input, 1, 0) == 0, Thread.isMainThread,
                  let session = CGSessionCopyCurrentDictionary() as? [String: Any],
                  session[kCGSessionOnConsoleKey as String] as? Bool == true,
                  session[kCGSessionLoginDoneKey as String] as? Bool == true,
                  session["CGSSessionScreenIsLocked"] as? Bool != true else { return false }
            return true
        }
        guard canPresent() else { return false }
        guard let data = try? JSONSerialization.data(withJSONObject: sanitized, options: [.sortedKeys, .withoutEscapingSlashes]),
              let preview = String(data: data, encoding: .utf8), response || preview.count <= 1200 else { return false }
        // The user sees only the exact sanitized arguments and a locally configured endpoint.
        guard preview.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .format }) else { return false }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = response ? "IDIA · 允许将脱敏结果返回给 Agent？" : "IDIA · 确认本次工具调用？"
        let destination = server.first ?? (name == "idia_read_file" ? root : nil) ?? "IDIA 本地工具"
        let source = response ? "结果来源" : "调用目标"
        let detail = response ? "只会交付脱敏后的结果。" : "请核对参数，执行后可能无法撤销。"
        let shown = preview.count > 1200 ? String(preview.prefix(1000)) + "\n…（仅显示部分脱敏结果）" : preview
        alert.informativeText = "\(source)  \(destination)\n工具  \(name)\n已脱敏 \(count) 处。\(detail)30 秒未确认将拒绝。\n\n\(shown)"
        alert.addButton(withTitle: "拒绝")
        alert.addButton(withTitle: "仅允许本次")
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            // A disconnect or cancellation while waiting must never become approval.
            if ProcessInfo.processInfo.systemUptime >= deadline || poll(&input, 1, 0) != 0 {
                NSApplication.shared.abortModal()
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        return alert.runModal() == .alertSecondButtonReturn && ProcessInfo.processInfo.systemUptime < deadline && canPresent()
    }
}

final class Audit {
    private let fd: Int32
    private let formatter = ISO8601DateFormatter()

    init(_ path: String?) throws {
        guard let path else { fd = -1; return }
        fd = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_mode & 0o077 == 0 else {
            if fd >= 0 { close(fd) }
            throw GateError.audit
        }
    }

    deinit { if fd >= 0 { close(fd) } }

    func record(_ method: String, _ tool: String, _ decision: String, _ count: Int = 0, response: Bool = false) throws {
        guard fd >= 0 else { return }
        let safeMethods = ["tools/call", "tools/list", "resources/read", "resources/list", "initialize", "server/discover", "ping"]
        let event: Object = [
            "timestamp": formatter.string(from: Date()), "method": safeMethods.contains(method) ? method : "other",
            "tool": tool, "decision": decision, "count": count, "direction": response ? "response" : "request"
        ]
        var data = try JSONSerialization.data(withJSONObject: event, options: [.withoutEscapingSlashes])
        data.append(10)
        let written = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard written == data.count else { throw GateError.audit }
    }
}

final class LocalFolder {
    private let fd: Int32
    private let device: dev_t
    private let limit = 1_048_576

    init(_ path: String) throws {
        // Foundation may display /private/var as /var, which is itself a symlink.
        // Keep the physical path until the trusted directory descriptor is pinned.
        guard let reference = realpath(path, nil) else { throw GateError.config }
        defer { free(reference) }
        guard String(cString: reference) != "/" else { throw GateError.config }
        fd = open(reference, O_DIRECTORY | O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0 else {
            if fd >= 0 { close(fd) }
            throw GateError.config
        }
        device = info.st_dev
    }

    deinit { close(fd) }

    func read(_ path: String) throws -> String {
        let components = path.components(separatedBy: "/")
        guard !path.isEmpty, path.utf8.count <= 4096, components.count <= 64,
              !path.contains("\\"), !path.contains("\0"),
              !components.contains(where: { $0.isEmpty || $0.hasPrefix(".") }) else { throw GateError.denied }
        // One descriptor-relative lookup. No symlink may appear in any path component.
        let file = openat(fd, path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK | O_NOCTTY)
        guard file >= 0 else { throw GateError.denied }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_dev == device,
              info.st_nlink == 1, info.st_size <= limit else { throw GateError.denied }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        var bytes = Data()
        while let part = try handle.read(upToCount: min(65_536, limit + 1 - bytes.count)), !part.isEmpty {
            bytes.append(part)
            guard bytes.count <= limit else { throw GateError.denied }
        }
        guard !bytes.contains(0), let content = String(data: bytes, encoding: .utf8) else { throw GateError.denied }
        return content
    }
}
