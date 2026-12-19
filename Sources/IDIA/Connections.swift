import SwiftUI
import SafariServices
import IDIACore

func tool(_ name:String) -> URL {
    (Bundle.main.executableURL ?? Bundle.main.bundleURL).deletingLastPathComponent().appendingPathComponent(name)
}

func invoke(_ binary:URL,_ args:[String],input:Data? = nil, isolatedHome:URL? = nil) throws -> Data {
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

struct ConnectionDivider: View {
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

struct ConnectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension Event {
    var source: String {
        switch method {
        case "inbox": return L("安全文件夹","Safe folders")
        case "Codex", "Claude Code", "Cursor": return method
        case "resources/read": return L("读取资料","Reading content")
        default: break
        }
        switch tool {
        case "idia_redact": return L("文本检查","Text review")
        case "idia_read_file", "idia_case_read": return L("读取文件","File read")
        case "idia_case_edit": return L("编辑文件","File edit")
        default: return direction == "response" ? L("AI 返回的内容","AI response") : L("AI 操作","AI action")
        }
    }
    var summary: String {
        let result: String
        switch decision {
        case "sanitize": result = L("已隐藏 \(count) 处敏感信息","Redacted \(count) sensitive items")
        case "allow": result = L("已允许","Allowed")
        case "ask": result = L("已请求确认","Confirmation requested")
        case "deny": result = count > 0 ? L("已拦截，发现 \(count) 处敏感信息","Blocked · \(count) sensitive items") : L("已拦截","Blocked")
        case "error": result = L("检查未完成","Check incomplete")
        default: result = L("结果未知","Outcome unknown")
        }
        return source + "  ·  " + result
    }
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
    @State private var settingsOpen = false
    @State private var showAdvanced = false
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
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 16) {
                Header(Route.gateway.title, L("在本机检查敏感信息，照常使用你的 AI 应用。","IDIA checks for sensitive details locally as you use your AI apps."))
                Button { showAdvanced = false; settingsOpen = true } label: {
                    Label(L("防护设置","Protection settings"), systemImage: "slider.horizontal.3")
                }.buttonStyle(CTA()).fixedSize()
            }
            Picker(L("防护页面","Protection view"), selection: $section) {
                Text(L("概览","Overview")).tag(0)
                Text(L("安全文件夹","Safe folders")).tag(1)
                Text(L("防护记录","Activity")).tag(2)
            }.pickerStyle(.segmented).controlSize(.large).labelsHidden().frame(maxWidth: 402)
            FolderApprovals()
            switch section {
            case 1: SafeFolders()
            case 2: friendlyActivity
            default:
                if !folders.error.isEmpty {
                    Button { section = 1 } label: {
                        Label(folders.error, systemImage: "exclamationmark.triangle").foregroundStyle(Color.mauve)
                    }.buttonStyle(.plain)
                }
                if let latestMatch, w.guardHit != 0 { receipt(latestMatch) }
                AutomaticProtection(openOptions: { showAdvanced = false; settingsOpen = true })
                if let latestMatch, w.guardHit == 0 { receipt(latestMatch) }
            }
        }
        .sheet(isPresented: $settingsOpen) { preferences }
        .onAppear { refresh() }
        .onChange(of: w.guardHit) { _, _ in section = 0; refresh() }
        .onChange(of: section) { _, _ in refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if section != 1 || settingsOpen { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private var preferences: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("防护设置","Protection settings")).font(.system(size: 21, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("完成","Done")) { settingsOpen = false }.buttonStyle(CTA()).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 26).padding(.vertical, 18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    PrivacyRules { settingsOpen = false; w.route = .tags }
                    Text(L("上述规则用于安全文件夹和经过 IDIA 的工具。发送前检查发现敏感信息时会阻止提交。输入提醒只会提醒你。","These choices apply to safe folders and tools routed through IDIA. Pre-submit checks block sensitive content. Draft alerts only notify you.")).small()
                    Divider()
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        advanced.padding(.top, 16)
                    } label: {
                        Text(L("高级设置","Advanced")).font(.system(size: 15, weight: .medium))
                    }
                }.padding(26)
            }
        }.frame(width: 756, height: 550).foregroundStyle(Color.ink).background(Color.canvas)
    }

    private func receipt(_ event: Event) -> some View {
        Button { section = 2 } label: {
            HStack(spacing: 14) {
                resultIcon(event)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("最近一次防护","Last protection event")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk)
                    Text(event.summary).font(.system(size: 15, weight: .medium))
                }
                Spacer(minLength: 8)
                Text(event.localTime).font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk)
            }.padding(.horizontal, 3).frame(minHeight: 63).contentShape(Rectangle())
        }.buttonStyle(SurfaceAction()).accessibilityHint(L("查看防护记录","View activity"))
    }

    private func resultIcon(_ event: Event) -> some View {
        let style = event.outcome
        return Image(systemName: style.icon).font(.system(size: 16, weight: .medium)).foregroundStyle(style.tone)
            .frame(width: 37, height: 37).background(style.tone.opacity(0.11), in: Circle()).accessibilityHidden(true)
    }

    private var friendlyActivity: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ConnectionTitle(L("最近的检查","Recent checks"))
                Spacer()
                Button { refresh() } label: { Label(L("刷新","Refresh"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(Color.iris)
            }
            let visible = events.filter { !["initialize", "ping", "server/discover"].contains($0.method) }
            if visible.isEmpty {
                Text(L("还没有检查记录。文件和已连接应用的检查结果会显示在这里。","No checks yet. Results for files and connected apps will appear here.")).small().padding(.vertical, 16)
            } else {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, event in
                    Divider()
                    HStack(spacing: 13) {
                        resultIcon(event)
                        Text(event.summary).font(.system(size: 14, weight: .medium))
                        Spacer(minLength: 4)
                        Text(event.localTime).font(.system(size: 12.5)).foregroundStyle(Color.secondaryInk)
                    }.frame(minHeight: 43).accessibilityElement(children: .combine)
                }
            }
            Text(L("记录保存在本机，不含正文。输入提醒不会留下记录。","Activity stays on this Mac without the original text. Draft alerts are not logged.")).small()
        }.panel()
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 24) {
            diagnostics
            ProjectChecks()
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
                ConnectionTitle(L("技术记录","Technical log"))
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
