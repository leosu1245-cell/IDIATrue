import SwiftUI
import IDIACore

func L(_ zh: String, _ en: String) -> String {
    switch UserDefaults.standard.string(forKey:"language") {
    case "en": return en
    case "zh-Hant": return zh.applyingTransform(StringTransform("Hans-Hant"), reverse:false) ?? zh
    default: return zh
    }
}

extension Color {
    init(rgb: Int) {
        self.init(.sRGB,red:Double(rgb >> 16 & 255)/255, green:Double(rgb >> 8 & 255)/255, blue:Double(rgb & 255)/255)
    }
    static func adaptive(_ day: Int, _ night: Int) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let hex = appearance.bestMatch(from:[.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255)/255,green: CGFloat(hex >> 8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
        })
    }
    // Light / graphite. Interaction colors are distinct from the colors used for text.
    static let navy = adaptive(0x182446,0xf5f5f8)
    static let ink = adaptive(0x1e2334,0xeeeef1)
    static let iris = adaptive(0x52498e,0xc3bbff)
    static let mauve = adaptive(0x8e476e,0xf4afcb)
    static let secondaryInk = adaptive(0x616678,0xa5a6b0)
    static let panel = adaptive(0xffffff,0x1c1d22)
    static let canvas = adaptive(0xf5f6fa,0x101115)
    static let rail = adaptive(0xecedf3,0x16171b)
    static let hairline = adaptive(0xdddfe8,0x313238)
    static let mist = adaptive(0xe9e8f5,0x2a293a)
    static let inset = adaptive(0xf5f6f9,0x15161a)
    static let greenInk = adaptive(0x247158,0x82d6ad)
    static let actionFill = adaptive(0x564f93,0xc5befc)
    static let actionInk = adaptive(0xffffff,0x211c3e)
    static let quietFill = adaptive(0xebeef4,0x2a2b31)
}

enum Route: Int, CaseIterable, Identifiable {
    case home, text, files, restore, tags, gateway, browser, desktop, settings
    var id: Int { rawValue }
    var title: String {
        [L("隐私中心","Privacy center"), L("文本脱敏","Text scrubber"), L("文件扫描","File scanner"),
         L("解密与还原","Restore"), L("自定义标签","Custom tags"), L("Agent 隐私防护","Agent privacy"),
         L("浏览器保护","Browser guard"), L("桌面提醒","Desktop alerts"), L("偏好设置","Preferences")][rawValue]
    }
    var icon: String {
        ["square.grid.2x2", "text.alignleft", "doc.viewfinder", "lock.open", "tag",
         "point.3.connected.trianglepath.dotted","globe","macwindow","gearshape"][rawValue]
    }
}

func kindName(_ kind: String) -> String {
    ["email":L("邮箱","Email"),"secret":L("密钥或密码","Credential"),"ip":L("IP 地址","IP address"),
     "phone":L("电话","Phone"),"id":L("身份证","National ID"),"ssn":"SSN","card":L("银行卡","Bank card"),
     "custom":L("标签","Custom")][kind] ?? kind
}

struct Brand: View {
    var compact = false
    var body: some View {
        HStack(spacing:11) {
            ZStack {
                Shield().stroke(LinearGradient(colors:[.iris,.iris.opacity(0.7)],startPoint:.topLeading,endPoint:.bottomTrailing),
                                style:.init(lineWidth:2.1,lineJoin:.round)).frame(width:24,height:28)
                Image(systemName:"checkmark").font(.system(size:12,weight:.bold)).foregroundStyle(Color.iris).offset(y:-0.5)
            }.frame(width:30,height:34).accessibilityHidden(true)
            if !compact {
                (Text("IDIA").foregroundColor(.ink) + Text(".").foregroundColor(.iris))
                    .font(.system(size:23,weight:.bold)).tracking(2.6)
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel("IDIA by IORA")
    }
}

struct Shield: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to:CGPoint(x:w/2,y:0))
        p.addLine(to:CGPoint(x:w,y:h*0.19))
        p.addLine(to:CGPoint(x:w,y:h*0.52))
        p.addCurve(to:CGPoint(x:w*0.5,y:h),control1:CGPoint(x:w,y:h*0.74),control2:CGPoint(x:w*0.72,y:h*0.89))
        p.addCurve(to:CGPoint(x:0,y:h*0.52),control1:CGPoint(x:w*0.28,y:h*0.89),control2:CGPoint(x:0,y:h*0.74))
        p.addLine(to:CGPoint(x:0,y:h*0.19))
        p.closeSubpath()
        return p
    }
}

