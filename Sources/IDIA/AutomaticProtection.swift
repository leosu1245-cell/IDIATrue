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
        case .workBuddy: return L("仅检查通过 IORA 处理的内容","Only content routed through IORA")
        case .codex, .claudeCode: return L("检查发送的指令和支持的工具操作","Check prompts and supported tool inputs")
        case .cursor: return L("仅检查在智能体窗口发送的指令","Check prompts in the Agents window only")
        }
    }
    var pathLabel: String { relativePath.hasPrefix("/") ? relativePath : "~/" + relativePath }
}

struct AutomaticProtection: View {
    @EnvironmentObject private var monitor: DesktopWatcher
    var openOptions: () -> Void
    @State private var states = [AgentHookSetup: AgentHookSetup.Status]()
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
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if policy == nil {
                Button(action: openOptions) {
                    Label(L("暂时无法读取防护规则，请检查设置。","Unable to read your privacy rules. Review settings."), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mauve)
                }.buttonStyle(.plain)
            }
            DraftAccess(showDetails: true).panel(19)
            if !clients.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(L("应用检查","App checks")).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if !eligible.isEmpty {
                            Button(L("连接应用","Connect apps")) {
                                let requested = eligible
                                if !requested.isEmpty { plan = Plan(clients: requested) }
                            }.buttonStyle(CTA(primary: !monitor.needsPermission))
                        }
                    }.padding(.bottom, 6)
                    ForEach(clients) { client in
                        if client != clients.first { Divider().padding(.leading, 52) }
                        HStack(spacing: 14) {
                            clientIcon(client)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(client.title).font(.system(size: 15, weight: .medium))
                                Text(client.scope).small()
                            }
                            Spacer(minLength: 10)
                            Text(status(client)).font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.secondaryInk).multilineTextAlignment(.trailing)
                        }.padding(.vertical, 14).accessibilityElement(children: .combine)
                    }
                    if !message.isEmpty {
                        Text(message).font(.system(size: 13, weight: .medium)).foregroundStyle(failure ? Color.mauve : Color.iris)
                            .padding(.top, 4)
                    }
                    if clients.contains(where: { states[$0] == .legacy }) {
                        Divider().padding(.bottom, 12)
                        DisclosureGroup(L("如何更新旧版连接？","How do I update an older connection?")) {
                            Text(L("设置仍指向旧版。请在对应应用的工具设置中，将命令里的 \(AppInstallation.legacy.path) 改为 \(AppInstallation.current.path)，保留其他参数。重新打开应用并按提示确认信任。",
                                   "The existing command still points to the older app. In the client’s tool settings, replace \(AppInstallation.legacy.path) with \(AppInstallation.current.path), leaving other arguments unchanged. Reopen the client and review the trust prompt."))
                                .small().textSelection(.enabled).padding(.top, 6)
                        }.font(.system(size: 13, weight: .medium))
                    }
                    if clients.contains(where: { states[$0] == .prepared && $0 != .workBuddy }) {
                        Divider().padding(.bottom, 12)
                        Text(L("重新打开对应应用，按提示确认信任后，发送前检查才会生效。","Reopen the app and accept its trust prompt to activate pre-send checks.")).small()
                    }
                }.panel(20)
            }
        }
        .onAppear(perform: inspect)
        .onChange(of: clients) { _, _ in inspect() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in inspect() }
        .onReceive(NotificationCenter.default.publisher(for: .guardPolicySaved)) { _ in inspect() }
        .sheet(item: $plan) { confirmation($0) }
    }

    @ViewBuilder private func clientIcon(_ client: AgentHookSetup) -> some View {
        let agent: DesktopAgent = switch client {
        case .workBuddy: .workBuddy
        case .codex: .codex
        case .cursor: .cursor
        case .claudeCode: .claude
        }
        if let app = monitor.discovery.installed[agent] {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable().frame(width: 38, height: 38).accessibilityHidden(true)
        } else {
            Image(systemName: "terminal").font(.system(size: 20)).frame(width: 38, height: 38)
                .foregroundStyle(Color.secondaryInk).accessibilityHidden(true)
        }
    }

    private func inspect() {
        policy = try? GuardSettings.load()
        states = Dictionary(uniqueKeysWithValues: clients.map { ($0, $0.status()) })
        if states[.workBuddy] == .existing, let status = workBuddyGatewayStatus() {
            states[.workBuddy] = status
        }
    }

    private func status(_ client: AgentHookSetup) -> String {
        switch states[client] {
        case .absent: return L("尚未连接","Not connected")
        case .legacy: return L("旧版设置 · 需更新路径","Older setup · Update path")
        case .prepared where client == .workBuddy: return L("已设置 · 仅限指定工具","Set up · Selected tools only")
        case .prepared: return L("已设置 · 需在应用内确认","Set up · Verify in app")
        case .existing: return L("已有设置 · 未验证","Existing setup · Unverified")
        case .unavailable: return L("暂时无法连接","Unavailable")
        case nil: return L("正在检查…","Checking…")
        }
    }

    private func confirmation(_ proposal: Plan) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("连接这些应用？","Connect these apps?")).font(.system(size: 22, weight: .semibold))
            Text(L("IORA 将为你的账户创建以下设置文件，适用于这些应用中的所有项目。已有文件会保留。","Create these files for your account across all projects in each client. Existing files are skipped. IORA does not grant trust on your behalf.")).small()
            ForEach(proposal.clients) { client in
                VStack(alignment: .leading, spacing: 4) {
                    Text(client.title).font(.system(size: 14, weight: .semibold))
                    Text(client == .workBuddy ? L("只添加文本脱敏工具，不授予读文件权限。","Adds a text-only redaction tool without file access.") : client.scope).small()
                    Text(verbatim: client.pathLabel).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.iris).textSelection(.enabled)
                }
            }
            Text(L("在对应应用中确认信任后，检查会在本机执行。发现敏感信息时，发送前检查会阻止提交。你可以随时在应用中停用。","After loading, clients run local IORA components in Applications. Matching prompts and tool inputs are blocked. Disable them in the client.")).small()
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
        guard Bundle.main.bundleURL.path == AppInstallation.current.path, review.allSatisfy({ client in
            let program = client == .workBuddy ? AppInstallation.gatewayPath : AppInstallation.hookPath
            return FileManager.default.isExecutableFile(atPath: program)
        }) else {
            failure = true
            message = L("请将 IORA.app 放入「应用程序」文件夹，然后从那里打开。","Move IORA.app to Applications and open it there.")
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
            ? L("未能连接 \(list)，已保留原有设置。","Skipped \(list) and kept existing files. Check the status above.")
            : L("设置已保存。请重新打开应用并按提示确认。","Files created. Reload in the client and review any trust prompts.")
    }
}

extension Notification.Name {
    static let guardPolicySaved = Notification.Name("cc.idia.iora.policySaved")
}
