import AppKit
import Security
import IDIACore

/// Discovery does not start a client, run its CLI or read any chat data.
struct AgentDiscovery: Sendable, Equatable {
    var installed = [DesktopAgent: URL]()
    var clients = [AgentHookSetup]()

    private static func requirement(_ agent: DesktopAgent) -> SecRequirement? {
        var result: SecRequirement?
        let expression = "anchor apple generic and identifier \"\(agent.rawValue)\" and certificate leaf[subject.OU] = \"\(agent.team)\""
        guard SecRequirementCreateWithString(expression as CFString, [], &result) == errSecSuccess else { return nil }
        return result
    }

    private static func signed(_ url: URL, as agent: DesktopAgent) -> Bool {
        var code: SecStaticCode?
        guard let requirement = requirement(agent),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        // Inventory checks the signed identity only. Recheck the actual guest
        // process below before accessing any Accessibility value.
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), requirement) == errSecSuccess
    }

    static func verified(pid: pid_t, as agent: DesktopAgent) -> Bool {
        var guest: SecCode?
        let key = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard let requirement = requirement(agent), SecCodeCopyGuestWithAttributes(nil, key, [], &guest) == errSecSuccess,
              let guest else { return false }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }

    static func scan() -> AgentDiscovery {
        var result = AgentDiscovery()
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let workspace = NSWorkspace.shared
        for agent in DesktopAgent.allCases {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: agent.rawValue).compactMap(\.bundleURL)
            let urls = running + workspace.urlsForApplications(withBundleIdentifier: agent.rawValue)
            result.installed[agent] = urls.first(where: { $0.isFileURL && signed($0, as: agent) })
        }
        func hasCLI(_ name: String) -> Bool {
            let folders = [home.appendingPathComponent(".local/bin").path, home.appendingPathComponent(".npm-global/bin").path,
                           "/opt/homebrew/bin", "/usr/local/bin"]
            return folders.contains { folder in
                let path = folder + "/" + name
                var isDirectory: ObjCBool = false
                return fm.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue && fm.isExecutableFile(atPath: path)
            }
        }
        if result.installed[.workBuddy] != nil { result.clients.append(.workBuddy) }
        if result.installed[.codex] != nil || hasCLI("codex") { result.clients.append(.codex) }
        if result.installed[.cursor] != nil { result.clients.append(.cursor) }
        if hasCLI("claude") { result.clients.append(.claudeCode) }
        return result
    }
}
