import SwiftUI
import ApplicationServices
import IDIACore

struct TargetApp: Codable,Identifiable {
    var id: String
    var name: String
    var enabled: Bool
}

@MainActor final class DesktopWatcher: ObservableObject {
    @Published var trusted = AXIsProcessTrusted()
    @Published var apps = [TargetApp]() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(apps),forKey:"focusedApps") }
    }
    private var timer:Timer?
    private var panel:NSPanel?
    private var focus:AXUIElement?
    private var snapshot = ""
    private var ignored = false
    private var target:pid_t = 0
    private var findings = [Finding]()
    init() {
        if let data = UserDefaults.standard.data(forKey:"focusedApps"), let saved = try? JSONDecoder().decode([TargetApp].self,from:data) { apps = saved }
    }
    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval:0.9,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }
    func refreshPermission() {
        let current = AXIsProcessTrusted()
        if current != trusted { trusted = current }
    }
    func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(options)
        if !trusted, let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
    func add(_ url:URL) {
        guard let bundle = Bundle(url:url), let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier, !apps.contains(where:{$0.id == id}) else { return }
        apps.append(TargetApp(id:id,name:url.deletingPathExtension().lastPathComponent,enabled:false))
    }
    private func attribute(_ el:AXUIElement,_ name:String) -> CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(el,name as CFString,&value) == .success else { return nil }
        return value
    }
    private func active() -> (pid_t,AXUIElement,String)? {
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
              apps.contains(where:{ $0.id == id && $0.enabled }), trusted else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.18)
        guard let obj = attribute(app,kAXFocusedUIElementAttribute), CFGetTypeID(obj) == AXUIElementGetTypeID() else { return nil }
        let field = obj as! AXUIElement
        var writable:DarwinBoolean = false
        guard attribute(field,kAXRoleAttribute) as? String == kAXTextAreaRole,
              attribute(field,kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              AXUIElementIsAttributeSettable(field,kAXValueAttribute as CFString,&writable) == .success,writable.boolValue,
              let text = attribute(field,kAXValueAttribute) as? String, !text.isEmpty, text.utf16.count <= 40000 else { return nil }
        return (front.processIdentifier,field,text)
    }
    private func clear() {
        panel?.orderOut(nil); snapshot = ""; findings = []; focus = nil; ignored = false
    }
    private func poll() {
        if !apps.contains(where:\.enabled) { clear(); return }
        refreshPermission()
        guard let (pid,el,value) = active() else { clear(); return }
        if let focus, CFEqual(focus,el), pid == target {
            if ignored || value == snapshot { return }
        } else { clear() }
        guard let terms = try? RuleStore.enabledTerms() else { clear(); return }
        target = pid; focus = el; snapshot = value
        findings = ScannerEngine(terms:terms).scan(value)
        if findings.isEmpty { panel?.orderOut(nil); return }
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let p = panel ?? NSPanel(contentRect:NSRect(x:0,y:0,width:355,height:122),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        p.isOpaque = false; p.backgroundColor = .clear; p.level = .floating; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView:VStack(alignment:.leading,spacing:12) {
            Label("IDIA  ·  "+L("发现 \(findings.count) 项敏感内容","\(findings.count) sensitive items"),systemImage:"checkmark.shield").font(.headline)
            HStack {
                Button(L("忽略此输入框","Ignore this field")) { [weak self] in self?.ignored = true; self?.panel?.orderOut(nil) }.buttonStyle(CTA())
                Spacer()
                Button(L("脱敏并核对","Protect draft")) { [weak self] in self?.apply() }.buttonStyle(CTA(primary:true))
            }
        }.panel(16).padding(5))
        p.setFrameOrigin(NSPoint(x:screen.maxX-375,y:screen.maxY-148))
        p.orderFrontRegardless()
        panel = p
    }
    private func apply() {
        guard let focus, let (pid,el,value) = active(),pid == target,CFEqual(focus,el),value == snapshot else { clear(); NSSound.beep(); return }
        let protected = redact(value,findings:findings)
        guard AXUIElementSetAttributeValue(el,kAXValueAttribute as CFString,protected as CFString) == .success,
              attribute(el,kAXValueAttribute) as? String == protected else { NSSound.beep(); clear(); return }
        clear()
    }
}

struct DesktopView: View {
    @EnvironmentObject private var w:Workspace
    @EnvironmentObject private var monitor:DesktopWatcher
    private var enabled:Int { monitor.apps.filter(\.enabled).count }

