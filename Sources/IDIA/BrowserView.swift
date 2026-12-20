import SwiftUI
import SafariServices
import IDIACore

struct BrowserView: View {
    @EnvironmentObject var w: Workspace
    @State private var browser = "chrome"
    @State private var preparing = false
    @State private var filesFound = false
    @State private var safariEnabled: Bool?
    @State private var setupFailed = false
    private let safariID = "cc.idia.iora.mac.Safari"
    private let browsers = ["Chrome", "Edge", "Opera", "Firefox", "Safari"]
    private var browserName: String { browsers.first { $0.lowercased() == browser } ?? browser }
    private var location: URL { RuleStore.folder.appendingPathComponent("Browser/" + browser) }
    private var address: String { browser == "firefox" ? "about:debugging#/runtime/this-firefox" : browser + "://extensions/" }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Header(Route.browser.title, L("选择你常用的浏览器，让 IORA 在 Grok、Claude、ChatGPT 等网站检查消息和附件。",
                                          "Choose your browser to check messages and attachments before you share them on Grok, Claude, ChatGPT and other supported sites."))
            Picker(L("浏览器","Browser"), selection: $browser) {
                ForEach(browsers, id: \.self) { Text($0).tag($0.lowercased()) }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large).disabled(preparing)
            VStack(alignment: .leading, spacing: 22) {
                if browser == "safari" {
                    safariSetup
                } else {
                    extensionSetup
                    ConnectionDivider()
                    loadExtension
                }
                ConnectionDivider()
                verifyConnection
            }.panel()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(Color.secondaryInk).padding(.top, 1)
                Text(L("IORA 只能检查已获授权、能识别输入框的网页。确认附件后，网站可能立即上传，请先核对内容。",
                       "IORA needs access to the site and a recognized chat box. Check attachments carefully, as the site may upload them as soon as you approve.")).small()
            }
        }
        .onAppear { inspectSetup() }
        .onChange(of: browser) { _, _ in
            setupFailed = false
            inspectSetup()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !preparing { inspectSetup() }
        }
    }

    private func step<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text("0\(index)").font(.system(size: 14, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.iris).frame(width: 26, height: 22, alignment: .leading).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 11) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var extensionSetup: some View {
        step(1) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    ConnectionTitle(L("准备 \(browserName) 扩展", "Prepare the \(browserName) extension"))
                    if setupFailed {
                        Label(L("准备失败。请确认 IORA 已装好，并允许它访问钥匙串。",
                                "Setup failed. Check that IORA is installed and has Keychain access."),
                              systemImage: "exclamationmark.triangle")
                            .font(.system(size: 13)).foregroundStyle(Color.mauve).fixedSize(horizontal: false, vertical: true)
                    } else if filesFound {
                        Label(L("已找到扩展文件。若刚升级，请点「重新准备」，再到 \(browserName) 中重新加载扩展。",
                                "Extension files found. If you just upgraded, click Prepare again, then reload the extension in \(browserName)."),
                              systemImage: "folder")
                            .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("先将扩展文件保存到这台 Mac，下一步会用到。", "Save the extension files to this Mac for the next step.")).small()
                    }
                }
                Spacer(minLength: 0)
                Button { setup() } label: {
                    HStack(spacing: 7) {
                        if preparing { ProgressView().controlSize(.small) }
                        Text(preparing ? L("准备中", "Preparing…") : filesFound ? L("重新准备", "Prepare again") : L("准备扩展", "Prepare extension"))
                    }
                }.buttonStyle(CTA(primary: !filesFound || setupFailed)).disabled(preparing).fixedSize()
            }
        }
    }

    private var loadExtension: some View {
        step(2) {
            ConnectionTitle(L("在 \(browserName) 中启用 IORA", "Enable IORA in \(browserName)"))
            Text(L("复制下方地址，粘贴到 \(browserName) 地址栏，按回车键。", "Paste this address into the \(browserName) address bar and press Return.")).small()
            copyRow(address, title: L("复制地址", "Copy address"))
            Text(browser == "firefox"
                 ? L("点「临时载入附加组件」，选中扩展文件夹里的 manifest.json。重启 Firefox 后需再做一次。",
                     "Choose Load Temporary Add-on, then select manifest.json in the extension folder. Repeat after restarting Firefox.")
                 : L("打开「开发者模式」，点「加载已解压的扩展程序」，选择上一步准备的文件夹。",
                     "Turn on Developer mode, click Load unpacked and select the folder from step 1.")).small()
            HStack(spacing: 12) {
                Button {
                    if !NSWorkspace.shared.open(location) { w.notice(L("请先准备扩展。", "Prepare the extension first.")) }
                } label: {
                    Label(L("打开扩展文件夹", "Open extension folder"), systemImage: "folder")
                        .padding(.horizontal, 5).frame(minHeight: 30)
                }.disabled(!filesFound).help(location.path)
                Button { w.copy(location.path) } label: {
                    Label(L("复制文件夹路径", "Copy folder path"), systemImage: "doc.on.doc")
                        .padding(.horizontal, 5).frame(minHeight: 30)
                }.help(location.path)
            }.buttonStyle(SurfaceAction(radius: 6)).foregroundStyle(Color.iris)
                .font(.system(size: 13, weight: .medium))
            if filesFound {
                Text(L("找不到文件夹？复制路径，在选择窗口按 ⇧⌘G，再粘贴路径。", "Can’t find the folder? Copy its path, press ⇧⌘G in the file picker and paste the path.")).small()
            }
        }
    }

    private var safariSetup: some View {
        step(1) {
            HStack(spacing: 14) {
                ConnectionTitle(L("在 Safari 中启用 IORA", "Enable IORA in Safari"))
                Spacer(minLength: 0)
                if let enabled = safariEnabled {
                    Label(enabled ? L("扩展已开启", "Extension on") : L("扩展未开启", "Extension off"),
                          systemImage: enabled ? "checkmark.circle" : "minus.circle")
                        .foregroundStyle(enabled ? Color.greenInk : Color.secondaryInk)
                } else {
                    Label(L("请在 Safari 中确认", "Check in Safari"), systemImage: "questionmark.circle")
                        .foregroundStyle(Color.secondaryInk)
                }
            }.font(.system(size: 13, weight: .medium))
            Text(L("打开「扩展」设置，勾选 IORA。选择你常用的聊天网站，并将访问权限设为「允许」。",
                   "In Extensions, turn on IORA. Set website access to Allow for the chat sites you use.")).small()
            Button(L("打开 Safari 扩展设置", "Open Safari extension settings")) {
                SFSafariApplication.showPreferencesForExtension(withIdentifier: safariID) { error in
                    if let error { Task { @MainActor in w.notice(error.localizedDescription) } }
                }
            }.buttonStyle(CTA(primary: true))
            DisclosureGroup(L("Safari 使用说明", "About Safari support")) {
                Text(L("Safari 可能不会显示本地开发版扩展。若列表中没有 IORA，请先用 Mac 版 IORA 检查内容。Safari 的自定义词需单独添加，附件副本不含用于还原原件的数据。",
                       "Safari may hide locally built extensions. If IORA isn’t listed, check your content in the Mac app first. Add custom terms separately in Safari. Attachment copies don’t include recovery data."))
                    .small().frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
        }
    }

    private var verifyConnection: some View {
        step(browser == "safari" ? 2 : 3) {
            ConnectionTitle(L("在聊天网页试一试", "Try it in a chat"))
            Text(L("允许 IORA 访问你使用的聊天网站，刷新网页，再从浏览器工具栏打开 IORA。确认已连接到 Mac，并已找到输入框。",
                   "Allow IORA to access your chat site and reload the page. Open IORA in the browser toolbar to check that your Mac is connected and the chat box is detected.")).small()
            Text(L("把示例邮箱粘贴到空白输入框。看到提示后选「继续拦截」，无需发送。",
                   "Paste this example into an empty chat box. Choose Keep blocked when prompted. You don’t need to send anything.")).small()
            copyRow("alex@example.com", title: L("复制示例", "Copy example"))
        }
    }

    private func copyRow(_ value: String, title: String) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: value).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
            Spacer(minLength: 8)
            Button { w.copy(value) } label: {
                Label(title, systemImage: "doc.on.doc").font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 7).frame(minHeight: 30)
            }.buttonStyle(SurfaceAction(radius: 6)).foregroundStyle(Color.iris).fixedSize()
        }.padding(.leading, 14).padding(.trailing, 7).frame(minHeight: 43)
            .background(Color.inset, in: RoundedRectangle(cornerRadius: 9))
    }

    private func inspectSetup() {
        if browser == "safari" {
            safariEnabled = nil
            SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: safariID) { state, _ in
                let enabled = state?.isEnabled
                Task { @MainActor in safariEnabled = enabled }
            }
        } else {
            filesFound = FileManager.default.fileExists(atPath: location.appendingPathComponent("manifest.json").path)
        }
    }

    private func setup() {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent("Browser/setup.zsh") else {
            setupFailed = true
            return
        }
        preparing = true
        setupFailed = false
        let args = [script.path, browser, tool("idia-host").path]
        Task {
            defer { preparing = false; inspectSetup() }
            do {
                try Recovery.prepareBrowserKey()
                _ = try await Task.detached { try invoke(URL(fileURLWithPath: "/bin/zsh"), args) }.value
                w.notice(L("文件已准备好，请在浏览器中启用或重新加载 IORA。","Files ready. Enable or reload IORA in your browser."))
            } catch {
                setupFailed = true
            }
        }
    }
}
