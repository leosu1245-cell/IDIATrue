import SwiftUI
import SafariServices
import IDIACore

private func tool(_ name:String) -> URL {
    (Bundle.main.executableURL ?? Bundle.main.bundleURL).deletingLastPathComponent().appendingPathComponent(name)
}

private func invoke(_ binary:URL,_ args:[String],input:Data? = nil, isolatedHome:URL? = nil) throws -> Data {
    let child = Process(), output = Pipe(), pipe = Pipe()
    child.executableURL = binary
    child.arguments = args
    if let isolatedHome {
        child.environment = ProcessInfo.processInfo.environment.merging(["HOME":isolatedHome.path,"CFFIXED_USER_HOME":isolatedHome.path]) { _, new in new }
    }
    child.standardOutput = output
    child.standardError = FileHandle.nullDevice
    child.standardInput = pipe
    try child.run()
    DispatchQueue.global().asyncAfter(deadline:.now()+12) { if child.isRunning { child.terminate() } }
    if let input { try pipe.fileHandleForWriting.write(contentsOf:input) }
    try pipe.fileHandleForWriting.close()
    let response = try output.fileHandleForReading.readToEnd() ?? Data()
    child.waitUntilExit()
    guard child.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    return response
}

private struct Event: Decodable {
    let timestamp:String, method:String, tool:String, decision:String, direction:String
    let count:Int
}

