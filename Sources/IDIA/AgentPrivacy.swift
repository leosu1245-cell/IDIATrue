import SwiftUI
import IDIACore
import IDIAFiles

struct PrivacyRules: View {
    @EnvironmentObject var w: Workspace
    @EnvironmentObject var folders: AgentFolders
    @State private var policy: GuardSettings?
    @State private var fault = ""
    @Binding var section: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Label(L("文件与 MCP 工具","Files and MCP tools"), systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { section = 1 } label: {
                    Label(L("管理接入","Connections"), systemImage: "arrow.up.right")
                }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.iris)
            }
            if let policy {
                HStack(spacing: 10) {
                    choice(.redact, policy, "eye.slash", L("自动脱敏","Redact"))
                    choice(.ask, policy, "hand.raised", L("先询问我","Ask me"))
                    choice(.block, policy, "nosign", L("直接拦截","Block"))
                }
                Text(detail(policy.action)).small()
                Divider()
                HStack(spacing: 20) {
                    Label(L("命中时打开 IDIA","Open IDIA on a match"), systemImage: "macwindow.badge.plus")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Toggle(L("命中时打开 IDIA","Open IDIA on a match"), isOn: Binding(get: { policy.showOnMatch },
                        set: { save(GuardSettings(action: policy.action, showOnMatch: $0)) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                HStack(spacing: 16) {
                    Label(L("内置规则和已启用的标签","Built-in checks and enabled tags"), systemImage: "tag")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Button { w.route = .tags } label: {
                        HStack(spacing: 6) {
                            Text(L("管理标签","Edit tags"))
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        }.foregroundStyle(Color.iris)
                    }.buttonStyle(.plain).font(.system(size: 13, weight: .medium))
                }
            } else {
                Button(L("恢复为自动脱敏","Reset to automatic redaction")) {
                    save(GuardSettings(action: .redact, showOnMatch: false))
                }.buttonStyle(CTA())
            }
            if !fault.isEmpty { Label(fault, systemImage: "exclamationmark.triangle").foregroundStyle(Color.mauve).font(.system(size: 13)) }
        }.panel().onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in load() }
    }

    private func choice(_ action: GuardSettings.Action, _ value: GuardSettings, _ icon: String, _ title: String) -> some View {
        let active = action == value.action
        return Button {
            save(GuardSettings(action: action, showOnMatch: value.showOnMatch))
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                Text(title).font(.system(size: 14, weight: .medium))
                Spacer(minLength: 1)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(active ? Color.iris : Color.secondaryInk)
            }.foregroundStyle(active ? Color.iris : Color.ink)
            .padding(.horizontal, 14).frame(minHeight: 49).frame(maxWidth: .infinity)
            .background(active ? Color.mist : Color.inset, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(active ? Color.iris.opacity(0.8) : Color.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }.buttonStyle(SurfaceAction()).accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : [])
    }
    private func detail(_ action: GuardSettings.Action) -> String {
        switch action {
        case .redact: return L("先替换命中的内容，再交付给 Agent。原件保留在本机。","Replace matches before sharing. Originals stay on this Mac.")
        case .ask: return L("交付前请你确认。即使允许，也只交付脱敏内容。","Ask before sharing. Approval releases only the redacted version.")
        case .block: return L("拒绝含敏感内容的请求或结果，不交付命中的文件。","Deny sensitive requests and responses. Withhold files with matches.")
        }
    }
    private func load() {
        do { policy = try GuardSettings.load(); fault = "" }
        catch { policy = nil; fault = L("策略读取失败。网关会拒绝受影响的调用。","Cannot load the policy. Affected calls will be denied.") }
    }
    private func save(_ setting: GuardSettings) {
        do {
            try setting.save()
            NotificationCenter.default.post(name: .guardPolicySaved, object: nil)
            policy = try GuardSettings.load()
            fault = ""
        } catch {
            load()
            fault = L("设置保存失败。请检查本机权限后重试。","Could not save. Check local permissions and retry.")
        }
    }
}

