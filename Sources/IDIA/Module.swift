import SwiftUI
import IDIACore
import IDIAFiles
import CryptoKit

@main struct IDIAApp: App {
    @StateObject private var work = Workspace()
    @StateObject private var desktop = DesktopWatcher()
    @StateObject private var folders = AgentFolders()
    @AppStorage("theme") private var theme = "night"
    @AppStorage("language") private var language = "zh-Hans"
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("IDIA by IORA",id:"workspace") {
            Shell().environmentObject(work).environmentObject(desktop).environmentObject(folders).id(language)
                .preferredColorScheme(theme == "night" ? .dark : theme == "day" ? .light : nil)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps:true)

                    desktop.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desktop.refresh() }
                .onOpenURL { url in
                    guard url.absoluteString == "idia-iora://agent-guard" else { return }
                    showGuard()
                }
                .onChange(of: folders.attention) { _, _ in showGuard() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in work.preview.clear() }
                .onDisappear { work.lock() }
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1170,height:818)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Button(L("扫描文件…","Scan file…")) { show(.files); work.openFile(work.scan) }.keyboardShortcut("o")
                    Button(L("清空并锁定","Clear and lock")) { show(work.route); work.confirmLock = true }.keyboardShortcut("l",modifiers:[.command,.shift])
                }
                CommandMenu(L("前往","Go")) {
                    Button(L("快速前往…","Quick switcher…")) { show(work.route); work.searchOpen = true }.keyboardShortcut("k")
                    Divider()
                    ForEach(Route.allCases) { item in
                        Button(item.title) { show(item) }
                            .keyboardShortcut(KeyEquivalent(Character(String(item.id+1))),modifiers:.command)
                    }
                }
                CommandGroup(replacing:.appSettings) { Button(L("偏好设置…","Preferences…")) { show(.settings) }.keyboardShortcut(",") }
                CommandGroup(replacing:.help) { Button(L("交互指南","Guided demo")) { show(work.route); work.tour = true } }
            }
        MenuBarExtra("IDIA", systemImage:"checkmark.shield") {
            Button(L("打开 IDIA","Open IDIA")) { show(.home) }
            Button(L("粘贴并检查","Paste and scan")) { show(.text); work.pasteDraft() }
            Button(L("扫描文件…","Scan file…")) { show(.files); work.openFile(work.scan) }
            Button(Route.gateway.title) { show(.gateway) }
            Divider()
            Button(L("退出 IDIA","Quit IDIA")) { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
    private func showGuard() {
        work.guardHit += 1
        show(.gateway)
        NSApp.windows.first(where: { $0.identifier?.rawValue == "workspace" })?.makeKeyAndOrderFront(nil)
    }
    private func show(_ route:Route) {
        work.route = route
        openWindow(id:"workspace")
        NSApp.activate(ignoringOtherApps:true)
    }
}

struct Tour: View {
    @Environment(\.dismiss) var dismiss
    @State private var step = 0
    @State private var tagged = false
    @State private var decoded = false
    @State private var content = "Alex Chen  ·  alex@example.com"
    @State private var encrypted:Data?
    @State private var key = SymmetricKey(size:.bits256)
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var failed = false
    private var title:String {
        [L("试试 IDIA","Try IDIA"),L("选择保护范围","Choose what to protect"),
         L("检查文件副本","Review a copy"),L("还原联系人","Restore the contact")][step]
    }
    private var detail:String {
        [L("用一条虚构的联系人信息，体验从脱敏到还原的全过程。演示只在内存中运行。","Follow a fictional contact from redaction to restoration. This demo runs in memory."),
         L("已自动隐藏邮箱。打开临时标签，也能隐藏联系人姓名。","The email is hidden. Enable a temporary tag to protect the name too."),
         L("扫描示例文档，查看将要分享的内容。原文件保持不变。","Scan the sample file to review what you will share. Your original stays intact."),
         L("解密随副本保存的恢复数据。实际使用中，密钥保存在本机钥匙串。","Decrypt the recovery data stored with the copy. In regular use, keys stay in your Mac’s Keychain.")][step]
    }
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            HStack(spacing:16) {
                Brand()
                Spacer()
                Text("0\(step+1) / 04").font(.system(size:12,weight:.medium,design:.rounded))
                    .monospacedDigit().foregroundStyle(Color.secondaryInk)
                ToolIcon(icon:"xmark",name:L("关闭指南","Close tour"),size:13) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:6) {
                ForEach(0..<4) { i in Capsule().fill(i <= step ? Color.iris:Color.hairline).frame(height:3) }
            }.accessibilityHidden(true)
            HStack(spacing:2) {
                Header(title,detail)
                StudioShield().frame(width:174,height:116)
            }
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Label(step < 2 ? L("虚构联系人","Sample contact"):"Sample.txt",systemImage:step < 2 ? "person.crop.circle":"doc.text")
                        .font(.system(size:13,weight:.medium)).foregroundStyle(Color.secondaryInk)
                    Spacer()
                    if decoded || (encrypted != nil && step == 2) {
                        Label(decoded ? L("已还原","Restored"):L("副本已就绪","Copy ready"),systemImage:"checkmark.circle.fill")
                            .foregroundStyle(Color.greenInk).font(.system(size:12,weight:.medium))
                    }
                }
                Text(content).font(.system(size:15,weight:.medium,design:.monospaced))
                    .lineLimit(4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                if step == 1 {
                    Toggle(L("临时标签 · Alex Chen","Temporary tag · Alex Chen"),isOn:$tagged)
                        .toggleStyle(.switch).controlSize(.small).onChange(of:tagged) { _,_ in update() }
                }
                if failed { Text(L("演示未完成，请重试。","The demo could not finish. Please retry.")).foregroundStyle(Color.mauve) }
            }.frame(maxWidth:.infinity,minHeight:92,alignment:.leading).panel()
            HStack {
                if step > 0 {
                    Button { back() } label:{ Label(L("上一步","Back"),systemImage:"chevron.left") }.buttonStyle(CTA())
                }
                Spacer()
                Button { advance() } label:{
                    HStack(spacing:16) {
                        Text(actionName)
                        Image(systemName:decoded ? "checkmark":"arrow.right").font(.system(size:12,weight:.semibold))
                    }
                }.buttonStyle(CTA(primary:true)).keyboardShortcut(.defaultAction)
            }
        }.padding(30).frame(width:602).foregroundStyle(Color.ink).background(Color.canvas)
            .animation(reduced ? nil:.easeInOut(duration:0.16),value:step)
    }
    private var actionName:String {
        switch step {
        case 0: return L("开始检查","Start review")
        case 1: return L("继续","Continue")
        case 2: return encrypted == nil ? L("扫描示例文件","Scan sample file"):L("查看还原步骤","Continue to restore")
        default: return decoded ? L("完成","Done"):L("解密副本","Decrypt copy")
        }
    }
    private func advance() {
        failed = false
        switch step {
        case 0: update(); step = 1
        case 1: content = "Alex Chen  ·  alex@example.com"; encrypted = nil; step = 2
        case 2:
            if encrypted == nil { process(); failed = encrypted == nil }
            else { step = 3 }
        default:
            if decoded { dismiss() }
            else if let encrypted, let r = try? Recovery.open(encrypted,key:key) {
                content = String(decoding:r.original,as:UTF8.self); decoded = true
            } else { failed = true }
        }
    }
    private func back() {
        failed = false
        decoded = false
        encrypted = nil
        step = max(0,step-1)
        if step == 1 { update() } else { content = "Alex Chen  ·  alex@example.com" }
    }
    func update() {
        let input = "Alex Chen  ·  alex@example.com"
        content = redact(input,findings:ScannerEngine(terms:tagged ? ["Alex Chen"]:[]).scan(input))
    }
    func process() {
        let source = Data("Alex Chen  ·  alex@example.com".utf8)
        guard let file = try? DocumentEngine.scan(data:source,filename:"SAMPLE.txt",terms:tagged ? ["Alex Chen"]:[]),
              let safe = try? file.sanitized(selecting:Set(file.findings.map(\.id))) else { return }
        content = String(decoding:safe,as:UTF8.self)
        encrypted = try? Recovery.seal(RecoveryRecord(filename:"SAMPLE.txt",original:source,selected:file.findings),key:key)
    }
}