private struct ConnectionDivider: View {
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

private struct ConnectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension Event {
    var localTime: String {
        guard let date = ISO8601DateFormatter().date(from: timestamp) else { return "—" }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .autoupdatingCurrent
        format.dateFormat = "MM/dd  HH:mm:ss"
        return format.string(from: date)
    }
    var outcome: (title: String, icon: String, tone: Color) {
        switch decision {
        case "allow": return (L("放行","Allowed"), "checkmark", .greenInk)
        case "sanitize": return (L("已脱敏","Redacted"), "eye.slash", .iris)
        case "ask": return (L("请求确认","Approval"), "hand.raised", .ink)
        case "deny": return (L("已拦截","Blocked"), "nosign", .mauve)
        case "error": return (L("失败","Failed"), "exclamationmark.triangle", .mauve)
        default: return (L("未知","Unknown"), "questionmark", .secondaryInk)
        }
    }
}

struct GatewayView: View {
    @EnvironmentObject var w: Workspace
    @EnvironmentObject private var folders: AgentFolders
    @State private var section = 0
    @State private var latestMatch: Event?
    @State private var customize = false
    @AppStorage("mcpRoot") var root = ""
    @AppStorage("mcpType") var mode = 0
    @AppStorage("mcpAskFiles") var confirm = true
    @AppStorage("mcpAudit") var audit = true
    @AppStorage("mcpServer") var server = ""
    @AppStorage("mcpAllow") var allow = ""
    @AppStorage("mcpAsk") var ask = ""
    @State private var argsText = ""
    @State private var result = ""
    @State private var failed = false
    @State private var testing = false
    @State private var events = [Event]()
    @State private var expanded = false
    private var executable:URL { tool("idia-mcp") }
    private var log:URL { RuleStore.folder.appendingPathComponent("gateway.jsonl") }
    private var arguments:[String] {
        var args = audit ? ["--audit",log.path] : []
        if mode == 0 && !root.isEmpty {
            args += ["--root",root]
            if confirm { args += ["--allow","idia_redact","--ask","idia_read_file"] }
        }
        if mode == 1 {
            if !allow.isEmpty { args += ["--allow",allow] }
            if !ask.isEmpty { args += ["--ask",ask] }
            args += ["--",server] + argsText.split(separator:"\n").map(String.init)
        }
        return args
    }
    private var config:String {
        let contents = ["mcpServers":["idia":["command":executable.path,"args":arguments] as [String:Any]]]
        guard let bytes = try? JSONSerialization.data(withJSONObject:contents,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]) else { return "" }
        return String(decoding:bytes,as:UTF8.self)
    }
    private var validation: String? {
        if mode == 0 {
            return root == "/" ? L("请选择单独的共享文件夹。","Choose a dedicated folder instead of the drive root.") : nil
        }
        guard !server.isEmpty else { return L("选择一个本机可执行程序。","Choose a local executable.") }
        guard server.hasPrefix("/"), server != "/" else {
            return L("服务程序需要绝对路径。","Enter an absolute path for the server.")
        }
        guard !allow.isEmpty || !ask.isEmpty else {
            return L("至少指定一个可用工具。","Specify at least one tool to expose.")
        }
        let names = [allow, ask].filter { !$0.isEmpty }.flatMap { $0.components(separatedBy: ",") }
        guard names.allSatisfy({ $0.trimmingCharacters(in: .whitespaces)
            .range(of: #"\A[A-Za-z0-9_.-]{1,128}\z"#, options: .regularExpression) != nil }) else {
            return L("工具名只能包含字母、数字、点、横线和下划线。","Use letters, numbers, periods, hyphens and underscores in tool names.")
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Header(Route.gateway.title, L("内置规则在本机识别电话、邮箱、证件号和密钥等信息。无需编写专用提示词。","Built-in checks detect phone numbers, emails, IDs and credentials locally. No special prompt needed."))
            Picker(L("防护页面","Protection view"), selection: $section) {
                Text(L("自动防护","Automatic protection")).tag(0)
                Text(L("接入与文件夹","Connections")).tag(1)
                Text(L("高级设置","Advanced")).tag(2)
            }.pickerStyle(.segmented).controlSize(.large).labelsHidden().frame(maxWidth: 520)
            FolderApprovals()
            switch section {
            case 1: AgentConnections(section: $section)
            case 2: advanced
            default:
                if let latestMatch { receipt(latestMatch) }
                AutomaticProtection()
                DisclosureGroup(isExpanded: $customize) {
                    PrivacyRules(section: $section).padding(.top, 12)
                } label: {
                    Text(L("自定义文件与工具规则","Customize file and tool rules")).font(.system(size: 14, weight: .medium))
                }.padding(.horizontal, 4)
                activity
            }
        }
        .onAppear { refresh() }
        .onChange(of: w.guardHit) { _, _ in section = 0; refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if section == 0 { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func receipt(_ event: Event) -> some View {
        let style = event.outcome
        return HStack(spacing: 16) {
            Image(systemName: style.icon).font(.system(size: 22, weight: .medium)).foregroundStyle(style.tone)
                .frame(width: 47, height: 47).background(style.tone.opacity(0.1), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(L("最近一次命中","Latest match")).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
                Text(verbatim: event.tool.isEmpty ? event.method : event.tool).font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 5) {
                Text(style.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(style.tone)
                Text(event.localTime).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.secondaryInk)
            }.fixedSize()
            Divider().frame(height: 35)
            Text(String(event.count)).font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(style.tone)
                .accessibilityLabel(L("命中 \(event.count) 处","\(event.count) matches"))
        }.panel(18).accessibilityElement(children: .combine)
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 24) {
            diagnostics
            VStack(alignment: .leading, spacing: 19) {
                HStack(spacing: 16) {
                    ConnectionTitle(L("接入方式","Connection"))
                    Spacer()
                    Picker(L("接入方式","Connection"), selection: $mode) {
                        Text(L("本地工具","Local tools")).tag(0)
                        Text(L("代理外部服务","Proxy a server")).tag(1)
                    }.pickerStyle(.segmented).labelsHidden().controlSize(.large).frame(width: 296)
                }
                if mode == 0 { localSettings } else { proxySettings }
                ConnectionDivider()
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("本机审计日志","Local audit log")).font(.system(size: 14, weight: .medium))
                        Text(L("只记录时间、调用方向、工具、决定与命中数。","Stores time, direction, method, tool, decision and match count.")).small()
                    }
                    Spacer(minLength: 0)
                    Toggle(L("本机审计日志","Local audit log"), isOn: $audit).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                configuration
            }.panel()
            activity
        }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                Label("Agent", systemImage: "person.crop.circle")
                connectionLine
                Label("IDIA", systemImage: "checkmark.shield.fill").foregroundStyle(Color.iris)
                connectionLine
                Label(mode == 0 ? L("本地工具","Local tools") : L("外部服务","MCP server"),
                      systemImage: mode == 0 ? "folder" : "server.rack")
                Spacer(minLength: 12)
                Button { check() } label: {
                    HStack(spacing: 7) {
                        if testing { ProgressView().controlSize(.small) }
                        else { Image(systemName: "play.fill").font(.system(size: 10)) }
                        Text(testing ? L("正在自检","Testing…") : L("运行本地自检","Run local test"))
                    }
                }.buttonStyle(CTA()).disabled(testing).fixedSize()
            }.font(.system(size: 15, weight: .medium)).labelStyle(.titleAndIcon)
            if result.isEmpty {
                Text(L("自检使用临时样本，测试文本和文件脱敏、目录越界拦截。","The local test checks text and file redaction and blocks an out-of-scope read using temporary samples.")).small()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label(failed ? L("自检失败","Local test failed") : L("3 项自检通过，已拦截越界读取","All 3 checks passed, including out-of-scope blocking"),
                          systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(failed ? Color.mauve : Color.greenInk)
                    Text(result).font(.system(size: 12, design: failed ? .default : .monospaced))
                        .foregroundStyle(Color.secondaryInk).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private var connectionLine: some View {
        HStack(spacing: 0) {
            Image(systemName: "chevron.left")
            Rectangle().frame(height: 1)
            Image(systemName: "chevron.right")
        }.font(.system(size: 8, weight: .medium)).foregroundStyle(Color.secondaryInk.opacity(0.65))
            .frame(minWidth: 24, idealWidth: 56, maxWidth: 85).accessibilityHidden(true)
    }

    private var localSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: root.isEmpty ? "text.alignleft" : "folder")
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(Color.iris).frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text(root.isEmpty ? L("仅文本脱敏","Text redaction only") : L("文本脱敏与只读文件夹","Text redaction and read-only access"))
                        .font(.system(size: 14, weight: .medium))
                    if root.isEmpty {
                        Text(L("可选一个文件夹，仅读取其中不超过 1 MiB 的 UTF-8 文件。","Optionally share one folder of UTF-8 files up to 1 MiB each.")).small()
                    } else {
                        Text(verbatim: root).lineLimit(1).truncationMode(.middle).help(root)
                            .font(.system(size: 13, design: .monospaced)).foregroundStyle(Color.secondaryInk).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 0)
                if !root.isEmpty {
                    Button(L("移除","Remove")) { root = "" }.buttonStyle(.link).fixedSize()
                }
                Button(root.isEmpty ? L("选择文件夹","Choose folder") : L("更改文件夹","Change folder")) {
                    w.openFile({ root = $0.resolvingSymlinksInPath().path }, directory: true)
                }.buttonStyle(CTA()).fixedSize()
            }
            if !root.isEmpty {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("读取前逐次确认","Ask before each read")).font(.system(size: 14, weight: .medium))
                        Text(L("仅限 1 MiB 以内的 UTF-8 文件，内容脱敏后才返回。","Only UTF-8 files up to 1 MiB are read. Results are redacted locally.")).small()
                    }
                    Spacer()
                    Toggle(L("读取前逐次确认","Ask before each read"), isOn: $confirm)
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
        }
    }

    private var proxySettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("仅运行信任的 stdio 服务。外部进程保留其系统权限，未列出的工具会被阻止。","Use trusted stdio servers only. They retain their system permissions. Unlisted tools are blocked.")).small()
            VStack(alignment: .leading, spacing: 6) {
                fieldLabel(L("服务程序","Server executable"))
                HStack(spacing: 10) {
                    TextField(L("程序的绝对路径","Absolute executable path"), text: $server)
                    Button(L("浏览","Browse")) { w.openFile({ server = $0.path }, extensions: []) }
                        .buttonStyle(CTA()).fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                fieldLabel(L("启动参数","Arguments"))
                TextField(L("每行一个参数，请勿填写密钥。","One per line. Leave out credentials."), text: $argsText, axis: .vertical)
                    .lineLimit(2...6)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    fieldLabel(L("脱敏后转发","Redact and forward"))
                    TextField(L("工具名，用逗号分隔","Comma-separated tool names"), text: $allow)
                        .accessibilityLabel(L("脱敏后转发的工具","Tools to redact and forward"))
                }
                VStack(alignment: .leading, spacing: 7) {
                    fieldLabel(L("逐次确认","Ask each time"))
                    TextField(L("工具名，用逗号分隔","Comma-separated tool names"), text: $ask)
                        .accessibilityLabel(L("每次需确认的工具","Tools requiring approval"))
                }
            }
        }.textFieldStyle(.roundedBorder).controlSize(.large)
    }

    private func fieldLabel(_ name: String) -> some View {
        Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 11) {
            ConnectionDivider().padding(.bottom, 5)
            HStack(spacing: 20) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 11)
                        Text(expanded ? L("收起 MCP 配置","Hide MCP config") : L("查看 MCP 配置","View MCP config"))
                    }.frame(minHeight: 34).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Color.iris).font(.system(size: 13, weight: .medium))
                Spacer()
                Button {
                    do { try prepare(); w.copy(config) } catch { w.notice(error.localizedDescription) }
                } label: {
                    Label(L("复制 MCP 配置","Copy MCP config"), systemImage: "doc.on.doc")
                }.buttonStyle(CTA(primary: true)).disabled(validation != nil).fixedSize()
            }
            if expanded {
                Text(verbatim: config).font(.system(size: 12, design: .monospaced)).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(15).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.canvas, in: RoundedRectangle(cornerRadius: 8))
            }
            if let validation {
                Label(validation, systemImage: "info.circle").font(.system(size: 13)).foregroundStyle(Color.mauve)
            } else {
                Text(L("将配置加入客户端，移除同一服务的直连并重新连接。修改后请重新复制。","Update your client with this config, remove direct access to the same server and reconnect after any change.")).small()
            }
        }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ConnectionTitle(L("防护记录","Protection activity"))
                Spacer()
                Button { refresh() } label: { Label(L("刷新","Refresh"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(Color.iris).frame(minHeight: 32)
            }.padding(.bottom, 10)
            if events.isEmpty {
                ConnectionDivider()
                Text(L("还没有工具、文件或提交检查记录。接入后正常发起任务即可。桌面输入提醒不写入此记录。","No tool, file or submission events yet. Use your connected agent normally. Draft alerts are not logged here."))
                    .small().padding(.vertical, 16)
            } else {
                HStack(spacing: 14) {
                    Text(L("本地时间","Local time")).frame(width: 126, alignment: .leading)
                    Text(L("方向","Direction")).frame(width: 94, alignment: .leading)
                    Text(L("工具或方法","Tool or method")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L("处理结果","Decision")).frame(width: 112, alignment: .leading)
                    Text(L("命中数","Matches")).frame(width: 68, alignment: .trailing)
                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk).padding(.vertical, 10)
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    ConnectionDivider()
                    activityRow(event)
                }
            }
        }
    }

    private func activityRow(_ event: Event) -> some View {
        let request = event.direction == "request"
        let outcome = event.outcome
        return HStack(spacing: 14) {
            Text(event.localTime).font(.system(size: 12, design: .monospaced)).frame(width: 126, alignment: .leading)
            Label(request ? L("请求","Request") : L("响应","Response"), systemImage: request ? "arrow.up.right" : "arrow.down.left")
                .frame(width: 94, alignment: .leading).foregroundStyle(Color.secondaryInk)
            Text(verbatim: event.tool.isEmpty ? event.method : event.tool).font(.system(size: 13, design: .monospaced))
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                .help(event.tool.isEmpty ? event.method : event.tool)
            Label(outcome.title, systemImage: outcome.icon).frame(width: 112, alignment: .leading).foregroundStyle(outcome.tone)
            Text("\(event.count)").monospacedDigit().frame(width: 68, alignment: .trailing)
        }.font(.system(size: 13)).frame(minHeight: 42).accessibilityElement(children: .combine)
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at:RuleStore.folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    }
    func refresh() {
        guard let file = try? FileHandle(forReadingFrom:log) else { events = []; latestMatch = nil; return }
        defer { try? file.close() }
        let end = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset:end > 32768 ? end-32768 : 0)
        let lines = (try? file.read(upToCount:32768)) ?? Data()
        let recent = lines.split(separator:10).reversed().compactMap { try? JSONDecoder().decode(Event.self,from:Data($0)) }
        events = Array(recent.filter { !["tools/list", "resources/list"].contains($0.method) }.prefix(12))
        latestMatch = recent.first { $0.count > 0 }
    }
    func check() {
        testing = true
        failed = false
        result = ""
        let exe = executable
        Task {
            defer { testing = false; refresh() }
            do {
                try prepare()
                let reply = try await Task.detached {
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IDIA-check-" + UUID().uuidString)
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                    defer { try? FileManager.default.removeItem(at:folder) }
                    try Data("Phone 13800138000".utf8).write(to:folder.appendingPathComponent("demo.txt"),options:.withoutOverwriting)
                    let wire = """
                    {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","clientInfo":{"name":"IDIA","version":"2"},"capabilities":{}}}
                    {"jsonrpc":"2.0","method":"notifications/initialized"}
                    {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"idia_redact","arguments":{"text":"Contact alex@example.com."}}}
                    {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"idia_read_file","arguments":{"path":"demo.txt"}}}
                    {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"idia_read_file","arguments":{"path":"../outside.txt"}}}

                    """
                    let data = try invoke(exe,["--root",folder.path],input:Data(wire.utf8),isolatedHome:folder)
                    let frames = try data.split(separator:10).compactMap { try JSONSerialization.jsonObject(with:Data($0)) as? [String:Any] }
                    func response(_ id:Int) -> String? {
                        guard let message = frames.first(where:{ $0["id"] as? Int == id }), let answer = message["result"] as? [String:Any],
                              let parts = answer["content"] as? [[String:Any]] else { return nil }
                        return parts.first?["text"] as? String
                    }
                    guard let text = response(2), !text.contains("alex@example.com"), text.contains("[EMAIL_"),
                          let file = response(3), !file.contains("13800138000"), file.contains("[PHONE_"),
                          let denied = frames.first(where:{ $0["id"] as? Int == 4 })?["error"] as? [String:Any],
                          denied["code"] as? Int == -33001 else { throw VaultError.invalid }
                    return text + "  ·  " + file
                }.value
                result = reply
            } catch {
                failed = true
                result = L("请检查网关程序、日志目录和标签规则后重试。","Check the gateway executable, log directory and custom rules, then retry.")
            }
        }
    }
}

