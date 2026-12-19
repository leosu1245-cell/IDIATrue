import SwiftUI
import IDIACore

struct ReviewList: View {
    let items:[Finding]
    @Binding var chosen:Set<UUID>
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:9) {
                Text(L("保护项目","Protect")).font(.system(size:15,weight:.semibold))
                Text("\(chosen.count) / \(items.count)").font(.system(size:13,weight:.medium,design:.rounded))
                    .monospacedDigit().foregroundStyle(Color.secondaryInk)
                Spacer()
                if !items.isEmpty {
                    Button(chosen.count == items.count ? L("取消全选","Deselect all") : L("全选","Select all")) {
                        chosen = chosen.count == items.count ? [] : Set(items.map(\.id))
                    }.buttonStyle(.plain).foregroundStyle(Color.iris)
                }
            }
            if items.isEmpty {
                Text(L("未发现匹配项。分享前请再核对一次。","No matches found. Review the content before sharing.")).small()
            } else {
                if chosen.count < items.count {
                    Label(L("未选中的内容会保留原文。","Unchecked items remain visible."),systemImage:"exclamationmark.triangle")
                        .foregroundStyle(Color.mauve)
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:262),spacing:12)],alignment:.leading,spacing:9) {
                    ForEach(items) { finding in
                        let on = chosen.contains(finding.id)
                        let value = finding.kind == "secret" ? "••••••••" : String(finding.value.prefix(100))
                        Button {
                            if on { chosen.remove(finding.id) } else { chosen.insert(finding.id) }
                        } label:{
                            HStack(spacing:10) {
                                Image(systemName:on ? "checkmark.circle.fill":"circle")
                                    .font(.system(size:17)).foregroundStyle(on ? Color.iris:Color.secondaryInk)
                                Text(kindName(finding.kind)).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.secondaryInk)
                                Text(value).lineLimit(1).truncationMode(.middle).font(.system(size:13.5)).foregroundStyle(Color.ink)
                                Spacer(minLength:0)
                            }.padding(.horizontal,13).frame(height:44)
                                .background(on ? Color.mist:Color.inset,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                        }.buttonStyle(SurfaceAction()).help(value)
                            .accessibilityLabel(kindName(finding.kind)+" "+value)
                            .accessibilityValue(on ? L("已选择","Selected"):L("未选择","Not selected"))
                            .accessibilityAddTraits(on ? .isSelected:[])
                    }
                }
            }
        }
    }
}

