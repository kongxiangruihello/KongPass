import SwiftUI
import VaultCore

extension HomeBlock {
    var title: String {
        switch self {
        case .frequent: return "常用账户"
        case .summary: return "项目统计"
        case .reminders: return "复核与重复提醒"
        case .security: return "安全中心"
        case .storage: return "附件容量"
        }
    }
}

struct HomePanel: View {
    @Binding var order: String
    @Binding var hidden: String
    private var blocks: [HomeBlock] { HomeBlock.ordered(order) }
    private func move(_ n:Int,_ step:Int) {
        var list = blocks
        guard list.indices.contains(n+step) else { return }
        list.swapAt(n,n+step)
        order = list.map(\.rawValue).joined(separator:",")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("首页布局").font(.title3.bold())
            ForEach(blocks.indices,id:\.self) { n in
                let block = blocks[n]
                HStack {
                    Toggle(block.title,isOn:Binding(get:{
                        !hidden.split(separator:",").contains(Substring(block.rawValue))
                    },set:{ show in
                        var keys = Set(hidden.split(separator:",").map(String.init))
                        if show { keys.remove(block.rawValue) } else { keys.insert(block.rawValue) }
                        hidden = keys.sorted().joined(separator:",")
                    }))
                    Spacer()
                    Button("上移",systemImage:"chevron.up") { move(n,-1) }.disabled(n == 0)
                    Button("下移",systemImage:"chevron.down") { move(n,1) }.disabled(n == blocks.count-1)
                }.labelStyle(.titleAndIcon)
            }
            Divider()
            Button("恢复默认布局") { order = ""; hidden = "" }
        }.padding(18).frame(width:340)
    }
}

struct FrequentGrid: View {
    let items: [Item]
    let open: (UUID) -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Label("常用账户",systemImage:"bolt.fill").font(.headline)
                Spacer()
                Text("置顶 · 收藏 · 最近使用").font(.caption).foregroundStyle(.secondary)
            }
            if items.isEmpty {
                Text("右键置顶登录账户，或打开一条登录记录，即可从这里快速访问。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:158),spacing:10)],spacing:10) {
                    ForEach(items) { item in
                        Button { open(item.id) } label: {
                            HStack(spacing:9) {
                                SiteBadge(item:item,side:32)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(verbatim:item.name).font(.headline)
                                    Text(verbatim:item.login.isEmpty ? item.category : item.login)
                                        .font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                                }.lineLimit(1)
                                Spacer(minLength:0)
                                Image(systemName:item.isPinned ? "pin.fill" : item.star ? "star.fill" : "clock")
                                    .font(.caption2).foregroundStyle(item.star && !item.isPinned ? Color.orange : Color.teal)
                            }.padding(11).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.secondary.opacity(0.2)))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help("查看账户详情")
                    }
                }
            }
        }
    }
}
