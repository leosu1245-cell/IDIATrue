import SwiftUI
import IDIACore
import IDIAFiles

private struct LibraryDivider: View {
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

private struct LibraryHeading: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Color.iris).frame(width: 19).accessibilityHidden(true)
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink)
        }
    }
}

struct RestoreView: View {
    @EnvironmentObject var w: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Header(Route.restore.title, w.decoded == nil
                   ? L("在生成副本的 Mac 上解密，或用密码打开独立备份。", "Decrypt a copy on its original Mac or open a portable backup with a password.")
                   : L("离开此页会自动锁定。已保存的文件和剪贴板内容会保留。", "Leaving this page locks the view. Saved files and clipboard contents remain."))
            if let record = w.decoded {
                original(record)
                editedOutput(record)
            } else {
                locked
            }
        }
    }

    private var locked: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    LibraryHeading(title: L("受保护的文本", "Protected text"), icon: "text.alignleft")
                    Spacer()
                    if !w.wrapped.isEmpty {
                        Button(L("清空", "Clear")) { w.wrapped = "" }
                            .buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
                        Divider().frame(height: 14).padding(.horizontal, 4)
                    }
                    Button {
                        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
                            w.notice(L("剪贴板中没有文本。", "The clipboard contains no text."))
                            return
                        }
                        w.wrapped = text
                    } label: {
                        Label(L("从剪贴板粘贴", "Paste from clipboard"), systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.iris)
                }
                Input(text: $w.wrapped, hint: L("粘贴完整文本，包括末尾的恢复数据…", "Paste the full text, including the recovery data at the end…"))
                    .frame(height: 166)
                HStack(spacing: 18) {
                    Text(L("仅含脱敏标记的文本无法解密。", "Redaction tokens alone cannot restore the original.")).small()
                    Spacer(minLength: 0)
                    Button { w.decode() } label: {
                        Label(L("解密文本", "Decrypt text"), systemImage: "lock.open")
                    }
                    .buttonStyle(CTA(primary: true))
                    .disabled(w.wrapped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                LibraryDivider().padding(.vertical, 4)
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        LibraryHeading(title: L("可恢复的文件", "Recoverable file"), icon: "doc.badge.ellipsis")
                        Text("TXT   DOCX   XLSX   PNG   PDF   MD   LOG")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.secondaryInk).padding(.leading, 29)
                    }
                    Spacer(minLength: 0)
                    Button { w.openFile({ w.decode($0) }, extensions: RecoveryAttachment.supported) } label: {
                        Label(L("选择并解密", "Choose and decrypt"), systemImage: "folder")
                    }.buttonStyle(CTA())
                }
                LibraryDivider().padding(.vertical, 4)
                BackupForm(source: nil)
            }.panel(24)
            Label(L("请使用 IDIA 2 生成的完整副本。修改恢复数据或转换文件格式可能导致无法还原。", "Use an intact copy from IDIA 2. Editing the recovery data or converting the file may prevent recovery."),
                  systemImage: "info.circle").small().padding(.horizontal, 3)
        }
    }

    private func original(_ record: RecoveryRecord) -> some View {
        let text = originalText(record)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "lock.open").font(.system(size: 25, weight: .light))
                    .foregroundStyle(Color.greenInk).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(record.filename).font(.system(size: 16, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle).help(record.filename)
                    Text(L("已解密", "Decrypted") + "   ·   " + record.original.count.formatted(.byteCount(style: .file)))
                        .small()
                }
                Spacer(minLength: 12)
                Button { w.lock() } label: {
                    Label(L("清除并锁定", "Clear and lock"), systemImage: "lock")
                }.buttonStyle(CTA())
            }
            if let text {
                DocText(value: text).frame(height: 132)
            } else {
                LibraryDivider()
            }
            HStack(spacing: 12) {
                if let text {
                    Button { w.copy(text) } label: {
                        Label(L("复制原文", "Copy original"), systemImage: "doc.on.doc")
                    }.buttonStyle(.plain).foregroundStyle(Color.iris)
                }
                Spacer(minLength: 4)
                Button(L("预览原件", "Preview original")) {
                    do { try w.preview.show(record.original, filename: record.filename) }
                    catch { w.notice(error.localizedDescription) }
                }.buttonStyle(CTA())
                Button(L("另存未脱敏原件", "Save unredacted original")) { w.saveOriginal() }
                    .buttonStyle(CTA(primary: true))
            }
        }.panel(24)
    }

    private func originalText(_ record: RecoveryRecord) -> String? {
        guard ["txt", "md", "csv", "tsv", "log", "json"].contains((record.filename as NSString).pathExtension.lowercased()) else { return nil }
        let bytes = record.original
        let encoding: String.Encoding = bytes.starts(with: [0xff, 0xfe]) || bytes.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
        return String(data: bytes, encoding: encoding)
    }

    private func editedOutput(_ record: RecoveryRecord) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                LibraryHeading(title: L("保留 AI 的修改", "Keep the AI’s edits"), icon: "arrow.triangle.2.circlepath")
                Spacer()
                Button {
                    w.openFile(w.restoreFile, extensions: ["txt", "docx", "xlsx", "csv", "md", "log", "tsv", "json"])
                } label: {
                    Label(L("还原改写后的文件", "Restore edited file"), systemImage: "doc")
                }.buttonStyle(CTA())
            }
            Text(L("只替换匹配的标记。支持文本、DOCX 和 XLSX，请核对缺失或重复的标记。", "Resolve matching tokens in text, DOCX or XLSX. Check for missing or repeated tokens.")).small()
            Input(text: $w.edited, hint: L("粘贴带有脱敏标记的 AI 回复…", "Paste an AI reply containing redaction tokens…"))
                .frame(height: 108)
                .onChange(of: w.edited) { _, _ in w.resolved = "" }
            if w.resolved.isEmpty {
                HStack {
                    Spacer()
                    Button(L("还原文本", "Restore text")) {
                        do { w.resolved = try record.resolve(w.edited) }
                        catch { w.notice(error.localizedDescription) }
                    }.buttonStyle(CTA(primary: true)).disabled(w.edited.isEmpty)
                }
            } else {
                HStack {
                    Text(L("还原结果", "Restored text")).font(.headline)
                    Spacer()
                    Button { w.copy(w.resolved) } label: {
                        Label(L("复制还原结果", "Copy restored text"), systemImage: "doc.on.doc")
                    }.buttonStyle(CTA(primary: true))
                }
                DocText(value: w.resolved).frame(height: 132)
            }
        }.panel(24)
    }
}

