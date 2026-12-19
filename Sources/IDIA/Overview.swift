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
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hoveringFile = false
    @EnvironmentObject private var folders: AgentFolders
    @State private var appeared = false
    private var compact:Bool { height < 750 }
    private var studioHeight:CGFloat { min(406,max(270,height*0.43)) }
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
            withAnimation(reduced ? nil:.easeOut(duration:0.45)) { appeared = true }
        }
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
                    Text(L("分享前，在本机隐藏敏感信息。","Hide sensitive details before sharing."))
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

    private var connections: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 15) {
            HStack {
                Text(Route.gateway.title).font(.system(size: 19, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { w.route = .gateway } label: {
                    HStack(spacing: 6) {
                        Text(L("查看防护","View protection"))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.iris).padding(.vertical, 6)
                }.buttonStyle(SurfaceAction())
            }
            VStack(alignment: .leading, spacing: compact ? 12 : 16) {
                if !folders.pending.isEmpty {
                    HStack(spacing: 13) {
                        Image(systemName: "hand.raised.fill").foregroundStyle(Color.iris)
                        Text(L("有 \(folders.pending.count) 份文件等你确认","\(folders.pending.count) files awaiting your review"))
                            .font(.system(size: 15, weight: .medium))
                        Spacer()
                        Button(L("去确认","Review")) { w.route = .gateway }.buttonStyle(CTA(primary: true))
                    }
                    Divider()
                }
                DraftAccess(showDetails: true)
                Divider()
                Button { w.route = .browser } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "globe").font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.iris).frame(width: 43, height: 43).background(Color.mist, in: Circle())
                        VStack(alignment: .leading, spacing: 5) {
                            Text(Route.browser.title).font(.system(size: 15, weight: .semibold))
                            Text(L("在支持的聊天网页中，发送前检查文字和附件。","Review text and attachments before sending on supported chat sites.")).small()
                        }
                        Spacer(minLength: 3)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.secondaryInk).padding(.trailing, 6)
                    }.contentShape(Rectangle())
                }.buttonStyle(SurfaceAction())
            }.panel(compact ? 15 : 20)
        }
    }
}
