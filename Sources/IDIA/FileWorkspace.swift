import SwiftUI
import IDIACore
import IDIAFiles

struct FilesView: View {
    @EnvironmentObject private var w: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recover = true
    @State private var isTarget = false
    @State private var temporary = ""
    @State private var addingTerm = false
    @State private var showFormats = false
    @State private var makingPreview = false
    @FocusState private var termFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Header(Route.files.title, L("在本机识别敏感信息，核对后另存一份副本。原件保持不变。",
                                      "Review sensitive details on this Mac and save a separate copy. Your original stays intact."))
            if let file = w.doc {
                review(file)
                    .overlay {
                        if isTarget { dropOutline }
                    }
            } else if w.busy {
                processing
            } else {
                emptyState
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !w.busy else { return false }
            guard urls.count == 1, let url = urls.first, url.isFileURL,
                  DocumentEngine.supportedExtensions.contains(url.pathExtension.lowercased()) else {
                w.notice(L("请每次拖入一个支持的本地文件。", "Drop one supported local file at a time."))
                return false
            }
            begin(url)
            return true
        } isTargeted: { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { isTarget = hovering && !w.busy }
        }
        .onChange(of: w.docSelected) { _, _ in
            w.savedURL = nil
            w.preview.clear()
        }
        .onChange(of: recover) { _, _ in w.savedURL = nil }
    }

    private func begin(_ url: URL) {
        temporary = ""
        addingTerm = false
        w.preview.clear()
        w.scan(url)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 0) {
                FileStackArt(raised: isTarget)
                    .frame(height: 160)
                    .padding(.bottom, 22)
                Text(isTarget ? L("松开即可扫描", "Release to scan") : L("将文件拖到这里", "Drop a file here"))
                    .font(.system(size: 23, weight: .medium))
                    .tracking(-0.45)
                    .foregroundStyle(Color.ink)
                Text(L("每次一个文件，最大 150 MB", "One file at a time, up to 150 MB"))
                    .small().padding(.top, 9)
                Button { w.openFile(begin) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder").accessibilityHidden(true)
                        Text(L("选择文件", "Choose file"))
                    }.frame(minWidth: 112, minHeight: 23)
                }
                .buttonStyle(CTA(primary: true))
                .help(L("选择文件  ⌘O", "Choose file  ⌘O"))
                .padding(.top, 26)
            }
            .padding(.top, 39)
            .padding(.bottom, 47)
            .frame(maxWidth: .infinity)
            .background {
                RadialGradient(colors: [Color.iris.opacity(isTarget ? 0.095 : 0.044), .clear],
                               center: UnitPoint(x: 0.5, y: 0.33), startRadius: 8, endRadius: 267)
            }
            .panel(0)
            .overlay { if isTarget { dropOutline } }
            .accessibilityElement(children: .contain)

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { showFormats.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Text(L("支持的格式", "Supported formats")).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 10)
                        if !showFormats {
                            Text("PDF   DOCX   XLSX   TXT   PNG   JPEG   HEIC   …")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.secondaryInk)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(showFormats ? 180 : 0))
                            .foregroundStyle(Color.secondaryInk)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showFormats ? L("已展开", "Expanded") : L("已折叠", "Collapsed"))
                if showFormats {
                    Text(DocumentEngine.supportedExtensions.map { $0.uppercased() }.joined(separator: "   ·   "))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.secondaryInk)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                rule
                Text(L("图片通过本机 OCR 识别，可能存在遗漏。PDF 副本将转为图像，无法搜索文字。",
                       "On-device OCR can miss details in images. PDF copies are flattened and lose searchable text."))
                    .small()
            }.padding(.horizontal, 4)
        }
    }

    private var dropOutline: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.iris.opacity(0.82), lineWidth: 1.6)
            .allowsHitTesting(false)
    }

    private var processing: some View {
        VStack(spacing: 17) {
            ProgressView().controlSize(.regular).tint(Color.iris)
            Text(L("正在本机扫描", "Scanning on this Mac"))
                .font(.system(size: 20, weight: .medium)).foregroundStyle(Color.ink)
            Text(L("图片识别和多页文档可能需要更多时间。", "Images and longer documents can take more time.")).small()
            Button(L("取消扫描", "Cancel scan")) { w.resetDoc() }
                .buttonStyle(CTA()).keyboardShortcut(.cancelAction).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 364)
        .panel()
    }

    private func review(_ file: ScannedDocument) -> some View {
        let selection = file.findings.filter { w.docSelected.contains($0.id) }
        let supportsRecovery = RecoveryAttachment.supported.contains(file.outputExtension)
        return VStack(alignment: .leading, spacing: 20) {
            fileInfo(file)
            rule
            VStack(alignment: .leading, spacing: 15) {
                if file.findings.count > 10 {
                    ScrollView {
                        ReviewList(items: file.findings, chosen: $w.docSelected).padding(.trailing, 10)
                    }.frame(height: 222)
                } else {
                    ReviewList(items: file.findings, chosen: $w.docSelected)
                }
                addTerm(file)
            }.disabled(w.busy)
            rule
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(L("脱敏文本摘录", "Protected text extract")).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button { makingPreview = true; w.exportDoc(recovery: false, review: true) } label: {
                        Label(L("预览文件副本", "Preview file"), systemImage: "eye")
                            .font(.system(size: 13, weight: .medium))
                    }.buttonStyle(.plain).foregroundStyle(Color.iris).disabled(w.busy)
                }
                DocText(value: redact(file.text, findings: selection)).frame(height: 126)
                if file.warnings.isEmpty {
                    Text(L("分享前，请在文件预览中核对实际排版和替换结果。", "Open the file preview to check layout and replacements before sharing.")).small()
                } else {
                    ForEach(file.warnings, id: \.self) { warning in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "info.circle").foregroundStyle(Color.secondaryInk).accessibilityHidden(true)
                            Text(warning).small()
                        }
                    }
                }
            }
            rule
            HStack(alignment: .center, spacing: 20) {
                if supportsRecovery {
                    Toggle(isOn: $recover) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("附加加密原件", "Include encrypted original"))
                                .font(.system(size: 14, weight: .medium))
                            Text(L("可在这台 Mac 上恢复完整文件。", "Recover the full file on this Mac.")).small()
                        }
                    }.toggleStyle(.checkbox)
                } else {
                    Text(L("此格式不支持附加原件，可另存密码备份。", "Use a separate password backup for this format.")).small()
                }
                Spacer(minLength: 0)
                Button { makingPreview = false; w.exportDoc(recovery: recover && supportsRecovery) } label: {
                    Label(L("另存脱敏副本", "Save protected copy"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(CTA(primary: true))
                .fixedSize()
                .keyboardShortcut("s", modifiers: .command)
            }
            .disabled(w.busy)
            if w.busy {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(makingPreview ? L("正在生成预览…", "Preparing preview…") : L("正在写入副本…", "Saving copy…")).small()
                }
            } else if let url = w.savedURL {
                HStack(spacing: 9) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.greenInk)
                    Text(L("已保存", "Saved")).fontWeight(.medium)
                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.secondaryInk)
                    Spacer()
                    Button(L("在访达中显示", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }.buttonStyle(.plain).foregroundStyle(Color.iris)
                }.font(.system(size: 13))
            }
            rule
            BackupForm(source: RecoveryRecord(filename: file.source.lastPathComponent, original: file.originalData, selected: selection))
                .disabled(w.busy)
        }
        .panel(24)
    }

    private func fileInfo(_ file: ScannedDocument) -> some View {
        let original = file.source.pathExtension.uppercased()
        let output = file.outputExtension.uppercased()
        let format = original == output ? original : original + "  →  " + output
        return HStack(spacing: 15) {
            Image(systemName: output == "PNG" ? "photo" : output == "XLSX" ? "tablecells" : "doc.text")
                .font(.system(size: 26, weight: .light)).foregroundStyle(Color.iris)
                .frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(file.source.lastPathComponent)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(file.source.lastPathComponent)
                Text(format + "   ·   " + file.originalData.count.formatted(.byteCount(style: .file)))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk)
            }
            Spacer(minLength: 8)
            Button(L("更换文件", "Change file")) { w.openFile(begin) }.buttonStyle(CTA()).disabled(w.busy)
            Button {
                temporary = ""
                addingTerm = false
                w.resetDoc()
            } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .medium))
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.secondaryInk)
            .help(L("关闭文件", "Close file"))
            .accessibilityLabel(L("关闭文件", "Close file"))
            .disabled(w.busy)
        }
    }

    @ViewBuilder private func addTerm(_ file: ScannedDocument) -> some View {
        if addingTerm {
            HStack(spacing: 12) {
                TextField(L("输入姓名、项目代号或其他关键词", "Enter a name, project code or phrase"), text: $temporary)
                    .textFieldStyle(.plain)
                    .focused($termFocused)
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(Color.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(termFocused ? Color.iris : Color.hairline))
                    .onSubmit { rescan(file) }
                Button(L("添加并重扫", "Add and rescan")) { rescan(file) }
                    .buttonStyle(CTA()).disabled(term.isEmpty)
                Button(L("取消", "Cancel")) { addingTerm = false; temporary = "" }
                    .buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
            }.onAppear { termFocused = true }
        } else {
            Button { addingTerm = true } label: {
                Label(L("添加临时标签", "Add temporary term"), systemImage: "plus")
                    .font(.system(size: 13, weight: .medium))
            }.buttonStyle(.plain).foregroundStyle(Color.iris)
        }
    }

    private var term: String { temporary.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func rescan(_ file: ScannedDocument) {
        guard !term.isEmpty, !w.busy else { return }
        w.terms += (w.terms.isEmpty ? "" : "\n") + term
        w.rescan()
        begin(file.source)
    }

    private var rule: some View { Rectangle().fill(Color.hairline).frame(height: 1) }
}

