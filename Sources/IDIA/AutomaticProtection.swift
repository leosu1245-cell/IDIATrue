import SwiftUI
import IDIACore

private extension AgentHookSetup {
    var title: String {
        switch self {
        case .workBuddy: return "WorkBuddy"
        case .codex: return "Codex"
        case .cursor: return "Cursor / Grok Build"
        case .claudeCode: return "Claude Code"
        }
    }
    var scope: String {
        switch self {
        case .workBuddy: return L("仅检查交给 IDIA 的 MCP 调用","Only MCP calls routed through IDIA")
        case .codex, .claudeCode: return L("提交提示词、调用受支持的工具前检查","Check prompts and supported tool inputs")
        case .cursor: return L("仅在 Agent 窗口提交提示词前检查","Check prompts in the Agents window only")
        }
    }
    var pathLabel: String { relativePath.hasPrefix("/") ? relativePath : "~/" + relativePath }
}

struct AutomaticProtection: View {
    @EnvironmentObject private var monitor: DesktopWatcher
    @EnvironmentObject private var w: Workspace
    @State private var states = [AgentHookSetup: AgentHookSetup.Status]()
    @State private var workBuddyPresent = false
    // The sheet and the write operation always share the same frozen list.
    // Never derive a second list after discovery or activation refreshes.
    private struct Plan: Identifiable {
        let id = UUID()
        let clients: [AgentHookSetup]
    }
    @State private var plan: Plan?
    @State private var message = ""
    @State private var failure = false
    @State private var policy: GuardSettings?
    private var clients: [AgentHookSetup] { monitor.discovery.clients }
    private var eligible: [AgentHookSetup] { clients.filter { states[$0] == .absent } }
    private var policyTitle: String {
        switch policy?.action {
        case .redact: return L("文件与 MCP · 自动脱敏","Files & MCP · Redact")
        case .block: return L("文件与 MCP · 直接拦截","Files & MCP · Block")
        case .ask: return L("文件与 MCP · 先询问我","Files & MCP · Ask me")
        case nil: return L("请检查文件与工具规则","Review file and tool rules")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Label(L("本机防护","On this Mac"), systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(policyTitle).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(policy == nil ? Color.mauve : Color.secondaryInk)
            }
            DraftAccess(showDetails: true)
            if !clients.isEmpty {
                Divider()
                HStack {
                    Text(L("提交与工具检查","Prompt and tool checks")).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if !eligible.isEmpty {
                        Button(L("准备接入","Prepare connections")) {
                            let requested = eligible
                            if !requested.isEmpty { plan = Plan(clients: requested) }
                        }.buttonStyle(CTA(primary: !monitor.needsPermission))
                    }
                }
                ForEach(clients) { client in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(client.title).font(.system(size: 14, weight: .medium))
                            Text(client.scope).small()
                        }
                        Spacer(minLength: 6)
                        Text(status(client)).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.secondaryInk).multilineTextAlignment(.trailing)
                            .help(client.pathLabel)
                    }
                }
                if !message.isEmpty {
                    Text(message).font(.system(size: 13, weight: .medium)).foregroundStyle(failure ? Color.mauve : Color.iris)
                }
                Text(L("配置需由客户端加载并按提示信任。提交检查命中即阻止。文件正文仅在交给 IDIA 检查时受保护。","Clients must load and, where required, trust the checks. Prompt matches are blocked. File contents must pass through IDIA to be checked.")).small()
            }
            Divider()
            Button { w.route = .browser } label: {
                HStack(spacing: 10) {
                    Image(systemName: "globe")
                    Text(L("Grok、Claude 等网页版","Grok, Claude and other websites")).font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text(L("浏览器扩展与授权","Extension & permissions")).font(.system(size: 13))
                    Image(systemName: "chevron.right").font(.system(size: 11))
                }.foregroundStyle(Color.iris).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.panel()
        .onAppear(perform: inspect)
        .onChange(of: clients) { _, _ in inspect() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in inspect() }
        .onReceive(NotificationCenter.default.publisher(for: .guardPolicySaved)) { _ in inspect() }
        .sheet(item: $plan) { confirmation($0) }
    }

    private func inspect() {
        policy = try? GuardSettings.load()
        states = Dictionary(uniqueKeysWithValues: clients.map { ($0, $0.status()) })
        workBuddyPresent = clients.contains(.workBuddy) && workBuddyConfigured()
    }

    private func status(_ client: AgentHookSetup) -> String {
        if client == .workBuddy && workBuddyPresent { return L("已发现连接配置","Connector found") }
        switch states[client] {
        case .absent: return L("已识别 · 待接入","Detected · Not connected")
        case .prepared: return L("已有配置 · 需客户端加载","Configured · Verify in client")
        case .existing: return L("保留已有配置 · 未验证","Existing settings · Unverified")
        case .unavailable: return L("无法安全接入","Setup unavailable")
        case nil: return L("正在检查…","Checking…")
        }
    }

    private func confirmation(_ proposal: Plan) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("为这台 Mac 准备接入","Prepare connections on this Mac")).font(.system(size: 22, weight: .semibold))
            Text(L("为当前用户创建以下文件，对该客户端的所有项目生效。已有文件会跳过。IDIA 不会代你信任检查程序。","Create these files for your account across all projects in each client. Existing files are skipped. IDIA does not grant trust on your behalf.")).small()
            ForEach(proposal.clients) { client in
                VStack(alignment: .leading, spacing: 4) {
                    Text(client.title).font(.system(size: 14, weight: .semibold))
                    Text(client == .workBuddy ? L("只添加文本脱敏工具，不授予读文件权限。","Adds a text-only redaction tool without file access.") : client.scope).small()
                    Text(verbatim: client.pathLabel).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.iris).textSelection(.enabled)
                }
            }
            Text(L("客户端加载后会调用「应用程序」中 IDIA 的本地组件。提示词和工具参数命中时会被阻止。可在对应客户端停用。","After loading, clients run local IDIA components in Applications. Matching prompts and tool inputs are blocked. Disable them in the client.")).small()
            HStack {
                Spacer()
                Button(L("取消","Cancel")) { plan = nil }.buttonStyle(CTA()).keyboardShortcut(.cancelAction)
                Button(L("确认创建","Create files")) { prepare(proposal) }.buttonStyle(CTA(primary: true)).disabled(proposal.clients.isEmpty)
            }
        }.padding(27).frame(width: 535).foregroundStyle(Color.ink).background(Color.canvas)
    }

    private func prepare(_ proposal: Plan) {
        guard plan?.id == proposal.id, !proposal.clients.isEmpty else { return }
        plan = nil
        let review = proposal.clients
        let path = "/Applications/IDIA by IORA.app"
        guard Bundle.main.bundleURL.path == path, review.allSatisfy({ client in
            FileManager.default.isExecutableFile(atPath: path + "/Contents/MacOS/" + (client == .workBuddy ? "idia-mcp" : "idia-hook"))
        }) else {
            failure = true
            message = L("请先从「应用程序」打开完整的新版 IDIA。","Open the complete new IDIA app from Applications first.")
            return
        }
        var skipped = [String]()
        for client in review {
            guard clients.contains(client), client.status() == .absent else { skipped.append(client.title); continue }
            do { try client.prepare() } catch { skipped.append(client.title) }
        }
        inspect()
        failure = !skipped.isEmpty
        let list = skipped.joined(separator: ", ")
        message = failure
            ? L("未创建 \(list) 的配置，原有文件已保留。请核对上方状态。","Skipped \(list) and kept existing files. Check the status above.")
            : L("配置已创建。请在客户端重新加载，并按提示审核信任。","Files created. Reload in the client and review any trust prompts.")
    }
}

extension Notification.Name {
    static let guardPolicySaved = Notification.Name("cc.idia.iora.policySaved")
}