private struct TagEdit: Identifiable {
    let id = UUID()
    let source: TagGroup?
}

struct TagsView: View {
    @EnvironmentObject var w: Workspace
    @State private var edit: TagEdit?
    @State private var pending: TagGroup?
    @State private var search = ""
    @FocusState private var searching: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: [TagGroup] {
        w.groups.filter { group in
            query.isEmpty || group.name.localizedCaseInsensitiveContains(query) ||
                group.terms.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Header(Route.tags.title, L("把姓名、项目代号或短语加入分组。启用后，本机扫描和 AI 隐私防护会一同检查。", "Group names, project codes and phrases for local scans and AI privacy."))
            if w.groups.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "tag").font(.system(size: 44, weight: .ultraLight))
                        .foregroundStyle(Color.iris).accessibilityHidden(true)
                    Text(L("创建第一个分组", "Create your first group"))
                        .font(.system(size: 21, weight: .semibold)).padding(.top, 5)
                    Text(L("例如，把客户姓名和内部代号放进同一个项目分组。", "Try grouping client names and internal codes by project.")).small()
                    newGroup.padding(.top, 8)
                }.frame(maxWidth: .infinity, minHeight: 295).panel(24)
            } else {
                HStack(spacing: 14) {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.secondaryInk).accessibilityHidden(true)
                        TextField(L("搜索分组或词语", "Search groups or terms"), text: $search)
                            .textFieldStyle(.plain).focused($searching).font(.system(size: 14))
                            .accessibilityLabel(L("搜索分组或词语", "Search groups or terms"))
                        if !search.isEmpty {
                            Button { search = ""; searching = true } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondaryInk)
                            }.buttonStyle(.plain).accessibilityLabel(L("清空搜索", "Clear search"))
                        }
                    }
                    .padding(.horizontal, 12).frame(maxWidth: 350, minHeight: 38)
                    .background(Color.panel, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(searching ? Color.iris : Color.hairline))
                    Spacer(minLength: 4)
                    newGroup
                }
                groupList
            }
            Label(L("标签以明文保存在这台 Mac 上。", "Tags are stored as plain text on this Mac."), systemImage: "internaldrive")
                .small().padding(.horizontal, 3)
        }
        .sheet(item: $edit) { item in
            GroupEditor(group: item.source) { search = "" }.environmentObject(w)
        }
        .alert(L("删除分组？", "Delete group?"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { item in
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("删除", "Delete"), role: .destructive) {
                w.saveGroups(w.groups.filter { $0.id != item.id })
                if w.groups.isEmpty { search = "" }
            }
        } message: { item in
            Text(L("将永久删除「\(item.name)」和其中的 \(item.terms.count) 个词语。", "“\(item.name)” and its \(item.terms.count) terms will be permanently deleted."))
        }
    }

    private var newGroup: some View {
        Button { edit = TagEdit(source: nil) } label: {
            Label(L("新建分组", "New group"), systemImage: "plus")
        }.buttonStyle(CTA(primary: true)).keyboardShortcut("n")
    }

    private var groupList: some View {
        let matches = results
        let enabledCount = w.groups.filter(\.enabled).count
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(query.isEmpty ? L("全部分组", "All groups") : L("搜索结果", "Search results"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(query.isEmpty ? L("已启用 \(enabledCount) / \(w.groups.count)", "\(enabledCount) of \(w.groups.count) enabled") :
                        L("找到 \(matches.count) 个分组", "Groups found · \(matches.count)"))
                    .monospacedDigit().small()
            }.padding(.bottom, 16)
            LibraryDivider()
            if matches.isEmpty {
                VStack(spacing: 10) {
                    Text(L("没有匹配的分组", "No matching groups")).font(.headline)
                    Button(L("清除搜索条件", "Clear search")) { search = "" }.buttonStyle(.plain).foregroundStyle(Color.iris)
                }.frame(maxWidth: .infinity, minHeight: 160)
            }
            ForEach(matches) { group in
                groupRow(group)
                if group.id != matches.last?.id { LibraryDivider() }
            }
        }.panel(22)
    }

    private func groupRow(_ group: TagGroup) -> some View {
        let example = group.terms.filter { !query.isEmpty && $0.localizedCaseInsensitiveContains(query) }
        let terms = example.isEmpty ? group.terms : example
        return HStack(spacing: 18) {
            Toggle(group.name, isOn: Binding(get: { group.enabled }, set: { value in
                var groups = w.groups
                if let index = groups.firstIndex(where: { $0.id == group.id }) {
                    groups[index].enabled = value
                    w.saveGroups(groups)
                }
            })).toggleStyle(.switch).labelsHidden().accessibilityLabel(group.name)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(group.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(L("\(group.terms.count) 项", group.terms.count == 1 ? "1 term" : "\(group.terms.count) terms"))
                        .font(.system(size: 12)).foregroundStyle(Color.secondaryInk).fixedSize()
                }
                Text(terms.joined(separator: "   ·   ")).lineLimit(2)
                    .font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
            }
            Spacer(minLength: 5)
            Button(L("编辑", "Edit")) { edit = TagEdit(source: group) }
                .buttonStyle(.plain).foregroundStyle(Color.iris)
                .accessibilityLabel(L("编辑\(group.name)", "Edit \(group.name)"))
            Button(role: .destructive) { pending = group } label: {
                Image(systemName: "trash").frame(width: 28, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
                .help(L("删除分组", "Delete group"))
                .accessibilityLabel(L("删除\(group.name)", "Delete \(group.name)"))
        }.padding(.vertical, 17)
    }
}

