import SwiftUI
import IDIACore
import IDIAFiles
import UniformTypeIdentifiers
import Quartz

@MainActor final class Workspace: ObservableObject {
    @Published var route = Route.home
    @Published var guardHit = 0
    @Published var searchOpen = false
    @Published var confirmLock = false
    @Published var textTooLong = false
    @Published var pendingDraft: String?
    var canCopy: Bool { rulesOK && !scanning && !textTooLong && !draft.isEmpty }
    @Published var tour = false
    @Published var message: String?
    @Published var groups: [TagGroup] = []
    @Published var draft = ""
    @Published var terms = ""
    @Published var findings = [Finding]()
    @Published var selected = Set<UUID>()
    @Published var scanning = false
    @Published var rulesOK = false
    @Published var doc: ScannedDocument?
    @Published var docSelected = Set<UUID>()
    @Published var busy = false
    @Published var decoded: RecoveryRecord?
    @Published var wrapped = ""
    @Published var edited = ""
    @Published var resolved = ""
    @Published var savedURL: URL?
    private var scanTask: Task<Void,Never>?
    private var toastTask: Task<Void,Never>?
    private var fileTask: Task<Void,Never>?
    let preview = LocalPreview()
    var activeTerms: [String] { groups.filter(\.enabled).flatMap(\.terms) + terms.split(separator:"\n").map(String.init) }
    var chosen: [Finding] { findings.filter { selected.contains($0.id) } }
    var output: String { scanning || textTooLong || !rulesOK ? "" : redact(draft,findings:chosen) }
    var sample: String { L("请把项目摘要发给 Alex Chen，邮箱是 alex@example.com，联系电话为 138 0013 8000。","Please send the brief to Alex Chen at alex@example.com or call +1 (202) 555-0147.") }

