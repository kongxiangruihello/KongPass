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
    static let page = pair(0xF7F6F1,0x141C28)
    static let paper = pair(0xFFFEFA,0x202C3A)
    static let rail = pair(0xEBEFEE,0x182331)
    static let type = pair(0x223553,0xE1E9F5)
    static let jade = pair(0x146961,0x78D6C5)
    static let brass = pair(0x906219,0xF2C980)
    static let rule = type.opacity(0.15)
    static let gold = Color(red:0.96,green:0.82,blue:0.55)
    static let cover = LinearGradient(colors:[Color(red:0.08,green:0.13,blue:0.24),
        Color(red:0.14,green:0.23,blue:0.35),Color(red:0.08,green:0.33,blue:0.34)],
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
struct Dial: View {
    var body: some View {
        ZStack {
            Canvas { context,size in
                let r = min(size.width,size.height)/2
                context.translateBy(x:size.width/2,y:size.height/2)
                for scale:CGFloat in [0.99,0.94,0.77,0.49,0.45] {
                    let a = r * scale
                    context.stroke(Path(ellipseIn:CGRect(x:-a,y:-a,width:2*a,height:2*a)),
                                   with:.color(Ink.gold.opacity(0.62)),lineWidth:0.8)
                }
                for i in 0..<60 {
                    let major = i % 5 == 0
                    var tick = Path()
                    tick.move(to:CGPoint(x:0,y:-0.93*r))
                    tick.addLine(to:CGPoint(x:0,y:-(major ? 0.79 : 0.86)*r))
                    context.stroke(tick,with:.color(Ink.gold.opacity(major ? 1 : 0.54)),lineWidth:major ? 1.6 : 0.7)
                    if i.isMultiple(of:2) {
                        let oval = CGRect(x:-r*0.29,y:-r*0.74,width:r*0.58,height:r*0.25)
                        context.stroke(Path(ellipseIn:oval),with:.color(Ink.gold.opacity(0.38)),lineWidth:0.6)
                    }
                    context.rotate(by:.degrees(6))
                }
            }
            Image(systemName:"key.fill").resizable().scaledToFit().foregroundStyle(Ink.gold)
                .scaleEffect(0.28)
        }.aspectRatio(1,contentMode:.fit).accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct VaultCover: View {
    let name:String
    var expanded = false
    var body: some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:11) {
                Text("KONGPASS").tracking(3).font(.system(size:10,weight:.bold)).foregroundStyle(Ink.gold)
                Text(verbatim:expanded ? "孔钥" : name)
                    .font(.system(size:expanded ? 38 : 26,weight:.semibold,design:.serif))
                    .lineLimit(2).minimumScaleFactor(0.68)
                Rectangle().fill(Ink.gold).frame(width:32,height:1)
                Label(expanded ? name : "本机加密存储",systemImage:"lock.fill")
                    .font(.callout).lineLimit(2).foregroundStyle(.white.opacity(0.93))
            }.frame(maxWidth:.infinity,alignment:.leading).layoutPriority(1)
            Dial().frame(width:expanded ? 126 : 92,height:expanded ? 126 : 92)
        }.padding(expanded ? 26 : 21).foregroundStyle(.white)
            .background(Ink.cover,in:RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.gold.opacity(0.45)).padding(6).allowsHitTesting(false))
    }
}

struct DeskTitle: View {
    let title:String
    let symbol:String
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:symbol).foregroundStyle(Ink.jade).frame(width:31,height:31)
                .background(Ink.jade.opacity(0.10),in:RoundedRectangle(cornerRadius:9))
            Text(title).font(Ink.heading).foregroundStyle(Ink.type)
            Spacer(minLength:4)
            Text("KONGPASS").tracking(2).font(.caption2.weight(.semibold)).foregroundStyle(Ink.brass)
        }
    }
}
