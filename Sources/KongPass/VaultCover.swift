import SwiftUI
import AppKit

enum Ink {
    private static func pair(_ light:UInt32,_ dark:UInt32) -> Color {
        Color(nsColor:NSColor(name:nil,dynamicProvider:{ appearance in
            let value = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat(value >> 16)/255,green:CGFloat((value >> 8) & 255)/255,
                           blue:CGFloat(value & 255)/255,alpha:1)
        }))
    }
    static let page = pair(0xF5F6F9,0x141923)
    static let paper = pair(0xFFFFFF,0x202937)
    static let rail = pair(0xE9EEF6,0x192231)
    static let type = pair(0x223553,0xE1E9F5)
    static let jade = pair(0x1857B9,0x8FBFFF)
    static let brass = pair(0x906219,0xF2C980)
    static let blueTile = LinearGradient(colors:[Color(red:0.055,green:0.48,blue:1),
        Color(red:0.045,green:0.20,blue:0.85)],startPoint:.topLeading,endPoint:.bottomTrailing)
    static let rule = type.opacity(0.13)
    static let gold = Color(red:0.96,green:0.82,blue:0.55)
    static let cover = LinearGradient(colors:[Color(red:0.08,green:0.13,blue:0.24),
        Color(red:0.14,green:0.23,blue:0.35),Color(red:0.12,green:0.30,blue:0.55)],
        startPoint:.topLeading,endPoint:.bottomTrailing)
    static let heading = Font.system(size:17,weight:.semibold,design:.serif)
}

extension View {
    func paperPanel(_ radius:CGFloat = 14) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(Ink.paper,in:shape)
            .overlay(shape.strokeBorder(Ink.rule,lineWidth:1).allowsHitTesting(false))
    }
}

// The dial is decorative. All lock states are described by text.
private struct DialLines: Shape {
    let ornaments: Bool
    func path(in rect:CGRect) -> Path {
        var path = Path()
        let r = min(rect.width,rect.height)/2
        let center = CGAffineTransform(translationX:rect.midX,y:rect.midY)
        if !ornaments {
            for scale:CGFloat in [0.99,0.94,0.77,0.49,0.45] {
                let a = r * scale
                path.addEllipse(in:CGRect(x:rect.midX-a,y:rect.midY-a,width:2*a,height:2*a))
            }
        }
        for i in 0..<60 {
            let turn = center.rotated(by:CGFloat(i) * .pi / 30)
            if ornaments {
                if i.isMultiple(of:2) {
                    let oval = CGRect(x:-r*0.29,y:-r*0.74,width:r*0.58,height:r*0.25)
                    path.addEllipse(in:oval,transform:turn)
                }
            } else {
                path.move(to:CGPoint(x:0,y:-r*0.93).applying(turn))
                let length:CGFloat = i.isMultiple(of:5) ? 0.79 : 0.86
                path.addLine(to:CGPoint(x:0,y:-r*length).applying(turn))
            }
        }
        return path
    }
}

struct Dial: View {
    var body: some View {
        ZStack {
            DialLines(ornaments:false).stroke(Ink.gold.opacity(0.85),lineWidth:0.85)
            DialLines(ornaments:true).stroke(Ink.gold.opacity(0.44),lineWidth:0.65)
            Image(systemName:"key.fill").resizable().scaledToFit().foregroundStyle(Ink.gold)
                .scaleEffect(0.28)
        }.aspectRatio(1,contentMode:.fit).accessibilityHidden(true).allowsHitTesting(false)
    }
}

@MainActor enum AppBadge {
    static let artwork:NSImage = {
        if let url = Bundle.main.url(forResource:"KongPass",withExtension:"icns"),
           let icon = NSImage(contentsOf:url) { return icon }
        return NSApp.applicationIconImage
    }()
    static let menu:NSImage = {
        let icon = artwork.copy() as! NSImage
        icon.size = NSSize(width:20,height:20)
        icon.isTemplate = false
        return icon
    }()
}

struct KeyTile:View {
    let side:CGFloat
    var body:some View {
        Image(nsImage:AppBadge.artwork).renderingMode(.original)
            .resizable().interpolation(.high).scaledToFit()
            .frame(width:side,height:side).accessibilityHidden(true)
    }
}

struct DeskButton:ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        Surface(label:configuration.label,pressed:configuration.isPressed)
    }
    private struct Surface:View {
        let label:ButtonStyleConfiguration.Label
        let pressed:Bool
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body:some View {
            label.overlay(RoundedRectangle(cornerRadius:10).fill(Ink.jade.opacity(pressed ? 0.16 : hover ? 0.065 : 0))
                .allowsHitTesting(false))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(hover ? Ink.jade.opacity(0.45) : .clear).allowsHitTesting(false))
                .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:hover)
                .onHover { hover = $0 }
        }
    }
}

private struct Contours:Shape {
    func path(in rect:CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        for n in 0..<20 {
            let f = CGFloat(n)/19
            p.move(to:CGPoint(x:0,y:h*(0.78+0.31*f)))
            p.addCurve(to:CGPoint(x:w*0.61,y:h*(0.72+0.25*f)),
                       control1:CGPoint(x:w*0.24,y:h*(1.1+0.16*f)),
                       control2:CGPoint(x:w*0.41,y:h*(0.47+0.55*f)))
            p.addCurve(to:CGPoint(x:w,y:h*(0.37+0.54*f)),
                       control1:CGPoint(x:w*0.78,y:h*(0.96+0.28*f)),
                       control2:CGPoint(x:w*0.84,y:h*(0.32+0.46*f)))
        }
        return p
    }
}

struct VaultCover: View {
    let name:String
    var expanded = false
    var summary:String? = nil
    var body: some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:11) {
                if !expanded { Text("KONGPASS").tracking(3).font(.system(size:10,weight:.bold)).foregroundStyle(Ink.gold) }
                Text(verbatim:expanded ? "KongPass" : name)
                    .font(.system(size:expanded ? 38 : 26,weight:.semibold,design:.serif))
                    .lineLimit(2).minimumScaleFactor(0.68)
                Rectangle().fill(Ink.gold).frame(width:32,height:1)
                Label(expanded ? name : (summary ?? "本机加密存储"),systemImage:"lock.fill")
                    .font(.callout).lineLimit(2).foregroundStyle(.white.opacity(0.93))
            }.frame(maxWidth:.infinity,alignment:.leading).layoutPriority(1)
            Dial().frame(width:expanded ? 124 : 84,height:expanded ? 124 : 84)
        }.padding(expanded ? 26 : 19).foregroundStyle(.white)
            .background {
                ZStack {
                    Ink.cover
                    Contours().stroke(Ink.gold.opacity(0.26),lineWidth:0.65)
                }.clipShape(RoundedRectangle(cornerRadius:18)).allowsHitTesting(false)
            }
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.gold.opacity(0.45)).padding(6).allowsHitTesting(false))
    }
}

struct DeskTitle: View {
    let title:String
    let symbol:String
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:symbol).foregroundStyle(.white).frame(width:31,height:31)
                .background(Ink.blueTile,in:RoundedRectangle(cornerRadius:9))
            Text(title).font(Ink.heading).foregroundStyle(Ink.type)
            Spacer(minLength:4)
            Text("KONGPASS").tracking(2).font(.caption2.weight(.semibold)).foregroundStyle(Ink.brass)
        }
    }
}
