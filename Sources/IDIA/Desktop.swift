import SwiftUI
import ApplicationServices
import IDIACore

@MainActor final class DesktopWatcher: ObservableObject {
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var discovery = AgentDiscovery()
    @Published private(set) var scanned = false
    @Published private var choices = [TargetApp]()
    @Published var automatic = true {
        didSet { defaults.set(automatic, forKey: "automaticAgentAlerts"); clear() }
    }
    private let defaults: UserDefaults
    private var loading = false
    private var refreshAfterScan = false
    private var nextScan = Date.distantPast
    private var verifiedApp: NSRunningApplication?
    private var notifications = [NSObjectProtocol]()
    var apps: [TargetApp] {
        TargetApp.visible(installed: discovery.installed, choices: choices, automatic: automatic)
    }
    var enabledCount: Int { apps.filter(\.enabled).count }
    var needsPermission: Bool { !trusted && enabledCount > 0 }
    private var timer:Timer?
    private var panel:NSPanel?
    private var focus:AXUIElement?
    private var snapshot = ""
    private var ignored = false
    private var target:pid_t = 0
    private var findings = [Finding]()
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: "focusedApps")
        if let data, let saved = try? JSONDecoder().decode([TargetApp].self, from: data) { choices = saved }
        // A legacy allowlist means the user previously chose an explicit scope.
        // Do not expand it silently, especially when Accessibility is pre-granted.
        automatic = defaults.object(forKey: "automaticAgentAlerts") as? Bool ?? (data == nil)
        defaults.set(automatic, forKey: "automaticAgentAlerts")
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            notifications.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, DesktopAgent(rawValue: id) != nil else { return }
                Task { @MainActor in self?.refresh() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func refresh() {
        refreshPermission()
        guard !loading else { refreshAfterScan = true; return }
        nextScan = .now.addingTimeInterval(30)
        loading = true
        Task {
            let result = await Task.detached(priority: .utility) { AgentDiscovery.scan() }.value
            if discovery != result { discovery = result; verifiedApp = nil; clear() }
            if !scanned { scanned = true }
            loading = false
            if refreshAfterScan { refreshAfterScan = false; refresh() }
        }
    }

    func set(_ app: TargetApp, enabled: Bool) {
        var copy = app
        copy.enabled = enabled
        choices.removeAll { $0.id == app.id }
        choices.append(copy)
        persist()
    }

    func remove(_ app: TargetApp) {
        guard DesktopAgent(rawValue: app.id) == nil else { return }
        choices.removeAll { $0.id == app.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(choices) { defaults.set(data, forKey: "focusedApps") }
        clear()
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
        if DesktopAgent(rawValue: id) != nil { refresh(); return }
        choices.append(TargetApp(id:id,name:url.deletingPathExtension().lastPathComponent,enabled:false))
        persist()
    }
    private func attribute(_ el:AXUIElement,_ name:String) -> CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(el,name as CFString,&value) == .success else { return nil }
        return value
    }
    private func active() -> (pid_t,AXUIElement,String)? {
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
              apps.contains(where:{ $0.id == id && $0.enabled }), trusted else { return nil }
        if let product = DesktopAgent(rawValue: id), verifiedApp != front || verifiedApp?.isTerminated != false {
            guard AgentDiscovery.verified(pid: front.processIdentifier, as: product) else { return nil }
            verifiedApp = front
        }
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
        if Date.now >= nextScan { refresh() }
        refreshPermission()
        guard trusted, enabledCount > 0 else { clear(); return }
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
