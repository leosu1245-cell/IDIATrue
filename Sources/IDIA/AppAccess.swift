import SwiftUI
import IDIACore

struct DraftAccess: View {
    @EnvironmentObject private var monitor: DesktopWatcher
    @EnvironmentObject private var w: Workspace
    var showDetails = false
    private var summary: String {
        let count = monitor.enabledCount
        if !monitor.scanned { return L("正在识别这台 Mac 上的常用应用…","Looking for familiar apps on this Mac…") }
        if count == 0 {
            return monitor.apps.isEmpty ? L("未发现支持的桌面应用。安装后会自动识别。","Supported desktop apps will appear when installed.")
                : L("输入提醒已关闭。","Draft alerts are off.")
        }
        return monitor.trusted
            ? L("已为 \(count) 款应用开启提醒。只检查当前可编辑的多行文本。","Alerts enabled for \(count) apps. Only focused, writable multiline text is checked.")
            : L("已识别 \(count) 款待提醒的应用。允许「辅助功能」后，IDIA 会在本机检查当前多行输入框。","Allow Accessibility to check the focused multiline editor locally in \(count) apps.")
    }

    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: "text.bubble").font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.iris).frame(width: 43, height: 43).background(Color.mist, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(L("桌面输入提醒","Desktop draft alerts")).font(.system(size: 15, weight: .semibold))
                Text(summary).small().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 3)
            if monitor.needsPermission {
                Button(L("前往授权","Allow access")) { monitor.request() }.buttonStyle(CTA(primary: true)).fixedSize()
                    .accessibilityHint(L("打开 macOS 辅助功能设置","Open macOS Accessibility settings"))
            } else if showDetails {
                Button(L("查看应用","View apps")) { w.route = .desktop }.buttonStyle(CTA()).fixedSize()
            } else if monitor.trusted {
                Label(L("系统已授权","Access granted"), systemImage: "checkmark.circle")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.greenInk).fixedSize()
            }
        }
    }
}

struct DesktopView: View {
    @EnvironmentObject private var w: Workspace
    @EnvironmentObject private var monitor: DesktopWatcher
    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            Header(Route.desktop.title, L("输入时在本机提醒，确认后再替换。桌面提醒无法阻止原生发送、文件读取或上传。","Review drafts locally and confirm replacements. Alerts cannot block native sends, file reads or uploads."))
            VStack(alignment: .leading, spacing: 17) {
                DraftAccess()
                Divider()
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("为常用应用默认开启提醒","Default alerts for familiar apps")).font(.system(size: 15, weight: .medium))
                        Text(L("安装后自动识别，单独改过的开关始终优先。","Apps are recognized as you install them. Individual choices take priority.")).small()
                    }
                    Spacer()
                    Toggle(L("默认开启输入提醒","Default alerts"), isOn: $monitor.automatic).toggleStyle(.switch).labelsHidden()
                }
            }.panel()
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text(L("这台 Mac 上的应用","Apps on this Mac")).font(.system(size: 18, weight: .semibold))
                    Spacer()
                    Button { w.openFile(monitor.add, extensions: ["app"]) } label: {
                        Label(L("添加其他应用","Add another app"), systemImage: "plus")
                    }.buttonStyle(CTA())
                }
                VStack(spacing: 0) {
                    if monitor.apps.isEmpty {
                        Text(L("支持 WorkBuddy、Cursor、Grok Build、Codex 和 Claude。网页聊天请使用浏览器保护。","Supports WorkBuddy, Cursor, Grok Build, Codex and Claude. Use Browser guard for websites."))
                            .small().frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }
                    ForEach(monitor.apps) { app in
                        if app.id != monitor.apps.first?.id { Divider().padding(.leading, 51) }
                        row(app)
                    }
                }.padding(.horizontal, 10).panel(10)
                Text(L("其他可编辑的多行区域也可能被检查。IDIA 不记录按键，替换前会再次核对应用、输入框和草稿。","Other multiline editors may also be checked. IDIA does not log keystrokes. It verifies the app, field and draft before replacing text.")).small()
            }
            HStack {
                Button { w.route = .gateway } label: { Label(Route.gateway.title, systemImage: Route.gateway.icon) }
                Spacer()
                Button { w.route = .browser } label: { Label(L("Grok、Claude 等网页","Grok, Claude and other sites"), systemImage: "globe") }
                Spacer()
                Button { w.route = .files } label: { Label(L("扫描附件","Scan attachments"), systemImage: "paperclip") }
            }.buttonStyle(.plain).foregroundStyle(Color.iris).padding(.horizontal, 3)
        }
        .onAppear { monitor.refresh() }
    }

    private func row(_ app: TargetApp) -> some View {
        let agent = DesktopAgent(rawValue: app.id)
        let url = agent.flatMap { monitor.discovery.installed[$0] } ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
        return HStack(spacing: 14) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 37, height: 37)
            } else {
                Image(systemName: "app.dashed").font(.title2).foregroundStyle(Color.secondaryInk).frame(width: 37)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).font(.system(size: 15, weight: .medium))
                Text(agent != nil ? L("自动识别","Auto-detected") : L("手动添加","Added manually")).small()
            }
            Spacer()
            Text(url == nil ? L("未找到","Not found") : !app.enabled ? L("已关闭","Off") :
                    monitor.trusted ? L("已开启提醒","Alerts enabled") : L("等待系统授权","Needs permission"))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
            Toggle(app.name, isOn: Binding(get: { app.enabled }, set: { monitor.set(app, enabled: $0) }))
                .toggleStyle(.switch).labelsHidden()
            if agent == nil {
                ToolIcon(icon: "minus.circle", name: L("移除","Remove") + " " + app.name) { monitor.remove(app) }
            }
        }.frame(minHeight: 68)
    }
}
