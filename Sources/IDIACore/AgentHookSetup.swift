import Darwin
import Foundation

/// `status` is read-only. The app calls `prepare` only after explicit confirmation.
/// No existing settings are merged or replaced, and host trust remains unchanged.
public enum AgentHookSetup: String, CaseIterable, Identifiable, Sendable {
    case codex, cursor, claudeCode, workBuddy
    public enum Status: Equatable, Sendable { case absent, prepared, legacy, existing, unavailable }
    public var id: String { rawValue }

    /// Home-relative by default. Display an absolute CODEX_HOME verbatim when configured.
    public var relativePath: String { relativePath(environment: ProcessInfo.processInfo.environment) }

    public func status() -> Status {
        status(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
    }

    public func prepare() throws {
        try prepare(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
    }

    func relativePath(environment: [String: String]) -> String {
        switch self {
        case .codex:
            if let custom = environment["CODEX_HOME"], custom.hasPrefix("/") {
                return (custom.hasSuffix("/") ? custom : custom + "/") + "hooks.json"
            }
            return ".codex/hooks.json"
        case .cursor: return ".cursor/hooks.json"
        case .claudeCode: return ".claude/settings.json"
        case .workBuddy: return ".workbuddy/mcp.json"
        }
    }

    // Inject locations in tests so neither the process environment nor real host settings change.
    func status(home: URL, environment: [String: String]) -> Status {
        (try? inspect(home: home, environment: environment, create: false)) ?? .unavailable
    }

    func prepare(home: URL, environment: [String: String]) throws {
        guard try inspect(home: home, environment: environment, create: true) == .prepared else {
            throw CocoaError(.fileWriteFileExists)
        }
    }

    private func configuration(home: URL, legacy: Bool = false) throws -> Data {
        let hook = legacy ? ProjectHook.legacyCommand : ProjectHook.command
        let object: [String: Any]
        switch self {
        case .codex: return try ProjectHook.configuration(command: hook)
        case .cursor:
            let command: [String: Any] = ["type": "command", "command": hook + " --cursor",
                                          "timeout": 15, "failClosed": true]
            object = ["version": 1, "hooks": ["beforeSubmitPrompt": [command]]]
        case .claudeCode:
            let command: [String: Any] = ["type": "command", "command": hook + " --claude-code",
                                          "timeout": 15, "onFailure": "block"]
            let group = [["hooks": [command]]]
            object = ["hooks": ["UserPromptSubmit": group, "PreToolUse": group]]
        case .workBuddy:
            let log = home.appendingPathComponent("Library/Application Support/IDIA by IORA/gateway.jsonl", isDirectory: false)
            let server: [String: Any] = ["command": legacy ? AppInstallation.legacyGatewayPath : AppInstallation.gatewayPath,
                                         "args": ["--audit", log.path]]
            object = ["mcpServers": ["idia": server]]
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private enum Failure: Error { case unavailable, write }
    private var directoryFlags: Int32 { O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY }

    private func target(home: URL, environment: [String: String]) throws -> URL {
        guard home.isFileURL, home.path.hasPrefix("/"), home.path != "/" else { throw Failure.unavailable }
        let path = relativePath(environment: environment)
        switch self {
        case .codex:
            if let custom = environment["CODEX_HOME"] {
                guard custom.hasPrefix("/"), !custom.hasPrefix("//"), custom != "/",
                      custom.rangeOfCharacter(from: .controlCharacters) == nil,
                      !custom.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
                else { throw Failure.unavailable }
            }
        case .cursor:
            guard environment["CURSOR_CONFIG_DIR"] == nil, environment["CURSOR_HOME"] == nil else { throw Failure.unavailable }
        case .claudeCode:
            guard environment["CLAUDE_CONFIG_DIR"] == nil, environment["CLAUDE_HOME"] == nil else { throw Failure.unavailable }
        case .workBuddy:
            guard environment["WORKBUDDY_CONFIG_DIR"] == nil, environment["WORKBUDDY_HOME"] == nil else { throw Failure.unavailable }
        }
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: false) : home.appendingPathComponent(path, isDirectory: false)
        // Darwin's /var and /tmp are system aliases. Never resolve user-controlled links.
        if url.path.hasPrefix("/var/") || url.path.hasPrefix("/tmp/") {
            return URL(fileURLWithPath: "/private" + url.path, isDirectory: false)
        }
        return url
    }

    private func validateDirectory(_ fd: Int32) throws {
        var info = stat(), volume = statfs()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0,
              info.st_mode & 0o300 == 0o300, faccessat(fd, ".", W_OK | X_OK, 0) == 0,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0,
              volume.f_flags & UInt32(MNT_RDONLY) == 0 else { throw Failure.unavailable }
    }

    private func inspect(home: URL, environment: [String: String], create: Bool) throws -> Status {
        let url = try target(home: home, environment: environment)
        let folder = url.deletingLastPathComponent()
        let expected = try configuration(home: home)
        var dir = open(folder.path, directoryFlags)
        if dir < 0 {
            guard errno == ENOENT else { throw Failure.unavailable }
            let parent = open(folder.deletingLastPathComponent().path, directoryFlags)
            guard parent >= 0 else { throw Failure.unavailable }
            defer { close(parent) }
            try validateDirectory(parent)
            guard create else { return .absent }
            let name = folder.lastPathComponent
            guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else { throw Failure.write }
            dir = openat(parent, name, directoryFlags)
            guard dir >= 0 else { throw Failure.unavailable }
        }
        defer { close(dir) }
        try validateDirectory(dir)
        let name = url.lastPathComponent
        let before = try contents(dir, name, expected, legacy: configuration(home: home, legacy: true))
        guard create, before == .absent else { return before }
        if self == .workBuddy { try ensureAuditDirectory(home: folder.deletingLastPathComponent()) }
        let temp = ".idia-\(UUID().uuidString)"
        let out = openat(dir, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard out >= 0 else { throw Failure.write }
        defer {
            if sameEntry(dir, temp, out) { unlinkat(dir, temp, 0) }
            close(out)
        }
        let file = FileHandle(fileDescriptor: out, closeOnDealloc: false)
        try file.write(contentsOf: expected)
        try file.synchronize()
        let current = open(folder.path, directoryFlags)
        guard current >= 0 else { throw Failure.unavailable }
        defer { close(current) }
        try validateDirectory(current)
        guard sameEntry(current, temp, out),
              renameatx_np(dir, temp, dir, name, UInt32(RENAME_EXCL)) == 0,
              sameEntry(current, name, out) else { throw Failure.write }
        return .prepared
    }

    // A clean installation may not have saved any rules yet. The MCP helper
    // opens the log itself and must never be handed a nonexistent parent.
    private func ensureAuditDirectory(home: URL) throws {
        var fd = open(home.path, directoryFlags)
        guard fd >= 0 else { throw Failure.unavailable }
        defer { close(fd) }
        try validateDirectory(fd)
        for name in ["Library", "Application Support", "IDIA by IORA"] {
            guard mkdirat(fd, name, 0o700) == 0 || errno == EEXIST else { throw Failure.write }
            let next = openat(fd, name, directoryFlags)
            guard next >= 0 else { throw Failure.unavailable }
            close(fd)
            fd = next
            try validateDirectory(fd)
        }
    }

    private func contents(_ dir: Int32, _ name: String, _ expected: Data, legacy: Data) throws -> Status {
        var info = stat()
        guard fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return .absent }
            throw Failure.unavailable
        }
        guard safeFile(info) else { throw Failure.unavailable }
        guard info.st_size == expected.count || info.st_size == legacy.count else { return .existing }
        let fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | O_NOCTTY)
        guard fd >= 0 else { throw Failure.unavailable }
        defer { close(fd) }
        guard sameEntry(dir, name, fd) else { throw Failure.unavailable }
        let bytes = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: max(expected.count, legacy.count) + 1)
        guard sameEntry(dir, name, fd) else { throw Failure.unavailable }
        // Never silently replace a trusted command, even in a pristine legacy file.
        if bytes == legacy { return .legacy }
        return bytes == expected ? .prepared : .existing
    }

    private func safeFile(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1 && info.st_uid == getuid() && info.st_mode & 0o022 == 0
    }

    private func sameEntry(_ dir: Int32, _ name: String, _ fd: Int32) -> Bool {
        var entry = stat(), descriptor = stat()
        return fstat(fd, &descriptor) == 0 && safeFile(descriptor) &&
            fstatat(dir, name, &entry, AT_SYMLINK_NOFOLLOW) == 0 &&
            entry.st_dev == descriptor.st_dev && entry.st_ino == descriptor.st_ino
    }
}