private struct GroupEditor: View {
    @EnvironmentObject private var w: Workspace
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var title: String
    @State private var list: String
    @State private var enabled: Bool
    @State private var saveError: String?
    let group: TagGroup?
    let didSave: () -> Void

    init(group: TagGroup?, didSave: @escaping () -> Void) {
        self.group = group
        self.didSave = didSave
        _title = State(initialValue: group?.name ?? "")
        _list = State(initialValue: group?.terms.joined(separator: "\n") ?? "")
        _enabled = State(initialValue: group?.enabled ?? true)
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var terms: [String] {
        let cleaned = list.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        return Array(Set(cleaned.filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        let values = terms
        let invalid = values.count > 200 || values.contains { !(2...60).contains($0.count) }
        VStack(alignment: .leading, spacing: 20) {
            Text(group == nil ? L("新建分组", "New group") : L("编辑分组", "Edit group"))
                .font(.system(size: 23, weight: .semibold))
            VStack(alignment: .leading, spacing: 9) {
                Text(L("分组名称", "Group name")).font(.headline)
                TextField(L("例如，项目团队", "For example, Project team"), text: $title)
                    .textFieldStyle(.plain).focused($nameFocused)
                    .font(.system(size: 15)).padding(12)
                    .background(Color.canvas, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(nameFocused ? Color.iris : Color.hairline))
                    .accessibilityLabel(L("分组名称", "Group name"))
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(L("需要保护的词语", "Terms to protect")).font(.headline)
                    Spacer()
                    Text("\(values.count) / 200").monospacedDigit().foregroundStyle(invalid ? Color.mauve : Color.secondaryInk)
                }
                Input(text: $list, hint: L("每行一个词语，例如 Alex Chen", "One term per line, such as Alex Chen")).frame(height: 150)
                Text(invalid ? L("每组最多 200 项，每项须为 2 至 60 个字符。", "Use up to 200 terms, each 2–60 characters.") :
                        L("每项 2 至 60 个字符，重复项会自动合并。", "Use 2–60 characters per term. Duplicates are combined."))
                    .font(.system(size: 13)).foregroundStyle(invalid ? Color.mauve : Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle(L("启用这个分组", "Enable this group"), isOn: $enabled).toggleStyle(.switch)
            if let saveError { Text(saveError).foregroundStyle(Color.mauve).lineLimit(3) }
            LibraryDivider()
            HStack {
                Button(L("取消", "Cancel")) { dismiss() }.buttonStyle(CTA()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("保存分组", "Save group")) { save(values) }
                    .buttonStyle(CTA(primary: true)).keyboardShortcut("s")
                    .disabled(name.isEmpty || values.isEmpty || invalid)
            }
        }
        .padding(28).frame(width: 500).background(Color.panel).foregroundStyle(Color.ink).tint(Color.iris)
        .onAppear { nameFocused = true }
    }

    private func save(_ values: [String]) {
        var groups = w.groups
        if let group, let index = groups.firstIndex(where: { $0.id == group.id }) {
            groups[index].name = name
            groups[index].terms = values
            groups[index].enabled = enabled
        } else {
            groups.append(TagGroup(name: name, terms: values, enabled: enabled))
        }
        w.saveGroups(groups)
        if w.groups == groups {
            didSave()
            dismiss()
        } else {
            saveError = w.message ?? L("未能保存分组，请重试。", "Could not save this group. Try again.")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var w: Workspace
    @AppStorage("theme") private var theme = "night"
    @AppStorage("language") private var language = "zh-Hans"
    @State private var showAbout = false
    private var version: String? { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Header(Route.settings.title, "")
            VStack(alignment: .leading, spacing: 22) {
                LibraryHeading(title: L("外观", "Appearance"), icon: "circle.lefthalf.filled")
                HStack(spacing: 18) {
                    themeButton("night", L("深色", "Dark"))
                    themeButton("day", L("浅色", "Light"))
                    themeButton("system", L("跟随系统", "System"))
                }
                LibraryDivider()
                HStack(spacing: 16) {
                    LibraryHeading(title: L("界面语言", "Language"), icon: "globe")
                    Spacer()
                    Picker(L("界面语言", "Language"), selection: $language) {
                        Text("简体中文").tag("zh-Hans")
                        Text("繁體中文").tag("zh-Hant")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 336).controlSize(.large)
                    .accessibilityLabel(L("界面语言", "Language"))
                }
                LibraryDivider()
                VStack(alignment: .leading, spacing: 8) {
                    LibraryHeading(title: L("隐私", "Privacy"), icon: "lock")
                    Text(L("扫描和文字识别都在这台 Mac 上完成。你主动分享的内容会发送给相应的网站或工具。", "Scanning and text recognition run on this Mac. Websites and tools receive what you choose to share."))
                        .small().padding(.leading, 29)
                }
            }.panel(24)
            DisclosureGroup(isExpanded: $showAbout) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("IDIA by IORA").font(.system(size: 15, weight: .semibold))
                        HStack(spacing: 8) {
                            if let version { Text(version).small() }
                            Text(L("预览版", "Preview")).small()
                        }
                    }
                    Spacer(minLength: 8)
                    Link(destination: URL(string: "https://idia.cc/")!) {
                        HStack(spacing: 5) {
                            Text("idia.cc")
                            Image(systemName: "arrow.up.right").accessibilityHidden(true)
                        }
                    }.buttonStyle(.plain).foregroundStyle(Color.iris)
                        .accessibilityLabel(L("访问 IDIA 官网", "Visit the IDIA website"))
                    Button { w.tour = true } label: {
                        Label(L("重看交互指南", "Replay guided demo"), systemImage: "play.circle")
                    }.buttonStyle(CTA()).fixedSize()
                }.padding(.top, 14)
            } label: {
                Text(L("关于 IDIA 与交互指南", "About IDIA and guided demo"))
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink)
            }.padding(.horizontal, 4)
        }
    }

    private func themeButton(_ key: String, _ name: String) -> some View {
        let active = theme == key
        return Button { theme = key } label: {
            VStack(spacing: 11) {
                ZStack {
                    ThemeMiniature(dark: key != "day")
                    if key == "system" {
                        ThemeMiniature(dark: false)
                            .mask { HStack(spacing: 0) { Rectangle(); Color.clear } }
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(active ? Color.iris : Color.clear, lineWidth: 1.6))
                HStack(spacing: 7) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Color.iris : Color.secondaryInk)
                    Text(name).font(.system(size: 14, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.ink : Color.secondaryInk)
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Keep each sample's contrast independent of the currently selected app appearance.
private struct ThemeMiniature: View {
    let dark: Bool
    var body: some View {
        Canvas { context, size in
            let width = size.width, height = size.height
            let base = Color(white: dark ? 0.075 : 0.965)
            let surface = Color(white: dark ? 0.135 : 1)
            let line = Color(white: dark ? 0.44 : 0.72)
            let ink = Color(white: dark ? 0.88 : 0.24)
            let tint = dark ? Color(rgb: 0xb6afe1) : Color(rgb: 0x746ba3)
            func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat, _ fill: Color) {
                let rect = CGRect(x: x * width, y: y * height, width: w * width, height: h * height)
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(fill))
            }
            block(0, 0, 1, 1, 0, base)
            block(0, 0, 0.26, 1, 0, surface)
            for i in 0..<3 { block(0.055 + CGFloat(i) * 0.043, 0.105, 0.023, 0.042, 3, line.opacity(0.7)) }
            block(0.04, 0.26, 0.18, 0.13, 4, tint.opacity(0.22))
            block(0.07, 0.31, 0.12, 0.028, 2, tint)
            block(0.07, 0.49, 0.12, 0.028, 2, line.opacity(0.78))
            block(0.07, 0.65, 0.105, 0.028, 2, line.opacity(0.78))
            block(0.33, 0.16, 0.21, 0.055, 3, ink)
            block(0.33, 0.32, 0.60, 0.53, 6, surface)
            block(0.38, 0.42, 0.46, 0.037, 3, line.opacity(0.75))
            block(0.38, 0.53, 0.30, 0.037, 3, line.opacity(0.55))
            block(0.72, 0.68, 0.16, 0.093, 3, tint)
        }.accessibilityHidden(true)
    }
}

struct BackupForm: View {
    @EnvironmentObject var w: Workspace
    let source: RecoveryRecord?
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var expanded = false
    @State private var failed = false
    @FocusState private var activeField: Int?

    private var creating: Bool { source != nil }
    private var validLength: Bool { password.count >= 12 && password.precomposedStringWithCanonicalMapping.utf8.count <= 1024 }
    private var mismatch: Bool { creating && password != repeatPassword }
    private var title: String {
        creating ? L("创建独立的密码备份", "Create a portable backup") : L("用密码打开备份", "Open a password backup")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 12) {
                    LibraryHeading(title: title, icon: "key")
                    Text(".idiarecovery").font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.secondaryInk)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk)
                }.frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(title)
            .accessibilityValue(expanded ? L("已展开", "Expanded") : L("已折叠", "Collapsed"))
            if expanded {
                Text(creating
                     ? L("备份包含完整原件，可在另一台装有 IDIA 2 的 Mac 上打开。密码遗失后无法找回。", "This backup includes the entire original. You can open it on another Mac with IDIA 2. Lost passwords cannot be recovered.")
                     : L("输入创建备份时设置的密码，然后选择备份文件。", "Enter the password you used to create the backup, then choose the file.")).small()
                HStack(alignment: .bottom, spacing: 14) {
                    passwordField(L("备份密码", "Backup password"), value: $password, index: 1)
                    if creating { passwordField(L("确认密码", "Confirm password"), value: $repeatPassword, index: 2) }
                }
                HStack(spacing: 16) {
                    feedback
                    Spacer(minLength: 4)
                    Button(creating ? L("另存加密备份", "Save encrypted backup") : L("选择并打开备份", "Choose backup")) {
                        perform()
                    }.buttonStyle(CTA()).disabled(!validLength || mismatch).fixedSize()
                }
            }
        }
        .onChange(of: expanded) { _, open in
            if open { activeField = 1 } else { clear() }
        }
        .onChange(of: password) { _, _ in failed = false }
        .onDisappear { clear() }
    }

