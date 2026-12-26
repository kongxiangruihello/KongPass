import SwiftUI

private struct Ridge: Shape {
    let level: CGFloat
    func path(in rect:CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to:CGPoint(x:0,y:h))
        for n in 0...120 {
            let t = CGFloat(n)/120
            let crest = 0.32 + 0.28 * sin(t*9 + level*2) + 0.08 * cos(t*23 + level*4)
            let y = 0.94 - (crest + 0.05 * sin(t*58)) * t + level*0.12
            path.addLine(to:CGPoint(x:w*t,y:h*y))
        }
        path.addLine(to:CGPoint(x:w,y:h))
        path.closeSubpath()
        return path
    }
}

struct VaultCover: View {
    let name: String
    @Environment(\.colorScheme) private var scheme
    private let gold = Color(red:1,green:0.84,blue:0.58)
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label("孔钥   /   KONGPASS",systemImage:"key.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(gold)
            Text(verbatim:name).font(.system(size:28,weight:.semibold,design:.serif))
                .lineLimit(2).minimumScaleFactor(0.76)
            Label("本机加密存储   ·   ⌘ L 锁定",systemImage:"lock.fill")
                .font(.caption).foregroundStyle(.white.opacity(0.93))
        }.padding(.vertical,21).padding(.leading,22).padding(.trailing,82)
        .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(.white)
        .background {
            ZStack(alignment:.topTrailing) {
                LinearGradient(colors:[Color(red:0.04,green:0.13,blue:0.18),
                    scheme == .dark ? Color(red:0.06,green:0.26,blue:0.29) : Color(red:0.08,green:0.39,blue:0.41)],
                    startPoint:.leading,endPoint:.trailing)
                Circle().fill(gold.gradient).frame(width:42,height:42).padding(.trailing,29).padding(.top,23)
                Ridge(level:0).fill(Color.mint.opacity(0.24))
                Ridge(level:1).fill(Color.teal.opacity(0.56))
                Ridge(level:2).fill(Color(red:0.03,green:0.18,blue:0.23))
                LinearGradient(colors:[.black.opacity(0.24),.clear],startPoint:.leading,endPoint:.trailing)
            }.accessibilityHidden(true)
        }.clipShape(RoundedRectangle(cornerRadius:17))
        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(gold.opacity(0.32)).padding(5).allowsHitTesting(false))
    }
}