/// The three sheets share one fold geometry. Their edges separate slightly on a valid drag.
private struct FileStackArt: View {
    let raised: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var dark: Bool { scheme == .dark }
    private var lift: Bool { raised && !reduceMotion }

    var body: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(dark ? 0.45 : 0.11))
                .frame(width: 148, height: 12)
                .blur(radius: 10)
                .offset(y: 67)
            page(colors: [Color.iris.opacity(0.56), Color.iris.opacity(0.14)])
                .rotationEffect(.degrees(lift ? -21 : -15))
                .offset(x: lift ? -40 : -32, y: 4)
            page(colors: [Color.ink.opacity(dark ? 0.25 : 0.14), Color.panel.opacity(0.95)])
                .rotationEffect(.degrees(lift ? 21 : 15))
                .offset(x: lift ? 40 : 32, y: 4)
            page(colors: dark ? [Color(white: 0.46), Color(white: 0.27), Color(white: 0.2)]
                              : [.white, Color(white: 0.973), Color(white: 0.906)])
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 9) {
                        Capsule().fill(Color.ink.opacity(0.68)).frame(width: 27, height: 3.5)
                        Capsule().fill(Color.ink.opacity(0.25)).frame(width: 50, height: 2)
                        HStack(spacing: 4) {
                            Capsule().fill(Color.ink.opacity(0.24)).frame(width: 14, height: 2)
                            RoundedRectangle(cornerRadius: 1.7).fill(Color.iris.opacity(0.85)).frame(width: 33, height: 6)
                        }
                        Capsule().fill(Color.ink.opacity(0.25)).frame(width: 43, height: 2)
                        Capsule().fill(Color.ink.opacity(0.18)).frame(width: 22, height: 2)
                    }.padding(.leading, 17).padding(.top, 33)
                }
                .offset(y: lift ? -14 : -6)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color.iris, Color.iris.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(.white.opacity(0.36), lineWidth: 0.9))
                    .shadow(color: Color.black.opacity(0.18), radius: 5, y: 4)
                Image(systemName: raised ? "arrow.down" : "lock.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(dark ? Color.canvas : .white)
            }
            .frame(width: 38, height: 38).offset(x: 38, y: lift ? 29 : 38)
        }
        .frame(width: 208, height: 160)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func page(colors: [Color]) -> some View {
        FoldedPage()
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(FoldedPage().stroke(LinearGradient(colors: [.white.opacity(dark ? 0.48 : 0.9), Color.ink.opacity(0.14)], startPoint: .top, endPoint: .bottom), lineWidth: 0.85))
            .overlay(alignment: .topTrailing) {
                Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: 21, y: 21))
                    p.addLine(to: CGPoint(x: 6, y: 21))
                    p.addQuadCurve(to: CGPoint(x: 0, y: 15), control: CGPoint(x: 0, y: 21))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color.ink.opacity(0.10), Color.panel.opacity(0.85)], startPoint: .topTrailing, endPoint: .bottomLeading))
                .frame(width: 21, height: 21)
                .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)
            }
            .frame(width: 88, height: 114)
            .shadow(color: Color.black.opacity(dark ? 0.25 : 0.09), radius: 7, x: 1, y: 6)
    }
}

private struct FoldedPage: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, corner: CGFloat = 8
        var p = Path()
        p.move(to: CGPoint(x: corner, y: 0))
        p.addLine(to: CGPoint(x: w - 21, y: 0))
        p.addLine(to: CGPoint(x: w, y: 21))
        p.addLine(to: CGPoint(x: w, y: h - corner))
        p.addQuadCurve(to: CGPoint(x: w - corner, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: corner, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - corner), control: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: corner))
        p.addQuadCurve(to: CGPoint(x: corner, y: 0), control: CGPoint(x: 0, y: 0))
        p.closeSubpath()
        return p
    }
}
