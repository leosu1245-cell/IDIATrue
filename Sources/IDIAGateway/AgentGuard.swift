import AppKit
import Foundation
import IDIACore

typealias AgentGuard = GuardSettings

/// Injected at construction only, never via arguments or environment. The
/// regression suite supplies a separate executable with no AppKit side effects.
struct GuardInteraction {
    let confirm: (Policy, String, Object, Int, Bool) -> Bool
    let show: () -> Void

    static let desktop = GuardInteraction(
        confirm: { policy, tool, scrubbed, count, response in
            policy.confirm(tool, sanitized: scrubbed, count: count, response: response)
        },
        show: {
            let app = URL(fileURLWithPath: "/Applications/IDIA by IORA.app", isDirectory: true)
            guard let link = URL(string: "idia-iora://agent-guard"),
                  Bundle(url: app)?.bundleIdentifier == "cc.idia.iora.mac" else { return }
            // Send only a constant routing URL. Never broadcast arguments, file
            // paths or even the tool name. The app reloads its own local audit.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.addsToRecentItems = false
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: config, completionHandler: nil)
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("cc.idia.iora.agentGuardHit"), object: nil, userInfo: nil, deliverImmediately: true)
        }
    )
}

final class Inspection {
    let settings: AgentGuard
    let response: Bool
    var filter: Filter
    var count: Int { filter.count }

    init(_ scanner: ScannerEngine, response: Bool) throws {
        settings = try AgentGuard.load()
        self.response = response
        filter = Filter(scanner)
    }

    func notify(_ ui: GuardInteraction) {
        if count > 0 && settings.showOnMatch { ui.show() }
    }

    func authorize(method: String, tool: String, sanitized: Object, policy: Policy,
                   audit: Audit, ui: GuardInteraction) throws {
        if count > 0 && settings.action == .block { throw GateError.denied }
        let toolApproval = !response && !tool.isEmpty && policy.ask.contains(tool)
        if toolApproval || (count > 0 && settings.action == .ask) {
            try audit.record(method, tool, "ask", count, response: response)
            guard ui.confirm(policy, tool.isEmpty ? method : tool, sanitized, count, response),
                  try AgentGuard.load() == settings else { throw GateError.denied }
        }
    }
}
