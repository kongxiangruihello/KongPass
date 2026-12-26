import SwiftUI
import VaultCore

struct WalletMenu:View {
    let create:(Item)->Void
    var body:some View {
        Menu("新建证件或银行卡") {
            ForEach(WalletTemplate.allCases,id:\.self) { template in
                Button(template.rawValue,systemImage:template.symbol) { create(template.make()) }
            }
        }
    }
}

private enum WalletScope:String,CaseIterable {
    case all = "全部", documents = "证件", cards = "银行卡", due = "到期提醒", undated = "未设日期"
    func includes(_ item:Item, at now:Date) -> Bool {
        switch self {
        case .all:return true
        case .documents:return item.info.type == .identity
        case .cards:return item.info.type == .card
        case .due:return item.walletDue(at:now)
        case .undated:return item.info.expiresOn == nil
        }
    }
}

struct WalletDesk:View {
    @ObservedObject var s:Store
    let create:(Item)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var scope = WalletScope.all

    var body:some View {
        let items = Item.walletList(s.items,query:query)
        VStack(spacing:14) {
            DeskTitle(title:"证件与卡包",symbol:"wallet.bifold")
            HStack {
                TextField("搜索名称、类型或分类",text:$query)
                WalletMenu(create:create).fixedSize()
            }
            TimelineView(.periodic(from:.now,by:60)) { context in
                contents(items,now:context.date)
            }
            Divider()
            HStack {
                Text("仅显示当前保险箱。到期提醒在解锁后可见。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:680,height:540).background(Ink.page)
    }
    private func contents(_ items:[Item],now:Date) -> some View {
        let rows = items.filter { scope.includes($0,at:now) }
        return VStack(spacing:12) {
            Picker("筛选",selection:$scope) {
                ForEach(WalletScope.allCases,id:\.self) { group in
                    Text("\(group.rawValue)  \(items.filter { group.includes($0,at:now) }.count)").tag(group)
                }
            }.pickerStyle(.segmented).labelsHidden()
            if rows.isEmpty {
                ContentUnavailableView("暂无匹配记录",systemImage:"wallet.bifold",description:Text("可更改筛选条件，或从右上角新建证件和银行卡。"))
            } else {
                ScrollView {
                    LazyVStack(spacing:9) {
                        ForEach(rows) { item in
                            Button { s.requested = item.id; dismiss() } label: {
                                WalletLine(item:item,now:now)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }.frame(maxHeight:.infinity)
    }
}

private struct WalletLine:View {
    let item:Item
    let now:Date
    private var status:String {
        guard let days = item.walletDays(at:now) else { return "未设日期" }
        if days < 0 { return "已过期 \(-days) 天" }
        return days == 0 ? "今天到期" : "剩余 \(days) 天"
    }
    var body:some View {
        HStack(spacing:14) {
            Image(systemName:item.walletTemplate?.symbol ?? item.info.type.symbol)
                .font(.title2).foregroundStyle(.white).frame(width:54,height:43)
                .background((item.info.type == .card ? Color.indigo : Color.teal).gradient,in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4) {
                Text(verbatim:item.name).font(Ink.heading).lineLimit(1)
                Text(verbatim:item.walletTitle + " · " + item.category).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:4) {
                Text(status).foregroundStyle(item.walletDue(at:now) ? Ink.brass : Ink.jade)
                if let date = item.info.expiresOn {
                    Text(date,style:.date).font(.caption).foregroundStyle(.secondary)
                }
            }.fixedSize()
            Image(systemName:"chevron.right").foregroundStyle(.secondary)
        }.padding(12).paperPanel(10).contentShape(Rectangle())
    }
}
