import SwiftUI
import IDIACore

struct Shell: View {
    @EnvironmentObject private var w:Workspace
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @AppStorage("sidebarCompact") private var compact = false
    @AppStorage("theme") private var theme = "night"
    @State private var previous: [Route] = []
    @State private var replaying = false

    var body: some View {
        HStack(spacing:0) {
            GeometryReader { size in sidebar(short: size.size.height < 751) }
                .frame(width:compact ? 78:213)
            Color.hairline.opacity(0.65).frame(width:0.75)
            GeometryReader { area in
                let pad = min(58, max(32, area.size.width * 0.049))
                ZStack(alignment:.top) {
                    if w.route == .home {
                        Overview(height:area.size.height, padding:pad)
                    } else {
                        VStack(spacing:0) {
                            Color.clear.frame(height:61)
                            if w.route == .text {
                                Scrubber().padding(.horizontal,pad).padding(.bottom,30)
                                    .frame(maxWidth:1120).frame(maxWidth:.infinity)
                            } else {
                                ScrollView {
                                    page.frame(maxWidth:1030, alignment:.leading)
                                        .padding(.horizontal,pad).padding(.top,13).padding(.bottom,40)
                                        .frame(maxWidth:.infinity)
                                }.id(w.route)
                            }
                        }
                    }
                    toolbar
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            }.background(Color.canvas)
        }.background(Color.canvas)
        .foregroundStyle(Color.ink).tint(Color.iris)
        .frame(minWidth:980,minHeight:698).ignoresSafeArea(.container,edges:.top)
        .overlay(alignment:.bottom) {
            if let message = w.message {
                Button { w.message = nil } label: {
                    HStack(spacing:18) {
                        Text(message).multilineTextAlignment(.leading).lineLimit(5)
                        Image(systemName:"xmark").font(.system(size:10,weight:.bold))
                    }.font(.system(size:13,weight:.medium)).padding(.horizontal,18).padding(.vertical,13)
                        .foregroundStyle(Color.canvas).background(Color.ink,in:RoundedRectangle(cornerRadius:13,style:.continuous))
                        .shadow(color:.black.opacity(0.2),radius:12,y:4)
                }.buttonStyle(.plain).padding(20).transition(.opacity.combined(with:.offset(y:reduced ? 0:7)))
            }
        }
        .animation(reduced ? nil:.easeOut(duration:0.17),value:w.message)
        .onChange(of:w.route) { old, _ in
            if !replaying { previous = Array((previous+[old]).suffix(24)) }
            replaying = false
            if old == .restore { w.lock() }
            if old == .files { w.preview.clear() }
            w.message = nil
        }
        .sheet(isPresented:$w.tour) { Tour() }
        .sheet(isPresented:$w.searchOpen) { Switcher().environmentObject(w) }
        .alert(L("替换当前草稿？","Replace this draft?"),isPresented:Binding(get:{w.pendingDraft != nil},set:{ if !$0 { w.pendingDraft = nil } }),presenting:w.pendingDraft) { proposed in
            Button(L("取消","Cancel"),role:.cancel) {}
            Button(L("替换","Replace"),role:.destructive) { w.replaceDraft(proposed) }
        } message: { _ in Text(L("当前草稿还没有保存。","The current draft has not been saved.")) }
        .alert(L("清空并锁定工作区？","Clear and lock the workspace?"),isPresented:$w.confirmLock) {
            Button(L("取消","Cancel"),role:.cancel) {}
            Button(L("清空并锁定","Clear and lock"),role:.destructive) { w.clearWorkspace() }
        } message:{ Text(L("草稿、临时标签和预览会被清除。已保存的文件和剪贴板不会改变。","Clears drafts, temporary terms and previews. Saved files and clipboard contents stay intact.")) }
    }

    @ViewBuilder private var page: some View {
        switch w.route {
        case .files: FilesView()
        case .restore: RestoreView()
        case .tags: TagsView()
        case .gateway: GatewayView()
        case .browser: BrowserView()
        case .desktop: DesktopView()
        case .settings: SettingsView()
        case .home,.text: EmptyView()
        }
    }

    private var toolbar:some View {
        HStack(spacing:5) {
            ToolIcon(icon:"sidebar.left",name:compact ? L("展开侧栏","Show labels") : L("收起侧栏","Collapse sidebar")) {
                withAnimation(reduced ? nil : .easeInOut(duration:0.2)) { compact.toggle() }
            }.keyboardShortcut("s",modifiers:[.control,.command])
            if w.route != .home {
                ToolIcon(icon:"chevron.left",name:L("返回","Back"),size:14) {
                    if let page = previous.popLast() { replaying = true; w.route = page }
                    else { w.route = .home }
                }.keyboardShortcut("[",modifiers:.command)
            }
            Spacer()
            ToolIcon(icon:scheme == .dark ? "sun.max" : "moon",name:scheme == .dark ? L("切换浅色外观","Switch to light") : L("切换深色外观","Switch to dark")) {
                theme = scheme == .dark ? "day" : "night"
            }
            ToolIcon(icon:"lock", name:L("清空并锁定","Clear and lock")) { w.confirmLock = true }
            ToolIcon(icon:"questionmark.circle",name:L("交互指南","Guided demo"),size:17) { w.tour = true }
        }.padding(.leading,21).padding(.trailing,26).frame(height:58)
    }

    private func sidebar(short:Bool) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Button { w.route = .home } label: {
                Brand(compact:compact).padding(.horizontal,compact ? 0:11).frame(maxWidth:.infinity,alignment:compact ? .center : .leading)
            }.buttonStyle(.plain).padding(.bottom,short ? 14:23)
            Button { w.searchOpen = true } label:{
                HStack(spacing:11) {
                    Image(systemName:"magnifyingglass").font(.system(size:14,weight:.medium)).frame(width:19)
                    if !compact {
                        Text(L("快速前往","Quick switch")).font(.system(size:13))
                        Spacer()
                        Text("⌘K").font(.system(size:11,weight:.medium,design:.rounded))
                    }
                }.foregroundStyle(Color.secondaryInk).padding(.horizontal,12)
                    .frame(maxWidth:.infinity).frame(height:35)
                    .background(Color.ink.opacity(0.05),in:RoundedRectangle(cornerRadius:9,style:.continuous))
            }.buttonStyle(SurfaceAction()).help(L("快速前往  ⌘K","Quick switch  ⌘K"))
                .accessibilityLabel(L("快速前往","Quick switch")).padding(.bottom,short ? 8:13)
            link(.home)
            heading(L("工作区","Workspace"),short)
            ForEach([Route.text,.files,.restore,.tags]) { link($0) }
            heading(L("隐私保护","Protection"),short)
            ForEach([Route.gateway,.browser,.desktop]) { link($0) }
            Spacer(minLength:12)
            link(.settings)
            if !compact {
                Rectangle().fill(Color.hairline).frame(height:0.75).padding(.horizontal,11).padding(.vertical,10)
                Link(destination:URL(string:"https://idia.cc/")!) {
                    HStack(spacing:4) {
                        Text("IDIA").fontWeight(.semibold)
                        Text("by IORA")
                        Spacer()
                        Image(systemName:"arrow.up.right").font(.system(size:11,weight:.medium))
                    }.padding(.horizontal,12).frame(height:26).foregroundStyle(Color.secondaryInk).font(.system(size:12))
                }.buttonStyle(SurfaceAction()).help("idia.cc")
            }
        }.padding(.horizontal,compact ? 11:15).padding(.top,49).padding(.bottom,19)
            .frame(width:compact ? 78:213).frame(maxHeight:.infinity,alignment:.top).background(Color.rail)
    }

    @ViewBuilder private func heading(_ title:String,_ short:Bool) -> some View {
        if compact {
            Color.hairline.frame(height:1).padding(.horizontal,7).padding(.vertical,10)
        } else {
            Text(title).font(.system(size:11.5,weight:.medium)).tracking(0.4).foregroundStyle(Color.secondaryInk)
                .padding(.leading,13).padding(.top,short ? 11:21).padding(.bottom,6)
        }
    }

    private func link(_ item:Route) -> some View {
        let active = w.route == item
        return Button {
            w.route = item
        } label:{
            HStack(spacing:12) {
                Image(systemName:item.icon).font(.system(size:16,weight:active ? .semibold:.regular))
                    .frame(width:19).foregroundStyle(active ? Color.iris:Color.secondaryInk)
                    .accessibilityHidden(true)
                if !compact {
                    Text(item.title).font(.system(size:14,weight:active ? .semibold:.regular)).lineLimit(1)
                    Spacer(minLength:0)
                    if item == .files && w.busy { ProgressView().controlSize(.small) }
                }
            }.padding(.horizontal,13).frame(maxWidth:.infinity).frame(height:40)
                .foregroundStyle(active ? Color.iris:Color.ink.opacity(0.88))
        }.buttonStyle(SurfaceAction(selected:active)).accessibilityLabel(item.title)
            .accessibilityAddTraits(active ? .isSelected:[]).help("\(item.title)  ⌘\(item.id+1)")
    }
}