    init() {
        do { groups = try RuleStore.load(); rulesOK = true } catch { message = error.localizedDescription }

        rescan()
    }
    func notice(_ value: String) {
        toastTask?.cancel()
        message = value
        toastTask = Task {
            try? await Task.sleep(for:.seconds(5))
            if !Task.isCancelled { message = nil }
        }
    }
    func saveGroups(_ updated:[TagGroup]) {
        do {
            try RuleStore.save(updated)
            groups = updated
            rulesOK = true
            rescan()
            if let file = doc?.source { scanFile(file, navigate:false) }
        } catch { notice(error.localizedDescription) }
    }
    func rescan() {
        scanTask?.cancel()
        scanning = true
        selected = []
        findings = []
        let source = draft, words = activeTerms
        textTooLong = source.utf8.count > 2_000_000
        guard !textTooLong else { scanning = false; return }
        scanTask = Task {
            try? await Task.sleep(for:.milliseconds(160))
            guard !Task.isCancelled else { return }
            let matches = await Task.detached(priority:.userInitiated) { ScannerEngine(terms:words).scan(source) }.value
            guard !Task.isCancelled else { return }
            findings = matches
            selected = Set(matches.map(\.id))
            scanning = false
        }
    }
    func copy(_ value:String) {
        guard !value.isEmpty else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(value,forType:.string) { notice(L("已复制到剪贴板","Copied to clipboard")) }
    }
    func copyProtected(recoverable:Bool) {
        guard canCopy else { return }
        do {
            if recoverable {
                let record = RecoveryRecord(filename:"IDIA.txt",original:Data(draft.utf8),selected:chosen)
                let blob = try Recovery.seal(record,key:Recovery.key(create:true))
                copy(Recovery.wrap(output,blob:blob))
            } else { copy(output) }
        } catch { notice(error.localizedDescription) }
    }
    func openFile(_ action:(URL)->Void, directory:Bool = false, extensions:[String] = DocumentEngine.supportedExtensions) {
        let p = NSOpenPanel()
        p.canChooseDirectories = directory
        p.canChooseFiles = !directory
        p.allowsMultipleSelection = false
        if !directory && !extensions.isEmpty { p.allowedContentTypes = extensions.compactMap { UTType(filenameExtension:$0) } }
        if p.runModal() == .OK, let url = p.url { action(url) }
    }
    func replaceDraft(_ value: String) {
        draft = value
        pendingDraft = nil
        rescan()
    }
    func offerDraft(_ value: String) {
        if !draft.isEmpty && draft != value { pendingDraft = value }
        else { replaceDraft(value) }
    }
    func pasteDraft() {
        guard let value = NSPasteboard.general.string(forType:.string), !value.isEmpty else {
            notice(L("剪贴板中没有文本。","No text on the clipboard.")); return
        }
        route = .text
        offerDraft(value)
    }
    func clearWorkspace() {
        lock(); terms = ""; pendingDraft = nil; replaceDraft(""); resetDoc()
        notice(L("工作区已清空并锁定","Workspace cleared and locked"))
    }
    func refreshDocument(_ url:URL) { scanFile(url, navigate:false) }
    func scan(_ url:URL) { scanFile(url, navigate:true) }
    private func scanFile(_ url:URL, navigate:Bool) {
        guard rulesOK else { notice(L("标签库不可用，已停止扫描。","Rule store unavailable. Scan stopped.")); return }
        if navigate { route = .files }
        doc = nil
        savedURL = nil
        busy = true
        fileTask?.cancel()
        let words = activeTerms
        fileTask = Task {
            let job = Task.detached(priority:.userInitiated) { try DocumentEngine.scan(url,terms:words) }
            do {
                let result = try await withTaskCancellationHandler(operation:{ try await job.value },onCancel:{ job.cancel() })
                guard !Task.isCancelled else { return }
                doc = result
                docSelected = Set(result.findings.map(\.id))
            } catch {
                guard !Task.isCancelled else { return }
                notice(error.localizedDescription)
            }
            busy = false
        }
    }
    func resetDoc() {
        fileTask?.cancel()
        doc = nil
        docSelected = []
        busy = false
        savedURL = nil
        preview.clear()
    }
    func destination(_ name:String) -> URL? {
        let p = NSSavePanel()
        p.nameFieldStringValue = name
        p.canCreateDirectories = true
        p.message = L("请选择新文件名。IDIA 不会覆盖已有文件。","Choose a new filename. IDIA never overwrites existing files.")
        guard p.runModal() == .OK, let url = p.url else { return nil }
        guard !FileManager.default.fileExists(atPath:url.path), url.pathExtension.lowercased() == (name as NSString).pathExtension.lowercased() else {
            notice(L("请使用同一扩展名和未占用的文件名。","Use the same extension and a new filename.")); return nil
        }
        return url
    }
    func exportDoc(recovery:Bool, review:Bool = false) {
        guard let file = doc, !busy else { return }
        let name = "IDIA-\(UUID().uuidString.prefix(6))." + file.outputExtension
        let url = review ? nil : destination(name)
        guard review || url != nil else { return }
        let set = docSelected
        busy = true
        fileTask = Task {
            defer { if !Task.isCancelled { busy = false } }
            do {
                let bytes = try await Task.detached(priority:.userInitiated) {
                    let result = try file.sanitized(selecting:set)
                    if !recovery || review { return result }
                    let record = RecoveryRecord(filename:file.source.lastPathComponent,original:file.originalData,
                                                selected:file.findings.filter { set.contains($0.id) })
                    return try RecoveryAttachment.attach(Recovery.seal(record,key:Recovery.key(create:true)),to:result,ext:file.outputExtension)
                }.value
                guard !Task.isCancelled else { return }
                if let url {
                    try bytes.write(to:url,options:.withoutOverwriting)
                    savedURL = url
                    notice(L("已保存独立副本","Saved a separate copy"))
                } else { try preview.show(bytes,filename:name) }
            } catch { if !Task.isCancelled { notice(error.localizedDescription) } }
        }
    }
    func lock() { decoded = nil; wrapped = ""; edited = ""; resolved = ""; preview.clear() }
    func decode(_ url:URL? = nil) {
        decoded = nil
        resolved = ""
        edited = ""
        preview.clear()
        do {
            let blob:Data
            if let url {
                let attrs = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard attrs.isRegularFile == true, attrs.isSymbolicLink == false, let size = attrs.fileSize, size <= 500*1024*1024 else { throw VaultError.invalid }
                blob = try RecoveryAttachment.extract(Data(contentsOf:url),ext:url.pathExtension.lowercased())
            } else { blob = try Recovery.extract(wrapped) }
            let record = try Recovery.open(blob,key:Recovery.key(create:false))
            guard DocumentEngine.supportedExtensions.contains((record.filename as NSString).pathExtension.lowercased()) else { throw VaultError.invalid }
            decoded = record
        } catch { notice(error.localizedDescription) }
    }
    func saveOriginal() {
        guard let record = decoded, let url = destination("Restored-" + record.filename) else { return }
        do { try record.original.write(to:url,options:.withoutOverwriting); notice(L("已保存未脱敏原件","Saved unredacted original")) }
        catch { notice(error.localizedDescription) }
    }
    func restoreFile(_ original:URL) {
        guard let record = decoded, let url = destination("Restored-" + original.lastPathComponent) else { return }
        do {
            let restored = try DocumentEngine.restore(original,mapping:record.mapping)
            try restored.write(to:url,options:.withoutOverwriting)
            notice(L("已另存还原后的文件","Saved restored document"))
        } catch { notice(error.localizedDescription) }
    }
}

@MainActor final class LocalPreview: NSObject, @preconcurrency QLPreviewPanelDataSource {
    private var url: URL?
    private var owned: URL?
    func show(_ data:Data, filename:String) throws {
        clear()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IDIA-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        owned = root
        let name = (filename as NSString).lastPathComponent
        guard DocumentEngine.supportedExtensions.contains((name as NSString).pathExtension.lowercased()), !["",".",".."].contains(name) else { throw VaultError.invalid }
        let target = root.appendingPathComponent(name)
        try data.write(to:target,options:.withoutOverwriting)
        url = target
        guard let panel = QLPreviewPanel.shared() else { clear(); throw VaultError.invalid }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }
    func clear() {
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.dataSource === self {
            panel.orderOut(nil)
            panel.dataSource = nil
        }
        if let owned { try? FileManager.default.removeItem(at:owned) }
        owned = nil
        url = nil
    }
    func numberOfPreviewItems(in panel:QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }
    func previewPanel(_ panel:QLPreviewPanel!,previewItemAt index:Int) -> QLPreviewItem! { url as NSURL? }
}
