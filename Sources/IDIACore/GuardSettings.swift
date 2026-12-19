import Darwin
import Foundation

/// Shared policy for the desktop editor, MCP gateway and local Agent hooks.
/// A missing file preserves legacy behavior. An unreadable or malformed file
/// must never be interpreted as permission to use a more permissive default.
public struct GuardSettings: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case redact, ask, block }
    public let action: Action
    public let showOnMatch: Bool

    public init(action: Action, showOnMatch: Bool) {
        self.action = action
        self.showOnMatch = showOnMatch
    }

    private static let filename = "agent-guard.json"

    public static func load() throws -> GuardSettings {
        let url = RuleStore.folder.appendingPathComponent(filename)
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        if fd < 0 && errno == ENOENT { return GuardSettings(action: .redact, showOnMatch: false) }
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_nlink == 1, info.st_mode & 0o022 == 0, info.st_size > 0, info.st_size <= 4096,
              let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: 4097),
              data.count == info.st_size,
              // This closed schema has two keys and no separators in its values.
              // Reject duplicates instead of letting different decoders disagree.
              data.filter({ $0 == 58 }).count == 2,
              let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(fields.keys) == ["action", "showOnMatch"] else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(GuardSettings.self, from: data)
    }

    public func save() throws {
        let folder = RuleStore.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(directory) }
        var previous = stat()
        if fstatat(directory, Self.filename, &previous, AT_SYMLINK_NOFOLLOW) == 0 {
            guard previous.st_mode & S_IFMT == S_IFREG, previous.st_uid == getuid(),
                  previous.st_nlink == 1 else { throw CocoaError(.fileWriteNoPermission) }
        } else if errno != ENOENT { throw CocoaError(.fileWriteUnknown) }

        // Set owner-only permissions before writing, even for an existing policy.
        // A reader sees either the previous version or the entire new version.
        let temporary = ".guard-\(UUID().uuidString).tmp"
        let fd = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd); unlinkat(directory, temporary, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try file.write(contentsOf: JSONEncoder().encode(self))
        try file.synchronize()
        guard renameat(directory, temporary, directory, Self.filename) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
