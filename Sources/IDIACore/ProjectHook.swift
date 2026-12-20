import Foundation
import Darwin

/// Only fixed installation paths may be written to agent configuration files.
/// Older clients can still point at an IDIA bundle installed alongside IORA.
public enum AppInstallation {
    public static let current = URL(fileURLWithPath: "/Applications/IORA.app", isDirectory: true)
    public static let legacy = URL(fileURLWithPath: "/Applications/IDIA by IORA.app", isDirectory: true)
    public static let hookPath = current.appendingPathComponent("Contents/MacOS/idia-hook").path
    public static let legacyHookPath = legacy.appendingPathComponent("Contents/MacOS/idia-hook").path
    public static let gatewayPath = current.appendingPathComponent("Contents/MacOS/idia-mcp").path
    public static let legacyGatewayPath = legacy.appendingPathComponent("Contents/MacOS/idia-mcp").path

    public static var installed: URL? {
        [current, legacy].first { Bundle(url: $0)?.bundleIdentifier == "cc.idia.iora.mac" }
    }
}

/// A project-only, synchronous Codex hook. Trust is always left to the client.
/// Existing configuration is never parsed, merged into or replaced.
public enum ProjectHook {
    public enum Failure: Error { case folder, globalScope, existing, write }
    public static let command = "'\(AppInstallation.hookPath)'"
    static let legacyCommand = "'\(AppInstallation.legacyHookPath)'"
    public static func configuration() throws -> Data {
        try configuration(command: command)
    }

    static func configuration(command: String) throws -> Data {
        let commandHook: [String: Any] = ["type": "command", "command": command, "timeout": 15]
        let group = [["hooks": [commandHook]]]
        return try JSONSerialization.data(withJSONObject: [
            "hooks": ["UserPromptSubmit": group, "PreToolUse": group]
        ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    public static func install(in project: URL) throws {
        try install(in: project, home: FileManager.default.homeDirectoryForCurrentUser,
                    environment: ProcessInfo.processInfo.environment)
    }

    // Keep tests independent of the user's actual home and Codex configuration.
    static func install(in project: URL, home: URL, environment: [String: String]) throws {
        guard project.isFileURL, project.path != "/", !project.pathComponents.contains(".."),
              !project.pathComponents.contains(".") else { throw Failure.folder }
        var homes = [home]
        if let path = environment["HOME"], path.hasPrefix("/") {
            homes.append(URL(fileURLWithPath: path, isDirectory: true))
        }
        var global = homes + homes.map { $0.appendingPathComponent(".codex", isDirectory: true) }
        if let custom = environment["CODEX_HOME"], !custom.isEmpty {
            if custom == "~" || custom.hasPrefix("~/") {
                global += homes.map { $0.appendingPathComponent(String(custom.dropFirst(2)), isDirectory: true) }
            } else {
                global.append(URL(fileURLWithPath: custom, isDirectory: true))
            }
        }
        let path = project.path
        let native = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let root = open(native, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard root >= 0 else { throw Failure.folder }
        defer { close(root) }
        // Also check the parent of a not-yet-created global .codex before mkdirat.
        let parents = global.filter { $0.lastPathComponent.lowercased() == ".codex" }
            .map { $0.deletingLastPathComponent() }
        try rejectGlobal(root, protected: global + parents)
        guard mkdirat(root, ".codex", 0o700) == 0 || errno == EEXIST else { throw Failure.folder }
        let dir = openat(root, ".codex", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard dir >= 0 else { throw Failure.folder }
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else { throw Failure.folder }
        try rejectGlobal(dir, protected: global)
        let temp = ".idia-\(UUID().uuidString)"
        let fd = openat(dir, temp, O_WRONLY | O_EXCL | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.write }
        defer { close(fd); unlinkat(dir, temp, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try file.write(contentsOf: configuration())
        try file.synchronize()
        guard renameatx_np(dir, temp, dir, "hooks.json", UInt32(RENAME_EXCL)) == 0 else {
            throw errno == EEXIST ? Failure.existing : Failure.write
        }
    }

    private static func rejectGlobal(_ fd: Int32, protected: [URL]) throws {
        var selected = stat()
        guard fstat(fd, &selected) == 0 else { throw Failure.folder }
        for url in protected {
            var candidate = stat()
            // Follow aliases only to compare identities. All writes use the no-follow descriptors.
            guard fstatat(AT_FDCWD, url.path, &candidate, 0) == 0 else {
                if errno == ENOENT || errno == ENOTDIR { continue }
                throw Failure.folder
            }
            if selected.st_dev == candidate.st_dev, selected.st_ino == candidate.st_ino {
                throw Failure.globalScope
            }
        }
    }
}