    var body: some View {
        VStack(alignment:.leading,spacing:26) {
            Header(Route.desktop.title,L("只检查你启用的应用中正在编辑的多行文本。提醒不会阻止发送或上传。","Checks focused multiline editors in apps you enable. Alerts do not block sends or uploads."))
            HStack(spacing:16) {
                Image(systemName:"accessibility").font(.system(size:24,weight:.regular))
                    .foregroundStyle(Color.iris).frame(width:44,height:44).background(Color.mist,in:Circle())
                VStack(alignment:.leading,spacing:6) {
                    Text(L("辅助功能权限","Accessibility permission")).font(.system(size:16,weight:.semibold))
                    Text(monitor.trusted ? L("已授权。你可以为每个应用单独开关提醒。","Granted. Control alerts for each app below."):L("授权后，IDIA 才能检查你选定的输入框。","Allow access to check text in selected apps.")).small()
                }
                Spacer(minLength:0)
                if monitor.trusted {
                    Image(systemName:"checkmark.circle.fill").font(.system(size:18)).foregroundStyle(Color.greenInk)
                        .accessibilityLabel(L("已授权","Granted"))
                } else {
                    Button(L("打开系统设置","Open System Settings")) { monitor.request() }.buttonStyle(CTA(primary:true)).fixedSize()
                }
            }.panel()
            VStack(alignment:.leading,spacing:14) {
                HStack(spacing:10) {
                    Text(L("应用列表","Applications")).font(.system(size:19,weight:.semibold))
                    if !monitor.apps.isEmpty {
                        Text(L("已启用 \(enabled) 个","\(enabled) enabled")).small()
                    }
                    Spacer()
                    if !monitor.apps.isEmpty { addButton }
                }
                if monitor.apps.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"macwindow.badge.plus").font(.system(size:40,weight:.light)).foregroundStyle(Color.iris)
                            .accessibilityHidden(true).padding(.bottom,4)
                        Text(L("在哪些应用中提醒你？","Where would you like alerts?")).font(.system(size:19,weight:.semibold))
                        Text(L("新添加的应用默认关闭提醒，你可以随时更改。","Alerts start off for each new app. You can turn them on at any time.")).small()
                        addButton.padding(.top,7)
                    }.padding(.vertical,32).frame(maxWidth:.infinity).panel(0)
                } else {
                    VStack(spacing:0) {
                        ForEach($monitor.apps) { $app in
                            if app.id != monitor.apps.first?.id { Color.hairline.frame(height:0.75).padding(.leading,50) }
                            HStack(spacing:13) {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:app.id) {
                                    Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:36,height:36)
                                } else {
                                    Image(systemName:"app.dashed").font(.title2).foregroundStyle(Color.secondaryInk).frame(width:36)
                                }
                                Text(app.name).font(.system(size:15,weight:.medium))
                                Spacer()
                                Toggle(app.name,isOn:$app.enabled).toggleStyle(.switch).labelsHidden()
                                ToolIcon(icon:"minus.circle",name:L("移除","Remove")+" "+app.name) {
                                    let id = app.id
                                    monitor.apps.removeAll { $0.id == id }
                                }
                            }.frame(minHeight:62)
                        }
                    }.padding(.horizontal,10).panel(10)
                }
                HStack(alignment:.top,spacing:12) {
                    Image(systemName:"info.circle").foregroundStyle(Color.secondaryInk).padding(.top,2)
                    Text(L("其他可编辑的多行区域也可能被检查。替换前会再次核对应用、输入框和草稿。","Other multiline editors may also be checked. IDIA verifies the app, field and draft before replacing text.")).small()
                    Spacer(minLength:4)
                    Button { w.route = .files } label:{
                        Label(L("扫描附件","Scan attachments"),systemImage:"paperclip")
                    }.buttonStyle(.plain).foregroundStyle(Color.iris).fixedSize()
                }.padding(.horizontal,4).padding(.top,5)
            }
        }
        .onAppear { monitor.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in monitor.refreshPermission() }
    }

    private var addButton:some View {
        Button { w.openFile(monitor.add,extensions:["app"]) } label:{
            Label(L("添加应用","Add app"),systemImage:"plus")
        }.buttonStyle(CTA(primary:monitor.apps.isEmpty && monitor.trusted))
    }
}
