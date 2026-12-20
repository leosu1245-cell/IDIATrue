import SwiftUI
import IDIACore
import IDIAFiles

struct PrivacyRules: View {
    @State private var policy: GuardSettings?
    @State private var fault = ""
    var editTags: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label(L("文件和已连接的工具","Files and connected tools"), systemImage: "shield.lefthalf.filled")
                .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if let policy {
                HStack(spacing: 10) {
                    choice(.redact, policy, "eye.slash", L("自动脱敏","Redact"))
                    choice(.ask, policy, "hand.raised", L("先询问我","Ask me"))
                    choice(.block, policy, "nosign", L("直接拦截","Block"))
                }
                Text(detail(policy.action)).small()
                Divider()
                HStack(spacing: 20) {
                    Label(L("发现敏感信息时打开 IORA","Open IORA on a match"), systemImage: "macwindow.badge.plus")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Toggle(L("发现敏感信息时打开 IORA","Open IORA on a match"), isOn: Binding(get: { policy.showOnMatch },
                        set: { save(GuardSettings(action: policy.action, showOnMatch: $0)) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                HStack(spacing: 16) {
                    Label(L("内置规则和已启用的标签","Built-in checks and enabled tags"), systemImage: "tag")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Button(action: editTags) {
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
        case .redact: return L("隐藏敏感信息后再分享，原件保留在本机。","Replace matches before sharing. Originals stay on this Mac.")
        case .ask: return L("分享前请你确认。确认后只会分享脱敏副本。","Ask before sharing. Approval releases only the redacted version.")
        case .block: return L("发现敏感信息时停止分享。","Deny sensitive requests and responses. Withhold files with matches.")
        }
    }
    private func load() {
        do { policy = try GuardSettings.load(); fault = "" }
        catch { policy = nil; fault = L("无法读取规则，相关操作已暂停。","Cannot load the policy. Affected calls will be denied.") }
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
                Text(L("发现 \(request.count) 处敏感信息。要分享隐藏后的副本吗？","Found \(request.count) matches. Share only the redacted copy?")).small()
                HStack {
                    Button(L("拒绝","Deny")) { Task { await folders.decide(request, release: false) } }.buttonStyle(CTA())
                    Button(L("仅分享脱敏副本","Share redacted copy")) { Task { await folders.decide(request, release: true) } }
                        .buttonStyle(CTA(primary: true))
                }.disabled(folders.busy)
            }.panel()
        }
    }
}

struct SafeFolders: View {
    @EnvironmentObject private var folders: AgentFolders
    @State private var confirmed = false
    @State private var showLimits = false
    private var hasFolders: Bool { folders.key != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 13) {
                Image(systemName: "folder.badge.checkmark").font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Color.iris).frame(width: 46, height: 46).background(Color.mist, in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text(folders.enabled ? L("正在检查新文件","Checking new files") :
                            hasFolders ? L("文件检查已暂停","File checks paused") : L("只给 AI 一份副本","Share a copy with AI"))
                        .font(.system(size: 17, weight: .semibold))
                    Text(L("把原件放进收件夹，只让 AI 访问共享文件夹。","Keep originals in the inbox. Give AI access only to the shared folder.")).small()
                }
                Spacer()
                if folders.enabled {
                    Button(L("暂停","Pause")) { folders.pause() }.buttonStyle(CTA())
                } else {
                    Button(hasFolders ? L("继续检查","Resume") : L("创建文件夹","Create folders")) {
                        if hasFolders { folders.enable() } else { confirmed = true }
                    }.buttonStyle(CTA(primary: true))
                }
            }
            if hasFolders {
                Divider()
                location(L("收件夹","Inbox"), L("放入原件，不要与 AI 共享","Place originals here. Keep this folder private."), folders.inbox, "tray.and.arrow.down")
                Divider()
                location(L("共享文件夹","Shared folder"), L("AI 可以使用这里的副本","Give AI access to these copies."), folders.output, "folder")
            }
            if !folders.status.isEmpty { Text(folders.status).foregroundStyle(Color.iris).font(.system(size: 13, weight: .medium)) }
            if !folders.error.isEmpty { Text(folders.error).foregroundStyle(Color.mauve).font(.system(size: 13)) }
            Divider()
            Text(L("IORA 运行时会自动检查新文件。没有识别出的信息会保留在副本中，分享前请核对。","IORA checks new files while open. Copies retain anything missed by the scanner. Review them before sharing.")).small()
            DisclosureGroup(L("支持哪些文件？","Which files are supported?"), isExpanded: $showLimits) {
                Text(L("只检查直接放入收件夹、大小不超过 8 MB 的 TXT、MD 和简单 DOCX 文件。Word 副本只保留正文。暂停检查不会撤回已分享的副本。","Place TXT, MD or simple DOCX files up to 8 MB directly in the inbox. Word copies keep body text only. Pausing does not recall shared copies.")).small().padding(.top, 8)
            }.font(.system(size: 13, weight: .medium))
        }.panel()
        .alert(L("创建两个安全文件夹？","Create two folders?"), isPresented: $confirmed) {
            Button(L("取消","Cancel"), role: .cancel) {}
            Button(L("创建并启用","Create and enable")) { folders.enable() }
        } message: {
            Text(L("原件保存在收件夹，按规则处理的副本会放进共享文件夹。未发现敏感信息时，副本会保留原文。IORA 不会替任何应用申请文件访问权限。","Originals stay in the inbox. Copies go into the shared folder under your current rules. With no matches, the text is unchanged. No app is granted file access."))
        }
    }