    @ViewBuilder private var feedback: some View {
        if failed {
            Text(L("密码错误、备份损坏或版本不兼容。", "Wrong password, damaged backup or incompatible version."))
                .foregroundStyle(Color.mauve).fixedSize(horizontal: false, vertical: true)
        } else if password.precomposedStringWithCanonicalMapping.utf8.count > 1024 {
            Text(L("密码过长，请缩短至 1,024 字节以内。", "Shorten the password to 1,024 bytes or fewer.")).foregroundStyle(Color.mauve)
        } else if mismatch && !repeatPassword.isEmpty {
            Text(L("两次输入的密码不一致。", "Passwords do not match.")).foregroundStyle(Color.mauve)
        } else {
            Text(L("密码至少需要 12 个字符。", "Use at least 12 characters.")).small()
        }
    }

    private func passwordField(_ name: String, value: Binding<String>, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.system(size: 13, weight: .medium))
            SecureField("", text: value).textFieldStyle(.plain).focused($activeField, equals: index)
                .padding(.horizontal, 12).frame(height: 38)
                .background(Color.canvas, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(activeField == index ? Color.iris : Color.hairline))
                .accessibilityLabel(name)
                .onSubmit {
                    if creating && index == 1 { activeField = 2 }
                    else if validLength && !mismatch { perform() }
                }
        }
    }

    private func perform() {
        if let source {
            guard let location = w.destination("IDIA-" + String(UUID().uuidString.prefix(6)) + ".idiarecovery") else { return }
            do {
                let data = try PortableBackup.create(source, password: password)
                try data.write(to: location, options: .withoutOverwriting)
                w.notice(L("已保存独立的加密备份", "Saved encrypted backup"))
                clear()
            } catch { w.notice(error.localizedDescription) }
        } else {
            w.openFile({ location in
                do {
                    let info = try location.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize, size < 500 * 1024 * 1024 else { throw VaultError.invalid }
                    w.decoded = try PortableBackup.open(Data(contentsOf: location), password: password)
                    clear()
                } catch {
                    failed = true
                    activeField = 1
                }
            }, extensions: ["idiarecovery"])
        }
    }

    private func clear() {
        activeField = nil
        password = ""
        repeatPassword = ""
        failed = false
        expanded = false
    }
}
