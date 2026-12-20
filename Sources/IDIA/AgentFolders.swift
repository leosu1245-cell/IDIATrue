import SwiftUI
import IDIACore
import IDIAFiles
import Darwin

/// No arbitrary folder is scanned. The user creates two fresh, independent
/// directories and explicitly turns on monitoring. The output is never watched.
@MainActor final class AgentFolders: ObservableObject {
    struct Review: Identifiable {
        let id: String
        let url: URL
        let count: Int
    }
    @Published private(set) var enabled = false
    @Published private(set) var key: String?
    @Published private(set) var pending: [Review] = []
    @Published private(set) var status = ""
    @Published private(set) var error = ""
    @Published private(set) var busy = false
    @Published var attention = 0
    private var loop: Task<Void, Never>?
    private var seen: [URL: String] = [:]
    private var recent: [URL: String] = [:]
    private var revision = 0
    private var ledger: URL { RuleStore.folder.appendingPathComponent("Seen-" + (key ?? ""), isDirectory: true) }
    private var identity: String? { defaults.string(forKey: "guardFolderIdentity") }

    private func checkFolders() throws {
        guard let identity, try GuardedInbox.identity(inbox, output: output) == identity else { throw GuardedInboxError.changed }
    }

    var inbox: URL { RuleStore.folder.appendingPathComponent("Inbox-" + (key ?? ""), isDirectory: true) }
    // Existing output folders are tied to the stored directory identity and client permissions.
    private let sharedFolderPrefix: String
    var output: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(sharedFolderPrefix + String((key ?? "").prefix(6)), isDirectory: true) }
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let text = defaults.string(forKey: "guardFolderKey"), UUID(uuidString: text) != nil {
            sharedFolderPrefix = defaults.integer(forKey: "guardFolderLayout") == 0 ? "IDIA Shared " : "IORA Shared "
            key = text
            if defaults.bool(forKey: "guardWatching") { start() }
        } else {
            sharedFolderPrefix = "IORA Shared "
        }
    }

    func enable() {
        do {
            if key == nil {
                key = UUID().uuidString
                try FileManager.default.createDirectory(at: RuleStore.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                guard mkdir(inbox.path, 0o700) == 0 else { throw GuardedInboxError.invalidFolders }
                guard mkdir(output.path, 0o700) == 0 else {
                    rmdir(inbox.path)
                    throw GuardedInboxError.invalidFolders
                }
                guard mkdir(ledger.path, 0o700) == 0 else { throw GuardedInboxError.invalidFolders }
                defaults.set(try GuardedInbox.identity(inbox, output: output), forKey: "guardFolderIdentity")
                defaults.set(1, forKey: "guardFolderLayout")
                defaults.set(key, forKey: "guardFolderKey")
            }
            try checkFolders()
            _ = try GuardedInbox.enumerate(inbox, output: output)
            start()
        } catch {
            if defaults.string(forKey: "guardFolderKey") == nil { key = nil }
            self.error = L("无法打开专用文件夹，请检查目录与权限。","Could not open the dedicated folders. Check their location and permissions.")
        }
    }

    func pause() {
        loop?.cancel()
        loop = nil
        enabled = false
        defaults.set(false, forKey: "guardWatching")
        revision += 1
        pending = []
        seen.removeAll()
        recent.removeAll()
        status = ""
    }

    private func start() {
        guard !enabled else { return }
        enabled = true
        error = ""
        defaults.set(true, forKey: "guardWatching")
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static func stamp(_ file: URL) -> String? {
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return "\(info.st_ino)-\(info.st_size)-\(info.st_ctimespec.tv_sec)-\(info.st_ctimespec.tv_nsec)"
    }

    private func poll() async {
        guard enabled, !busy else { return }
        busy = true
        defer { busy = false }
        let version = revision
        do {
            try checkFolders()
            let files = try GuardedInbox.enumerate(inbox, output: output)
            let present = Set(files)
            seen = seen.filter { present.contains($0.key) }
            recent = recent.filter { present.contains($0.key) }
            pending.removeAll { !present.contains($0.url) }
            let terms = try RuleStore.enabledTerms()
            let policy = try GuardSettings.load()
            for file in files {
                guard enabled, version == revision, !Task.isCancelled else { return }
                guard let stamp = Self.stamp(file), seen[file] != stamp else { continue }
                pending.removeAll { $0.url == file }
                // Wait for two identical snapshots so in-progress copies stay private.
                if recent[file] != stamp { recent[file] = stamp; continue }
                let destination = output
                do {
                    let item = try await Task.detached(priority: .utility) {
                        try GuardedInbox.prepare(file, output: destination, terms: terms)
                    }.value
                    guard enabled, version == revision, !Task.isCancelled, Self.stamp(file) == stamp,
                          try RuleStore.enabledTerms() == terms, try GuardSettings.load() == policy else { return }
                    try checkFolders()
                    guard item.folderIdentity == identity else { throw GuardedInboxError.changed }
                    if try item.claimOnce(in: ledger), !item.isPublished {
                        self.error = ""
                        if item.count > 0 && policy.action == .ask {
                            pending.append(Review(id: item.id, url: file, count: item.count))
                            record("ask", item.count)
                        } else if item.count > 0 && policy.action == .block {
                            record("deny", item.count)
                        } else {
                            _ = try item.publish()
                            record(item.count > 0 ? "sanitize" : "allow", item.count)
                        }
                        if item.count > 0 && (policy.showOnMatch || policy.action == .ask) { attention += 1 }
                    }
                    seen[file] = stamp
                } catch {
                    guard version == revision, !Task.isCancelled else { return }
                    // A changed file will be reconsidered on its next stable snapshot.
                    seen[file] = stamp
                    record("error", 0)
                    self.error = (error as? GuardedInboxError)?.localizedDescription ?? L("检查失败，未交付。","Check failed. No copy was shared.")
                }
            }
        } catch {
            self.error = L("无法读取文件夹或规则。自动交付已暂停。","Folders or rules are unavailable. Delivery is paused.")
            pause()
        }
    }

    func decide(_ review: Review, release: Bool) async {
        guard !busy, enabled, pending.contains(where: { $0.id == review.id }) else { return }
        busy = true
        defer { busy = false; pending.removeAll { $0.id == review.id } }
        guard release else { record("deny", review.count); return }
        let version = revision
        do {
            let policy = try GuardSettings.load(), terms = try RuleStore.enabledTerms(), destination = output
            let item = try await Task.detached(priority: .userInitiated) {
                try GuardedInbox.prepare(review.url, output: destination, terms: terms)
            }.value
            try checkFolders()
            guard version == revision, enabled, item.id == review.id, item.folderIdentity == identity, policy.action == .ask,
                  try GuardSettings.load() == policy, try RuleStore.enabledTerms() == terms else { throw GuardedInboxError.changed }
            _ = try item.publish()
            record("sanitize", item.count)
        } catch {
            record("deny", review.count)
            self.error = L("文件或规则已变更，或无法安全写入。请重新投递。","The file or rules changed, or writing failed. Submit the file again.")
        }
    }

    private func record(_ decision: String, _ count: Int) {
        switch decision {
        case "ask": status = L("等待确认","Awaiting review")
        case "deny": status = L("已拦截，未交付文件","Blocked. No copy shared.")
        case "error": status = L("文件未交付","File withheld")
        default: status = L("已生成副本，脱敏 \(count) 处","Copy created · \(count) redactions")
        }
        let event: [String: Any] = ["timestamp": ISO8601DateFormatter().string(from: Date()), "tool": "IDIA Inbox",
            "direction": "response", "method": "inbox", "decision": decision, "count": count]
        let url = RuleStore.folder.appendingPathComponent("gateway.jsonl")
        let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC, 0o600)
        defer { if fd >= 0 { close(fd) } }
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0, var data = try? JSONSerialization.data(withJSONObject: event) else {
            error = L("本次操作未能记入本地日志。","This action could not be logged locally.")
            return
        }
        data.append(10)
        if data.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, data.count) }) != data.count {
            error = L("本次操作未能记入本地日志。","This action could not be logged locally.")
        }
    }
}