private struct Switcher:View {
    @EnvironmentObject var w:Workspace
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused:Bool
    private var matches:[Route] {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let aliases = ["overview home 隐私 总览","text 文本 脱敏 paste","doc pdf scan 文件","restore 解密 还原",
                       "tag 词库 标签","gateway MCP agent 网关 代理 保护 防护 AI 记录 文件夹","browser 浏览器","desktop 桌面 应用 授权","preferences settings 设置"]
        return Route.allCases.filter { term.isEmpty || ("\($0.title) \(aliases[$0.id])").localizedCaseInsensitiveContains(term) }
    }
    var body:some View {
        VStack(spacing:12) {
            HStack(spacing:13) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.secondaryInk)
                TextField(L("搜索功能","Find a tool"),text:$query).textFieldStyle(.plain).focused($focused)
                    .onSubmit { if matches.indices.contains(selection) { go(matches[selection]) } }
                    .onKeyPress(.downArrow) { move(1);return .handled }
                    .onKeyPress(.upArrow) { move(-1);return .handled }
                Button { dismiss() } label:{ Text("esc").font(.system(size:12,design:.monospaced)).foregroundStyle(Color.secondaryInk) }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }.font(.system(size:18)).padding(12)
            Divider()
            VStack(spacing:2) {
                if matches.isEmpty { Text(L("找不到匹配的功能","No matching tools")).small().padding(24) }
                ForEach(Array(matches.enumerated()),id:\.element) { index,item in
                    Button { go(item) } label:{
                        HStack(spacing:12) {
                            Image(systemName:item.icon).frame(width:20).foregroundStyle(Color.iris)
                            Text(item.title)
                            Spacer()
                            Text("⌘\(item.id+1)").font(.system(size:12,design:.rounded)).foregroundStyle(Color.secondaryInk)
                        }.padding(.horizontal,14).frame(height:39)
                    }.buttonStyle(SurfaceAction(selected:selection == index))
                }
            }
        }.padding(16).frame(width:480).background(Color.panel).foregroundStyle(Color.ink)
            .onAppear { focused = true }.onChange(of:query) { _,_ in selection = 0 }
    }
    func move(_ step:Int) { let total = matches.count; if total > 0 { selection = (selection+step+total)%total } }
    func go(_ item:Route) { dismiss(); w.route = item }
}
