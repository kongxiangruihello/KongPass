import SwiftUI
import VaultCore

struct ItemBrowser: View {
    @ObservedObject var s: Store
    let rows: [Item]
    let query: String
    @Binding var selection: UUID?
    let cards: Bool
    let timeline: String?
    let edit: (Item) -> Void
    let favorite: (Item) -> Void
    let remove: (Item) -> Void
    @Environment(\.colorScheme) private var scheme

    private func copy(_ item: Item, password: Bool) {
        s.tick()
        guard let current = s.catalog.item(item.id) else { return }
        s.visit(item.id)
        s.copy(password ? current.password : current.login)
    }
    @ViewBuilder private func actions(_ item: Item) -> some View {
        Button("查看详情",systemImage:"sidebar.right") { selection = item.id }
        Button(item.isPinned ? "取消置顶" : "置顶",systemImage:item.isPinned ? "pin.slash" : "pin") { s.togglePin(item.id) }
        Button("编辑…",systemImage:"pencil") { edit(item) }
        Button(item.star ? "取消收藏" : "收藏",systemImage:item.star ? "star.slash" : "star") { favorite(item) }
        if !item.login.isEmpty || !item.password.isEmpty {
            Divider()
            if !item.login.isEmpty { Button("复制用户名") { copy(item,password:false) } }
            if !item.password.isEmpty { Button("复制密码") { copy(item,password:true) } }
        }
        Divider()
        Button("移入回收站…",role:.destructive) { remove(item) }
    }
    @ViewBuilder private func flags(_ item: Item) -> some View {
        if item.isPinned { Image(systemName:"pin.fill").foregroundStyle(.teal).help("已置顶") }
        if s.catalog.expiring.contains(item.id) { Image(systemName:"calendar.badge.clock").foregroundStyle(.orange).help("即将到期或已到期") }
        if s.catalog.reviewIDs.contains(item.id) { Image(systemName:"bell.fill").foregroundStyle(.orange).help("密码复核已到期") }
        if s.catalog.duplicates.contains(item.id) { Image(systemName:"square.on.square").foregroundStyle(.indigo).help("疑似重复账户") }
        if s.audit.flagged.contains(item.id) { Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange).help("请查看安全提示") }
        if item.star { Image(systemName:"star.fill").foregroundStyle(.orange).help("收藏") }
    }
    private func emphasized(_ value:String) -> Text {
        guard !query.isEmpty else { return Text(verbatim:value) }
        var label = AttributedString(value)
        for part in query.split(whereSeparator:{ $0.isWhitespace }).prefix(6) {
            let token = part.split(separator:":",maxSplits:1).last.map(String.init) ?? ""
            if !token.isEmpty, let range = label.range(of:token,options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive]) {
                label[range].backgroundColor = Color.yellow.opacity(scheme == .dark ? 0.28 : 0.42)
                label[range].underlineStyle = Text.LineStyle(pattern:.solid)
            }
        }
        return Text(label)
    }
    private func title(_ item: Item) -> some View {
        VStack(alignment:.leading,spacing:4) {
            emphasized(item.name).font(.headline)
            emphasized(item.login.isEmpty ? item.info.type.title + " · " + item.category : item.login)
                .font(.callout).foregroundStyle(.secondary)
            if let timeline, let date = timeline == "added" ? item.info.addedAt : item.info.modifiedAt {
                Text(date,format:.dateTime.year().month().day().hour().minute()).font(.caption).foregroundStyle(.teal)
            }
        }.lineLimit(1)
    }
    private func card(_ item: Item) -> some View {
        let active = selection == item.id
        let shape = RoundedRectangle(cornerRadius:15,style:.continuous)
        let tint = item.info.type.tint
        return Button { selection = item.id } label: {
            VStack(alignment:.leading,spacing:12) {
                HStack { SiteBadge(item:item,side:36); Spacer(); flags(item) }.font(.caption)
                title(item)
                Divider()
                HStack(spacing:5) {
                    FolderChip(name:item.category,key:s.styleKey(item.category))
                    Spacer()
                    if !(item.info.files ?? []).isEmpty { Image(systemName:"paperclip") }
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(active ? tint.opacity(scheme == .dark ? 0.24 : 0.12) : Color(nsColor:.controlBackgroundColor),in:shape)
            .overlay(shape.strokeBorder(active ? tint : Color.secondary.opacity(scheme == .dark ? 0.35 : 0.19),lineWidth:active ? 2 : 1))
            .contentShape(shape)
        }.buttonStyle(.plain).contextMenu { actions(item) }
        .onDrag { s.beginDrag(item.id) } preview: { Label("移动项目",systemImage:"folder").padding(8) }
    }
    var body: some View {
        Group {
            if rows.isEmpty {
                ContentUnavailableView("没有匹配的项目",systemImage:"magnifyingglass",description:timeline == nil ? nil : Text("仅显示已记录日期的最新 50 项。旧项目可在全部项目中查找。"))
            } else if cards {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:184),spacing:12)],spacing:12) {
                            ForEach(rows) { item in card(item).id(item.id) }
                        }.padding(12)
                    }.background(Color(nsColor:.windowBackgroundColor))
                    .onChange(of:selection,initial:true) { _,id in if let id { proxy.scrollTo(id) } }
                }
            } else {
                ScrollViewReader { proxy in
                List(rows,selection:$selection) { item in
                    HStack {
                        SiteBadge(item:item,side:36)
                        title(item)
                        Spacer()
                        flags(item)
                    }.padding(.vertical,8).contentShape(Rectangle()).tag(item.id)
                    .contextMenu { actions(item) }
        .onDrag { s.beginDrag(item.id) } preview: { Label("移动项目",systemImage:"folder").padding(8) }
                }.onChange(of:selection,initial:true) { _,id in if let id { proxy.scrollTo(id) } }
                }
            }
        }
    }
}