    private func location(_ title: String, _ hint: String, _ url: URL, _ icon: String) -> some View {
        HStack(spacing: 15) {
            Image(systemName: icon).foregroundStyle(Color.iris).frame(width: 31)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .medium))
                Text(hint).small()
            }
            Spacer()
            Button(L("打开","Open")) { NSWorkspace.shared.open(url) }.buttonStyle(CTA()).fixedSize()
                .help(url.path).accessibilityLabel(L("打开","Open ") + title)
        }
    }
}

struct ProjectChecks: View {
    @EnvironmentObject private var w: Workspace
    @State private var proposed: URL?
    @State private var hookMessage = ""
    @State private var hookFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                ConnectionTitle(L("Codex 项目检查","Codex project checks"))
                Spacer()
                Button(L("选择项目…","Choose project…")) {
                    w.openFile({ proposed = $0 }, directory: true)
                }.buttonStyle(CTA())
            }
            Text(L("只为选定项目添加检查。在 Codex 审核信任后，含敏感信息的提示词和受支持的工具参数会被阻止。不会检查返回的文件正文。","Add checks to just one project. After review in Codex, sensitive prompts and supported tool inputs are blocked. Returned file contents are not checked.")).small()
            if !hookMessage.isEmpty {
                Text(hookMessage).font(.system(size: 13, weight: .medium)).foregroundStyle(hookFailed ? Color.mauve : Color.greenInk)
            }
        }.panel()
        .alert(L("添加 Codex 项目检查？","Add Codex project checks?"), isPresented: Binding(get: { proposed != nil }, set: { if !$0 { proposed = nil } }), presenting: proposed) { folder in
            Button(L("取消","Cancel"), role: .cancel) {}
            Button(L("创建项目配置","Create project config")) { install(folder) }
        } message: { folder in
            Text(L("将在 \(folder.path) 创建 .codex/hooks.json，不覆盖现有文件。请在 Codex 检查并信任后再使用。","Create .codex/hooks.json in \(folder.path) without replacing existing files. Review and trust it in Codex before use."))
        }
    }

    private func install(_ folder: URL) {
        hookFailed = true
        guard Bundle.main.bundleURL.path == AppInstallation.current.path,
              FileManager.default.isExecutableFile(atPath: AppInstallation.hookPath) else {
            hookMessage = L("请将 IORA.app 放入「应用程序」文件夹，然后从那里打开。","Move IORA.app to Applications and open it there.")
            return
        }
        do {
            try ProjectHook.install(in: folder)
            hookFailed = false
            hookMessage = L("已创建配置。请在 Codex 中审核信任，再新建任务。","Configuration created. Review and trust in Codex, then start a new task.")
        } catch ProjectHook.Failure.globalScope {
            hookMessage = L("请选择独立项目，不能使用主目录或 Codex 全局配置目录。","Choose a project, outside your home root and global Codex configuration.")
        } catch ProjectHook.Failure.existing {
            hookMessage = L("已有 hooks.json，已保留。未添加 IORA 检查。","Kept existing hooks.json. IORA checks were not added.")
        } catch {
            hookMessage = L("无法创建配置。请选择可写的本机项目目录。","Could not create the configuration. Choose a writable local project.")
        }
    }
}

// A custom connector may share WorkBuddy's settings with several unrelated servers.
func workBuddyGatewayStatus() -> AgentHookSetup.Status? {
    let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".workbuddy/mcp.json").path
    // Foundation shortens these two system paths. Keep user-controlled links disallowed.
    let nativePath = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
    let fd = open(nativePath, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var s = stat()
    guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1, s.st_uid == getuid(),
          s.st_mode & 0o022 == 0, s.st_size <= 1_048_576,
          let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: 1_048_577), data.count == s.st_size,
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let servers = obj["mcpServers"] as? [String: Any] else { return nil }
    let commands = servers.values.compactMap { ($0 as? [String: Any])?["command"] as? String }
    if commands.contains(AppInstallation.legacyGatewayPath) { return .legacy }
    guard commands.contains(AppInstallation.gatewayPath),
          FileManager.default.isExecutableFile(atPath: AppInstallation.gatewayPath) else { return nil }
    return .prepared
}
