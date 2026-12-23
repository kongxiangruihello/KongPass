import SwiftUI

struct VaultCover: View {
    let name: String
    @Environment(\.colorScheme) private var scheme
    private let gold = Color(red:0.96,green:0.82,blue:0.54)
    var body: some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:12) {
                Text("孔钥   /   KONGPASS").tracking(2).font(.caption.weight(.semibold)).foregroundStyle(gold)
                Text(verbatim:name).font(.system(size:29,weight:.semibold,design:.serif)).lineLimit(2)
                Label("本机加密存储   ·   ⌘ L 锁定",systemImage:"lock.fill")
                    .font(.caption).foregroundStyle(.white.opacity(0.87))
            }.frame(maxWidth:.infinity,alignment:.leading)
            ZStack {
                ForEach(0..<12,id:\.self) { n in
                    Capsule().stroke(gold.opacity(0.32),lineWidth:0.8)
                        .frame(width:62,height:98).rotationEffect(.degrees(Double(n)*15))
                }
                Circle().strokeBorder(gold.opacity(0.64),lineWidth:1).frame(width:56,height:56)
                Image(systemName:"key.fill").font(.title2).foregroundStyle(gold)
            }.frame(width:100,height:104).accessibilityHidden(true)
        }.padding(20).foregroundStyle(.white)
        .background(LinearGradient(colors:[
            Color(red:0.06,green:0.14,blue:0.22),
            scheme == .dark ? Color(red:0.04,green:0.24,blue:0.27) : Color(red:0.02,green:0.35,blue:0.36)
        ],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
        .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(gold.opacity(0.3)).padding(5).allowsHitTesting(false))
    }
}
