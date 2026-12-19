import SwiftUI
import IDIACore
import IDIAFiles

/// The studio image is packaged with the app, so the privacy center never fetches remote content.
private enum Studio {
    static func image(_ name:String) -> NSImage? {
        if let local = Bundle.main.url(forResource:name,withExtension:"png",subdirectory:"Studio") {
            return NSImage(contentsOf:local)
        }
        #if DEBUG
        let package = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Studio/\(name).png")
        return NSImage(contentsOf:package)
        #else
        return nil
        #endif
    }
    static let night = image("Night")
    static let day = image("Day")
}

struct StudioShield:View {
    @Environment(\.colorScheme) var appearance
    var body:some View {
        Group {
            if let picture = appearance == .dark ? Studio.night:Studio.day {
                Image(nsImage:picture).resizable().interpolation(.high).scaledToFit()
                    .mask {
                        let edge = Gradient(stops:[
                            .init(color:.clear,location:0),.init(color:.black,location:0.29),
                            .init(color:.black,location:0.72),.init(color:.clear,location:1)
                        ])
                        LinearGradient(gradient:edge,startPoint:.leading,endPoint:.trailing)
                            .mask(LinearGradient(stops:[
                                .init(color:.clear,location:0),.init(color:.black,location:0.115),
                                .init(color:.black,location:0.86),.init(color:.clear,location:1)
                            ],startPoint:.top,endPoint:.bottom))
                    }
            } else {
                Image(systemName:"checkmark.shield").resizable().scaledToFit().foregroundStyle(Color.iris).padding(38)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct Overview:View {
    let height:CGFloat
    let padding:CGFloat
    @EnvironmentObject private var w:Workspace
    @EnvironmentObject private var monitor:DesktopWatcher
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hoveringFile = false
    @State private var browserReady = false
    @State private var gatewayReady = false
    @State private var appeared = false
    private var compact:Bool { height < 750 }
    private var studioHeight:CGFloat { min(406,max(270,height*0.43)) }
    private var enabled:Int { monitor.apps.filter(\.enabled).count }
    private var reminder:String {
        if !monitor.scanned { return L("识别中","Checking") }
        if enabled == 0 { return L("未开启","Off") }
        if !monitor.trusted { return L("需要授权","Needs permission") }
        return L("已开启 \(enabled) 个应用","\(enabled) enabled")
    }

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                hero
                quickActions.padding(.horizontal,padding)
                connections.padding(.top,compact ? 23:33).padding(.horizontal,padding)
            }.frame(maxWidth:1140).frame(maxWidth:.infinity)
                .padding(.bottom,24)
        }
        .onAppear {
            checkConnections()
            withAnimation(reduced ? nil:.easeOut(duration:0.45)) { appeared = true }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in checkConnections() }
        .dropDestination(for:URL.self) { urls,_ in
            guard urls.count == 1, let url = urls.first, url.isFileURL,
                  DocumentEngine.supportedExtensions.contains(url.pathExtension.lowercased()), !w.busy else {
                w.notice(L("请拖入一个受支持的本地文件。","Drop one supported local file.")); return false
            }
            w.scan(url);return true
        } isTargeted:{ hoveringFile = $0 }
        .overlay {
            if hoveringFile {
                RoundedRectangle(cornerRadius:24).fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius:24).strokeBorder(Color.iris,lineWidth:2))
                    .overlay(Label(L("松开以扫描文件","Drop to scan"),systemImage:"doc.viewfinder").font(.title2.weight(.medium)))
                    .padding(22).allowsHitTesting(false)
            }
        }
    }

    private var hero:some View {
        GeometryReader { geo in
            ZStack(alignment:.leading) {
                StudioShield().frame(width:min(geo.size.width*0.62,studioHeight*1.40))
                    .opacity(appeared || reduced ? 1:0.6)
                    .position(x:geo.size.width*0.711,y:geo.size.height*0.53 + (appeared || reduced ? 0:5))
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:8) {
                        Circle().fill(w.rulesOK ? Color.greenInk:Color.mauve).frame(width:7,height:7)
                        Text(w.rulesOK ? L("本地扫描已就绪","Local scanner ready"):L("标签库需要检查","Review your tag library"))
                            .font(.system(size:13,weight:.medium)).foregroundStyle(Color.secondaryInk)
                    }
                    Text(Route.home.title).font(.system(size:compact ? 37:43,weight:.semibold)).tracking(-1.3)
                        .foregroundStyle(Color.navy).padding(.top,14)
                        .accessibilityAddTraits(.isHeader)
                    Text(L("在这台 Mac 上检查你要分享的内容。","Review what you share, on this Mac."))
                        .font(.system(size:15)).foregroundStyle(Color.secondaryInk).padding(.top,8)
                    Button { w.route = .text } label:{
                        HStack(spacing:24) {
                            Text(!w.draft.isEmpty ? L("继续检查","Resume review"):L("检查文本","Review text"))
                            Image(systemName:"arrow.right").font(.system(size:13,weight:.semibold))
                        }.frame(minHeight:43).padding(.horizontal,4)
                    }.buttonStyle(CTA(primary:true)).padding(.top,compact ? 22:28)
                }.padding(.leading,padding+3).offset(y:11)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        }.frame(height:studioHeight)
    }

    private var quickActions:some View {
        HStack(spacing:0) {
            action("doc.on.clipboard",L("粘贴并检查","Paste and scan")) { w.pasteDraft() }
            divider
            action("doc.viewfinder",L("扫描文件","Scan a file")) {
                if w.busy || w.doc != nil { w.route = .files } else { w.openFile(w.scan) }
            }
            divider
            action("lock.open",L("解密还原","Restore")) { w.route = .restore }
            divider
            action("tag",L("管理标签","Manage tags")) { w.route = .tags }
        }.padding(5).background(Color.panel,in:RoundedRectangle(cornerRadius:19,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(Color.hairline.opacity(0.65),lineWidth:0.7))
    }
    private var divider:some View { Rectangle().fill(Color.hairline).frame(width:0.75,height:40) }
    private func action(_ symbol:String,_ title:String,_ task:@escaping ()->Void) -> some View {
        Button(action:task) {
            VStack(spacing:10) {
                Image(systemName:symbol).font(.system(size:23,weight:.regular))
                    .frame(height:27).foregroundStyle(Color.iris).accessibilityHidden(true)
                Text(title).font(.system(size:13.5,weight:.medium)).lineLimit(1)
            }.frame(maxWidth:.infinity).frame(height:compact ? 80:91)
        }.buttonStyle(SurfaceAction(radius:15))
    }

    private var connections:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(L("保护与连接","Protection & connections")).font(.system(size:19,weight:.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { w.tour = true } label:{
                    HStack(spacing:6) {
                        Image(systemName:"play.circle").font(.system(size:14))
                        Text(L("使用指南","Take the tour")).font(.system(size:12.5,weight:.medium))
                    }.foregroundStyle(Color.secondaryInk).padding(.vertical,7).padding(.horizontal,8)
                }.buttonStyle(SurfaceAction())
            }.padding(.horizontal,2).padding(.bottom,compact ? 6:12)
            if monitor.needsPermission {
                DraftAccess().padding(.horizontal, 7).padding(.vertical, 12)
                separator
            }
            line(.gateway,L("内置隐私规则，自动识别常用 Agent","Built-in rules and automatic agent detection"),
                 gatewayReady ? L("查看防护","View coverage"):L("组件不可用","Unavailable"))
            separator
            line(.browser,L("审查网页中的草稿与附件","Review drafts and attachments on supported sites"),
                 browserReady ? L("扩展已准备","Files ready"):L("设置扩展","Set up extension"))
            separator
            line(.desktop,L("管理本机应用的输入提醒","Manage alerts in desktop apps"),reminder)
        }
    }

    private var separator:some View { Color.hairline.opacity(0.8).frame(height:0.75).padding(.leading,54) }
    private func line(_ page:Route,_ detail:String,_ state:String) -> some View {
        Button { w.route = page } label:{
            HStack(spacing:17) {
                Image(systemName:page.icon).font(.system(size:21,weight:.regular))
                    .frame(width:29).foregroundStyle(Color.ink.opacity(0.85)).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:5) {
                    Text(page.title).font(.system(size:15,weight:.medium))
                    Text(detail).font(.system(size:12.5)).foregroundStyle(Color.secondaryInk).lineLimit(2)
                }
                Spacer()
                Text(state).font(.system(size:13)).foregroundStyle(Color.secondaryInk)
                Image(systemName:"chevron.right").font(.system(size:12,weight:.medium)).foregroundStyle(Color.secondaryInk)
            }.padding(.horizontal,9).frame(height:compact ? 66:min(85,height*0.091))
        }.buttonStyle(SurfaceAction(radius:12))
    }

    private func checkConnections() {
        let fm = FileManager.default
        let host = Bundle.main.executableURL?.deletingLastPathComponent()
        gatewayReady = host.map { fm.isExecutableFile(atPath:$0.appendingPathComponent("idia-mcp").path) } ?? false
        browserReady = ["chrome","firefox","edge","opera"].contains {
            fm.fileExists(atPath:RuleStore.folder.appendingPathComponent("Browser/\($0)/manifest.json").path)
        }
        monitor.refreshPermission()
    }
}