struct Scrubber: View {
    @EnvironmentObject private var w:Workspace
    @State private var showTerms = false
    @State private var confirming: Bool?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) var reduced
    private var draftBinding: Binding<String> {
        Binding(get:{w.draft},set:{ value in w.replaceDraft(value) })
    }

    var body:some View {
        GeometryReader { area in
            VStack(alignment:.leading,spacing:21) {
                HStack(alignment:.center,spacing:12) {
                    Header(Route.text.title,"")
                    if !w.draft.isEmpty {
                        Button(L("清空","Clear")) { w.replaceDraft(""); focused = true }
                            .buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
                    }
                    Button { w.pasteDraft() } label:{ Label(L("粘贴","Paste"),systemImage:"doc.on.clipboard") }
                        .buttonStyle(CTA()).fixedSize()
                }.frame(height:48)
                HStack(spacing:0) {
                    original
                    Color.hairline.frame(width:0.75)
                    preview
                }.frame(height:max(205,min(620,area.size.height*0.473)))
                    .background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
                    .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.hairline,lineWidth:0.8))
                    .overlay(alignment:.center) {
                        Image(systemName:"arrow.right").font(.system(size:13,weight:.medium)).foregroundStyle(Color.secondaryInk)
                            .frame(width:31,height:31).background(Color.panel,in:Circle())
                            .overlay(Circle().strokeBorder(Color.hairline,lineWidth:1)).allowsHitTesting(false)
                    }
                review
                controls
            }.padding(.top,8).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        }
        .alert(L("部分信息仍为原文","Some values are still visible"),isPresented:Binding(get:{ confirming != nil },set:{ if !$0 { confirming = nil } }),presenting:confirming) { recovery in
            Button(L("返回检查","Review"),role:.cancel) {}
            Button(L("仍然复制","Copy anyway")) { w.copyProtected(recoverable:recovery) }
        } message:{ _ in Text(L("未选中的 \(w.findings.count-w.selected.count) 项会以明文复制。","\(w.findings.count-w.selected.count) unchecked items will remain visible.")) }
    }

    private var original:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(L("原始文本","Original")).font(.system(size:15,weight:.semibold))
                Spacer()
                Text(L("\(w.draft.count) 字符","\(w.draft.count) characters")).font(.system(size:12,design:.rounded)).foregroundStyle(Color.secondaryInk)
            }.frame(height:25).padding(.bottom,16)
            ZStack(alignment:.topLeading) {
                if w.draft.isEmpty {
                    Text(L("输入或粘贴文本，自动检查敏感内容…","Type or paste text to check it automatically…"))
                        .foregroundStyle(Color.secondaryInk).allowsHitTesting(false)
                }
                TextEditor(text:draftBinding).scrollContentBackground(.hidden).focused($focused)
                    .padding(.horizontal,-5).accessibilityLabel(L("原始文本","Original text"))
            }.font(.system(size:16)).lineSpacing(7)
        }.padding(23).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .overlay(alignment:.topLeading) {
                if focused { Color.iris.frame(width:20,height:2).padding(.leading,23) }
            }
    }

    private var preview:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Label(L("脱敏预览","Protected preview"),systemImage:"checkmark.shield").font(.system(size:15,weight:.semibold)).foregroundStyle(Color.iris)
                Spacer()
                if w.scanning { ProgressView().controlSize(.small) }
                else if w.canCopy { Text(L("替换 \(w.selected.count) 项","\(w.selected.count) replaced")).font(.system(size:12)).foregroundStyle(Color.secondaryInk) }
            }.frame(height:25)
            if w.draft.isEmpty {
                Text(L("替换结果会在这里同步显示。","Protected text will appear here.")).foregroundStyle(Color.secondaryInk)
                    .font(.system(size:16))
            } else if w.canCopy {
                ScrollView {
                    markedPreview.frame(maxWidth:.infinity,alignment:.leading)
                        .font(.system(size:16)).lineSpacing(7).textSelection(.enabled)
                    if w.draft.utf16.count > 60000 {
                        Text(L("长文本仅显示开头部分，复制时包含完整结果。","Preview shortened. Copy includes the full result.")).small().padding(.top,10)
                    }
                }
            }
        }.padding(23).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color.iris.opacity(0.034))
    }
    private var markedPreview: Text {
        if w.findings.count > 320 || w.draft.utf16.count > 60000 { return Text(String(w.output.prefix(60000))) }
        let str = w.draft as NSString
        var result = AttributedString()
        var start = 0
        for f in w.chosen {
            guard f.range.location >= start, NSMaxRange(f.range) <= str.length, str.substring(with:f.range) == f.value else { return Text("…") }
            result += AttributedString(str.substring(with:NSRange(location:start,length:f.range.location-start)))
            var mark = AttributedString(f.token)
            mark.foregroundColor = Color.iris
            mark.font = .system(size:14,weight:.medium,design:.monospaced)
            result += mark
            start = NSMaxRange(f.range)
        }
        result += AttributedString(str.substring(from:start))
        return Text(result)
    }

    private var review: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                if w.scanning { Text(L("正在本机检查…","Checking locally…")).small() }
                else if !w.rulesOK { Label(L("无法读取标签，已暂停预览和复制。","Couldn’t load tags. Preview and copy are paused."),systemImage:"exclamationmark.triangle").foregroundStyle(Color.mauve) }
                else if w.textTooLong { Text(L("文本太长，请用文件扫描。","Use the file scanner for large text.")).foregroundStyle(Color.mauve) }
                else if w.draft.isEmpty { Text(L("支持邮箱、电话、证件号及密钥等信息","Check for emails, phone numbers, IDs and credentials")).small() }
                else if w.activeTerms.isEmpty { Text(L("姓名和项目代号可通过临时标签保护","Add temporary tags for names and project codes")).small() }
                else { Text(L("已启用 \(w.activeTerms.count) 个自定义词","\(w.activeTerms.count) custom terms active")).small() }
                Spacer()
                Button { showTerms = true } label:{
                    Label(L("临时标签","Temporary tags"),systemImage:"plus.circle")
                }.buttonStyle(.plain).foregroundStyle(Color.iris).popover(isPresented:$showTerms,arrowEdge:.bottom) {
                    TemporaryTerms().environmentObject(w)
                }
            }
            if w.canCopy {
                ScrollView {
                    ReviewList(items:w.findings,chosen:$w.selected).padding(.vertical,4)
                }
            } else if w.draft.isEmpty {
                HStack(spacing:14) {
                    Image(systemName:"text.magnifyingglass").font(.system(size:24,weight:.light)).foregroundStyle(Color.iris)
                    Text(L("想先看看效果？可以使用虚构联系人试一试。","Try the scanner with a fictional contact.")).small()
                    Spacer()
                    Button(L("填入示例","Try example")) { w.offerDraft(w.sample) }.buttonStyle(CTA())
                }.panel(16)
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    private var controls:some View {
        VStack(spacing:17) {
            Color.hairline.frame(height:0.75)
            HStack(spacing:12) {
                Label(L("仅在本机处理","Processed locally"),systemImage:"lock").font(.system(size:12.5)).foregroundStyle(Color.secondaryInk)
                Spacer()
                Button { copy(true) } label:{ Label(L("复制并附加恢复数据","Copy with recovery"),systemImage:"lock.doc") }
                    .buttonStyle(CTA()).help(L("一并复制完整原文的加密副本","Includes an encrypted copy of the full original"))
                    .accessibilityHint(L("一并复制完整原文的加密副本","Includes an encrypted copy of the full original"))
                Button { copy(false) } label:{ Label(L("复制脱敏文本","Copy protected text"),systemImage:"doc.on.doc") }
                    .buttonStyle(CTA(primary:true)).keyboardShortcut("c",modifiers:[.command,.shift])
            }.disabled(!w.canCopy)
        }
    }
    private func copy(_ withRecovery:Bool) {
        if w.selected.count < w.findings.count { confirming = withRecovery }
        else { w.copyProtected(recoverable:withRecovery) }
    }
}

private struct TemporaryTerms:View {
    @EnvironmentObject private var w:Workspace
    @Environment(\.dismiss) var dismiss
    @State private var terms = ""
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("临时标签","Temporary tags")).font(.headline)
            Text(L("每行一个词语，仅在当前工作区使用。","One per line. These terms stay in this workspace.")).small()
            Input(text:$terms,hint:L("姓名、项目名或其他词语","Names, projects or phrases")).frame(height:120)
            HStack {
                Button(L("取消","Cancel")) { dismiss() }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("应用","Apply")) {
                    w.terms = terms.split(separator:"\n").map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }.joined(separator:"\n")
                    w.rescan()
                    if let file = w.doc?.source { w.refreshDocument(file) }
                    dismiss()
                }.buttonStyle(CTA(primary:true)).keyboardShortcut(.defaultAction)
            }
        }.frame(width:305).padding(20).onAppear { terms = w.terms }
    }
}