// A neutral hover and pressed treatment for all grouped and navigation controls.
struct SurfaceAction: ButtonStyle {
    var radius: CGFloat = 10
    var selected = false
    func makeBody(configuration:Configuration) -> some View {
        SurfaceBody(configuration:configuration, radius:radius, selected:selected)
    }
    private struct SurfaceBody: View {
        let configuration:ButtonStyle.Configuration
        let radius:CGFloat
        let selected:Bool
        @State var hovered = false
        @Environment(\.isEnabled) var enabled
        @Environment(\.accessibilityReduceMotion) var reduced
        var body: some View {
            configuration.label.contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius:radius,style:.continuous)
                        .fill(selected ? Color.iris.opacity(0.135) : Color.ink.opacity(hovered && enabled ? 0.055 : 0))
                }
                .opacity(!enabled ? 0.48 : configuration.isPressed ? 0.62 : 1)
                .animation(reduced ? nil:.easeOut(duration:0.14),value:hovered)
                .onHover { hovered = $0 }
        }
    }
}

struct CTA: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration:configuration,primary:primary)
    }
    private struct Face: View {
        let configuration:ButtonStyle.Configuration
        let primary:Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) var reduceMotion
        @State private var hovered = false
        var body: some View {
            configuration.label.font(.system(size:13,weight:.semibold))
                .padding(.horizontal,17).frame(minHeight:38)
                .foregroundStyle(primary ? Color.actionInk : Color.ink)
                .background(primary ? Color.actionFill : Color.quietFill,in:RoundedRectangle(cornerRadius:10,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Color.ink.opacity(!primary && hovered ? 0.14:0),lineWidth:1))
                .brightness(hovered && enabled ? 0.035:0)
                .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.44)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985:1)
                .contentShape(Rectangle()).onHover { hovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration:0.13),value:hovered)
                .animation(reduceMotion ? nil : .easeOut(duration:0.1),value:configuration.isPressed)
        }
    }
}

struct ToolIcon: View {
    let icon:String
    let name:String
    var size:CGFloat = 16
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:size,weight:.medium))
                .frame(width:34,height:34).foregroundStyle(Color.secondaryInk)
        }.buttonStyle(SurfaceAction(radius:17)).accessibilityLabel(name).help(name)
    }
}

extension View {
    func panel(_ pad: CGFloat = 22) -> some View {
        padding(pad).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.hairline.opacity(0.65),lineWidth:0.75))
    }
    func small() -> some View { font(.system(size:13)).foregroundStyle(Color.secondaryInk).lineSpacing(4).fixedSize(horizontal:false,vertical:true) }
    func kicker() -> some View { font(.system(size:11,weight:.semibold)).tracking(1.35).foregroundStyle(Color.iris) }
}

struct Header: View {
    let title: String
    let detail: String
    init(_ title:String,_ detail:String) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(title).font(.system(size:30,weight:.semibold)).tracking(-0.65).foregroundStyle(Color.navy).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).small() }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct DocText: View {
    let value: String
    var body: some View {
        ScrollView {
            Text(String(value.prefix(60000))).font(.system(size:15)).lineSpacing(6).textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading).padding(16)
            if value.count > 60000 { Text(L("仅预览前 60,000 个字符","Preview limited to 60,000 characters")).small() }
        }.background(Color.inset,in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
}

struct Input: View {
    @Binding var text:String
    let hint:String
    @FocusState private var focused:Bool
    var body: some View {
        ZStack(alignment:.topLeading) {
            if text.isEmpty { Text(hint).font(.system(size:15)).foregroundStyle(Color.secondaryInk).padding(15).allowsHitTesting(false) }
            TextEditor(text:$text).scrollContentBackground(.hidden).font(.system(size:15)).lineSpacing(6).padding(.horizontal,10).padding(.vertical,14)
                .accessibilityLabel(hint).focused($focused)
        }.background(Color.inset,in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(focused ? Color.iris.opacity(0.75):Color.hairline,lineWidth:focused ? 1.3:0.7).allowsHitTesting(false))
    }
}
