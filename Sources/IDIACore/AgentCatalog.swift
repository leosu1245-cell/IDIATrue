import Foundation

/// Only signed products with these exact identifiers qualify for default alerts.
/// A website, CLI, or an app whose file name happens to match never qualifies.
public enum DesktopAgent: String, CaseIterable, Sendable {
    case workBuddy = "com.tencent.workbuddy.mac"
    case workBuddyAI = "com.workbuddy.workbuddy-ai"
    case codex = "com.openai.codex"
    case cursor = "com.todesktop.230313mzl4w4u92"
    case claude = "com.anthropic.claudefordesktop"

    public var team: String {
        switch self {
        case .workBuddy, .workBuddyAI: return "FN2V63AD2J"
        case .codex: return "2DC432GLL2"
        case .cursor: return "VDXQ22DGB9"
        case .claude: return "Q6L2SF6YDW"
        }
    }

    public var name: String {
        switch self {
        case .workBuddy: return "WorkBuddy"
        case .workBuddyAI: return "WorkBuddy AI"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        case .claude: return "Claude"
        }
    }

    public func label(for url: URL) -> String {
        let basename = url.deletingPathExtension().lastPathComponent
        if self == .codex && basename == "ChatGPT" { return "ChatGPT · Codex" }
        if self == .cursor && basename == "Grok Build" { return "Grok Build" }
        return name
    }
}

/// Persist only explicit choices, never the list of installed apps. Old versions
/// wrote this same three-field shape to focusedApps.
public struct TargetApp: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public var enabled: Bool

    public init(id: String, name: String, enabled: Bool) {
        self.id = id
        self.name = name
        self.enabled = enabled
    }

    public static func visible(installed: [DesktopAgent: URL], choices: [TargetApp], automatic: Bool) -> [TargetApp] {
        var seen = Set<String>()
        var result = DesktopAgent.allCases.compactMap { agent -> TargetApp? in
            guard let url = installed[agent] else { return nil }
            let choice = choices.first(where: { $0.id == agent.rawValue })
            seen.insert(agent.rawValue)
            return TargetApp(id: agent.rawValue, name: agent.label(for: url), enabled: choice?.enabled ?? automatic)
        }
        for item in choices where DesktopAgent(rawValue: item.id) == nil && seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }
}