struct FolderApprovals: View {
    @EnvironmentObject var folders: AgentFolders
    var body: some View {
        if let request = folders.pending.first {
            VStack(alignment: .leading, spacing: 12) {
                Label(L("等待确认 · \(folders.pending.count) 份","Awaiting review · \(folders.pending.count)"), systemImage: "hand.raised.fill")
                    .foregroundStyle(Color.iris).font(.system(size: 15, weight: .semibold))
                Text(verbatim: request.url.lastPathComponent).lineLimit(2).truncationMode(.middle)
                Text(L("发现 \(request.count) 处敏感内容。只交付这份脱敏副本？","Found \(request.count) matches. Share only the redacted copy?")).small()
                HStack {
                    Button(L("拒绝","Deny")) { Task { await folders.decide(request, release: false) } }.buttonStyle(CTA())
                    Button(L("仅交付脱敏副本","Share redacted copy")) { Task { await folders.decide(request, release: true) } }
                        .buttonStyle(CTA(primary: true))
                }.disabled(folders.busy)
            }.panel()
        }
    }
}

struct AgentConnections: View {
    @EnvironmentObject private var w: Workspace
    @EnvironmentObject private var folders: AgentFolders
    @State private var proposed: URL?
    @State private var hookMessage = ""
    @State private var hookFailed = false
    @State private var confirmed = false
    @State private var hasConfig = false
    @Binding var section: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    title("folder.badge.plus", L("受保护的文件夹","Protected folders"))
                    Spacer()
                    if folders.enabled {
                        Label(L("正在检查新文件","Watching for new files"), systemImage: "checkmark.circle").foregroundStyle(Color.greenInk).font(.system(size: 13, weight: .medium))
                        Button(L("暂停","Pause")) { folders.pause() }.buttonStyle(CTA())
                    } else {
                        Button(folders.key == nil ? L("创建文件夹","Create folders") : L("继续检查","Resume")) {
                            if folders.key == nil { confirmed = true } else { folders.enable() }
                        }.buttonStyle(CTA(primary: true))
                    }
                }
                Text(L("将原件放入收件夹。只把工作目录授权给 WorkBuddy、Codex 或其他 Agent，之后照常下达任务。","Drop originals in the inbox. Give WorkBuddy, Codex or another agent access only to the work folder, then ask normally.")).small()
                if folders.key != nil {
                    Divider()
                    location(L("收件夹 · 只放原件","Inbox · originals only"), folders.inbox, "tray.and.arrow.down")
                    location(L("工作目录 · 给 Agent","Work folder · for agents"), folders.output, "folder")
                }
                if !folders.status.isEmpty { Text(folders.status).foregroundStyle(Color.iris).font(.system(size: 13, weight: .medium)) }
                if !folders.error.isEmpty { Text(folders.error).foregroundStyle(Color.mauve).font(.system(size: 13)) }
                Text(L("仅在 IDIA 运行时检查收件夹第一层。支持 8 MiB 以内的 TXT、MD 和简单 DOCX，Word 只保留正文。暂停或修改规则不会撤回已交付的副本。","Runs while IDIA is open. Checks top-level TXT, MD and simple DOCX up to 8 MiB. Word copies keep body text only. Changes never recall existing copies.")).small()
            }.panel()
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    title("point.3.connected.trianglepath.dotted", "WorkBuddy")
                    Spacer()
                    Button(L("工具设置","Tool setup")) { section = 2 }.buttonStyle(CTA())
                }
                Text(hasConfig
                     ? L("已检测到 IDIA 连接配置。仅经该连接器调用的工具受保护，请在防护记录里确认实际调用。","IDIA configuration found. Only tools routed through the connector are checked. See activity to verify a call.")
                     : L("可直接使用上方工作目录。可在「自动防护」中准备文本连接，或手动接入其他工具。","Use the work folder above. Prepare a text connection under Automatic protection or connect additional tools manually.")).small()
                Divider()
                HStack {
                    title("chevron.left.forwardslash.chevron.right", L("Codex 项目检查","Codex project checks"))
                    Spacer()
                    Button(L("选择项目…","Choose project…")) {
                        w.openFile({ proposed = $0 }, directory: true)
                    }.buttonStyle(CTA())
                }
                Text(L("在选定项目创建本地钩子。在 Codex 审核信任后，提交的提示和受支持的工具参数命中即拦截。不会改写命令，也不检查工具返回的文件正文。","Creates project hooks for Codex to review and trust. Matches in submitted prompts or supported tool arguments are always blocked. Commands stay intact. Tool results are outside this check.")).small()
                if !hookMessage.isEmpty {
                    Text(hookMessage).font(.system(size: 13, weight: .medium)).foregroundStyle(hookFailed ? Color.mauve : Color.greenInk)
                }
            }.panel()
        }.onAppear { hasConfig = workBuddyConfigured() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in hasConfig = workBuddyConfigured() }
        .alert(L("启用受保护的文件夹？","Enable protected folders?"), isPresented: $confirmed) {
            Button(L("取消","Cancel"), role: .cancel) {}
            Button(L("创建并启用","Create and enable")) { folders.enable() }
        } message: {
            Text(L("IDIA 将在本机创建两个独立文件夹，按当前规则处理新投递的文件。未命中时按原文交付，识别可能遗漏。自定义标签可补充内置规则。","IDIA creates two local folders and processes new arrivals using your current rules. Unmatched text is shared as-is. Detection can miss details. Optional tags extend built-in checks."))
        }
        .alert(L("添加 Codex 项目检查？","Add Codex project checks?"), isPresented: Binding(get: { proposed != nil }, set: { if !$0 { proposed = nil } }), presenting: proposed) { folder in
            Button(L("取消","Cancel"), role: .cancel) {}
            Button(L("创建项目配置","Create project config")) { install(folder) }
        } message: { folder in
            Text(L("将在 \(folder.path) 创建 .codex/hooks.json，不覆盖现有文件。请在 Codex 检查并信任后再使用。","Create .codex/hooks.json in \(folder.path) without replacing existing files. Review and trust it in Codex before use."))
        }
    }
    private func title(_ icon: String, _ name: String) -> some View {
        Label(name, systemImage: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
    }
    private func location(_ label: String, _ url: URL, _ icon: String) -> some View {
        HStack(spacing: 15) {
            Image(systemName: icon).foregroundStyle(Color.iris).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 14, weight: .medium))
                Text(verbatim: url.path).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(Color.secondaryInk).help(url.path).textSelection(.enabled)
            }
            Spacer()
            Button(L("打开","Open")) { NSWorkspace.shared.open(url) }.buttonStyle(CTA()).fixedSize()
                .accessibilityLabel(L("打开","Open ") + label)
        }
    }
    private func install(_ folder: URL) {
        hookFailed = true
        let program = "/Applications/IDIA by IORA.app/Contents/MacOS/idia-hook"
        guard FileManager.default.isExecutableFile(atPath: program) else {
            hookMessage = L("请先把本版 IDIA 安装到“应用程序”。","Install this version in Applications first.")
            return
        }
        do {
            try ProjectHook.install(in: folder)
            hookFailed = false
            hookMessage = L("已创建配置。请在 Codex 中审核信任，再新建任务。","Configuration created. Review and trust in Codex, then start a new task.")
        } catch ProjectHook.Failure.globalScope {
            hookMessage = L("请选择独立项目，不能使用主目录或 Codex 全局配置目录。","Choose a project, outside your home root and global Codex configuration.")
        } catch ProjectHook.Failure.existing {
            hookMessage = L("已有 hooks.json，已保留。未添加 IDIA 检查。","Kept existing hooks.json. IDIA checks were not added.")
        } catch {
            hookMessage = L("无法创建配置。请选择可写的本机项目目录。","Could not create the configuration. Choose a writable local project.")
        }
    }
}

func workBuddyConfigured() -> Bool {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".workbuddy/mcp.json")
    let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var s = stat()
    guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == getuid(), s.st_size <= 1_048_576,
          let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: 1_048_577),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let servers = obj["mcpServers"] as? [String: Any] else { return false }
    return servers.values.contains { ($0 as? [String: Any])?["command"] as? String == "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp" }
}