struct BrowserView: View {
    @EnvironmentObject var w: Workspace
    @State private var browser = "chrome"
    @State private var preparing = false
    @State private var filesFound = false
    @State private var safariEnabled: Bool?
    @State private var setupFailed = false
    private let safariID = "cc.idia.iora.mac.Safari"
    private let browsers = ["Chrome", "Edge", "Opera", "Firefox", "Safari"]
    private var location: URL { RuleStore.folder.appendingPathComponent("Browser/" + browser) }
    private var address: String { browser == "firefox" ? "about:debugging#/runtime/this-firefox" : browser + "://extensions/" }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Header(Route.browser.title, L("在 Grok、Claude、ChatGPT 等已授权网页，检查发送、粘贴、拖放和附件操作。","Review sends, pastes, drops and attachments on authorized sites like Grok, Claude and ChatGPT."))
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
                Text(L("连接成功只说明本机通信可用。不同网站的编辑器和权限会影响拦截。确认附件后，网站可能立即上传文件，请先核对脱敏结果。",
                       "A successful check confirms local communication. Site permissions and editors affect coverage. Review attachments before approving them, as upload may start immediately.")).small()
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
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    ConnectionTitle(L("准备浏览器扩展","Prepare the extension"))
                    Text(L("注册本机通信程序并生成恢复公钥。私钥留在 IDIA，浏览器无法解密备份。",
                           "Register the local host and prepare a recovery public key. The browser cannot decrypt backups.")).small()
                }
                Spacer(minLength: 0)
                Button { setup() } label: {
                    HStack(spacing: 7) {
                        if preparing { ProgressView().controlSize(.small) }
                        Text(preparing ? L("准备中","Preparing…") : filesFound ? L("重新准备","Prepare again") : L("准备扩展","Set up extension"))
                    }
                }.buttonStyle(CTA(primary: !filesFound)).disabled(preparing).fixedSize()
            }
            if setupFailed {
                Label(L("准备失败，请检查应用位置和钥匙串权限后重试。","Setup failed. Check the app location and Keychain access, then retry."),
                      systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13)).foregroundStyle(Color.mauve)
            } else if filesFound {
                Label(L("已找到扩展文件，请在浏览器中加载。","Extension files found. Load them in your browser."),
                      systemImage: "checkmark.circle").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.greenInk)
            }
            HStack(spacing: 15) {
                Button {
                    if !NSWorkspace.shared.open(location) { w.notice(L("请先准备扩展。","Set up the extension first.")) }
                } label: { Label(L("显示文件夹","Show folder"), systemImage: "folder") }
                    .buttonStyle(.plain).foregroundStyle(Color.iris).disabled(!filesFound).help(location.path)
                Button { w.copy(location.path) } label: { Label(L("复制路径","Copy path"), systemImage: "doc.on.doc") }
                    .buttonStyle(.plain).foregroundStyle(Color.iris).help(location.path)
            }.font(.system(size: 13, weight: .medium)).frame(minHeight: 25)
        }
    }

    private var loadExtension: some View {
        step(2) {
            ConnectionTitle(L("在浏览器中加载","Load in the browser"))
            Text(browser == "firefox"
                 ? L("打开下方地址，选择「临时载入附加组件」，再选中扩展目录里的 manifest.json。每次重启 Firefox 后需要重新加载。",
                     "Open this address, choose Load Temporary Add-on and select manifest.json in the extension folder. Repeat after restarting Firefox.")
                 : L("打开下方地址，启用开发者模式，选择「加载已解压的扩展程序」，再选中上一步的文件夹。",
                     "Open this address, enable Developer mode, choose Load unpacked and select the folder from step 1.")).small()
            HStack(spacing: 12) {
                Text(verbatim: address).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                Spacer(minLength: 8)
                Button { w.copy(address) } label: {
                    Label(L("复制地址","Copy address"), systemImage: "doc.on.doc").font(.system(size: 13, weight: .medium))
                }.buttonStyle(.plain).foregroundStyle(Color.iris).fixedSize()
            }.padding(.horizontal, 14).frame(minHeight: 43)
                .background(Color.canvas, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var safariSetup: some View {
        step(1) {
            HStack(spacing: 18) {
                ConnectionTitle(L("启用 Safari 扩展","Enable the Safari extension"))
                Spacer(minLength: 0)
                if let enabled = safariEnabled {
                    Label(enabled ? L("已启用","Enabled") : L("未启用","Disabled"),
                          systemImage: enabled ? "checkmark.circle" : "minus.circle")
                        .foregroundStyle(enabled ? Color.greenInk : Color.secondaryInk)
                        .font(.system(size: 13, weight: .medium))
                }
            }
            Text(L("在 Safari 的「扩展」中启用 IDIA by IORA，并允许访问要保护的网站。本机开发签名可能限制扩展加载。",
                   "Enable IDIA by IORA in Safari Extensions and grant access to the sites you use. A local development signature may limit loading.")).small()
            Button(L("打开 Safari 扩展设置","Open Safari extension settings")) {
                SFSafariApplication.showPreferencesForExtension(withIdentifier: safariID) { error in
                    if let error { Task { @MainActor in w.notice(error.localizedDescription) } }
                }
            }.buttonStyle(CTA(primary: true))
            Text(L("Safari 使用独立词库，附件不包含加密恢复数据。","Safari uses a separate rule store. Its attachments omit encrypted recovery data.")).small()
        }
    }

    private var verifyConnection: some View {
        step(browser == "safari" ? 2 : 3) {
            ConnectionTitle(L("检查连接","Check the connection"))
            Text(L("在浏览器工具栏打开 IDIA，点击「检查连接」。刷新聊天页面后，用虚构邮箱测试草稿审查。",
                   "Open IDIA in the browser toolbar and choose Check connection. Reload the chat page and test a draft with a fictional email.")).small()
            HStack(spacing: 16) {
                Text(verbatim: "alex@example.com").font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                Button { w.copy("alex@example.com") } label: {
                    Label(L("复制示例","Copy sample"), systemImage: "doc.on.doc")
                }.buttonStyle(.plain).foregroundStyle(Color.iris).font(.system(size: 13, weight: .medium))
            }.frame(minHeight: 24)
        }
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
                w.notice(L("已准备完成，请在浏览器中加载扩展。","Files prepared. Load the extension in your browser."))
            } catch {
                setupFailed = true
                w.notice(error.localizedDescription)
            }
        }
    }
}
