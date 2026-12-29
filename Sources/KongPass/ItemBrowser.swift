import SwiftUI
import VaultCore

struct ItemBrowser: View {
    @ObservedObject var s: Store
    let results: BrowserResults
    private var rows:[Item] { results.rows }
    let query: String
    @Binding var selection: UUID?
    @Binding var marked: Set<UUID>
    @State private var anchor:UUID?
    @State private var cursor:UUID?
    @FocusState private var active:Bool
    private func choose(_ id:UUID,flags:NSEvent.ModifierFlags) {
        let extend = flags.contains(.shift)
        let ids = results.clicked(id,selected:selection,marked:marked,anchor:marked.count > 1 ? anchor : selection,
                                  command:flags.contains(.command),shift:extend)
        if !extend { anchor = id } else if marked.count <= 1 { anchor = selection ?? id }
        cursor = id
        marked = ids.count > 1 ? ids : []
        selection = ids.count == 1 ? ids.first : nil
        active = true
    }
    private func row(_ item:Item) -> some View {
        let chosen = selection == item.id || marked.contains(item.id)
        return Button {
            choose(item.id,flags:NSEvent.modifierFlags)
        } label: {
            HStack(spacing:10) {
                SiteBadge(item:item,side:36)
                title(item).layoutPriority(1)
                Spacer(minLength:0)
                indicators(item)
                if chosen { Image(systemName:"checkmark.circle.fill").foregroundStyle(Ink.jade).accessibilityLabel("已选中") }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.vertical,10)
             .background(chosen ? Ink.jade.opacity(0.14) : Color.clear,in:RoundedRectangle(cornerRadius:10))
             .overlay(alignment:.leading) {
                 if chosen { Capsule().fill(Ink.jade).frame(width:3,height:28).allowsHitTesting(false) }
             }.contentShape(Rectangle())
        }.buttonStyle(DeskButton()).focusable(false)
         .contextMenu { actions(item) }
         .onDrag { s.beginDrag(item.id,selection:marked) } preview: {
             Label("移动项目",systemImage:"folder").padding(8)
         }
    }
    let cards: Bool
    let timeline: String?
    let edit: (Item) -> Void
    let favorite: (Item) -> Void
    let remove: (Item) -> Void
    @Environment(\.colorScheme) private var scheme

    private func copy(_ item: Item, password: Bool) {
        guard let current = s.catalog.item(item.id) else { return }
        let value = password ? current.password : current.login
        guard !value.isEmpty else { return }
        s.copy(value)
        s.recordCopy(item.id)
    }
    @ViewBuilder private func actions(_ item: Item) -> some View {
        Button("查看详情",systemImage:"sidebar.right") { marked.removeAll(); selection = item.id }
        Button(item.isPinned ? "取消置顶" : "置顶",systemImage:item.isPinned ? "pin.slash" : "pin") { s.performEdit { await s.togglePin(item.id) } }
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
        if s.review.important.contains(item.id) { Image(systemName:"shield.fill").foregroundStyle(Ink.brass).help("重要账户") }
        if item.isPinned { Image(systemName:"pin.fill").foregroundStyle(.teal).help("已置顶") }
        if s.catalog.expiring.contains(item.id) { Image(systemName:"calendar.badge.clock").foregroundStyle(.orange).help("即将到期或已到期") }
        if s.catalog.reviewIDs.contains(item.id) { Image(systemName:"bell.fill").foregroundStyle(.orange).help("密码复核已到期") }
        if s.catalog.duplicates.contains(item.id) { Image(systemName:"square.on.square").foregroundStyle(.indigo).help("疑似重复账户") }
        if s.audit.flagged.contains(item.id) { Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange).help("请查看安全提示") }
        if item.star { Image(systemName:"star.fill").foregroundStyle(Ink.brass).help("收藏") }
    }
    private func indicators(_ item:Item) -> some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:4) { flags(item) }.fixedSize()
            Image(systemName:"ellipsis.circle").foregroundStyle(.secondary).help("在详情中查看项目状态")
        }.font(.caption)
    }
    private func title(_ item: Item) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HitLabel(value:item.name,query:query).font(.headline)
            HitLabel(value:item.login.isEmpty ? item.assetTitle == item.category ? item.assetTitle : item.assetTitle + " · " + item.category : item.login,query:query)
                .font(.callout).foregroundStyle(.secondary)
            if let rank = item.info.sortRank { Text("序号 \(rank)").font(.caption).foregroundStyle(.secondary) }
            if let timeline, let date = timeline == "added" ? item.info.addedAt : item.info.modifiedAt {
                Text(date,format:.dateTime.year().month().day().hour().minute()).font(.caption).foregroundStyle(.teal)
            }
        }.lineLimit(1)
    }
    private func card(_ item: Item) -> some View {
        let active = selection == item.id || marked.contains(item.id)
        let shape = RoundedRectangle(cornerRadius:15,style:.continuous)
        let tint = Ink.jade
        return Button { choose(item.id,flags:NSEvent.modifierFlags) } label: {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    SiteBadge(item:item,side:36)
                    Spacer(minLength:2)
                    indicators(item)
                    if active { Image(systemName:"checkmark.circle.fill").foregroundStyle(Ink.jade).accessibilityLabel("已选中") }
                }
                title(item)
                Divider()
                HStack(spacing:5) {
                    FolderChip(name:item.category,key:s.styleKey(item.category))
                    Spacer()
                    if !(item.info.files ?? []).isEmpty { Image(systemName:"paperclip") }
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(active ? tint.opacity(scheme == .dark ? 0.24 : 0.12) : Ink.paper,in:shape)
            .overlay(shape.strokeBorder(active ? tint : Color.secondary.opacity(scheme == .dark ? 0.35 : 0.19),lineWidth:active ? 2 : 1))
            .contentShape(shape)
        }.buttonStyle(DeskButton()).focusable(false).contextMenu { actions(item) }
        .onDrag { s.beginDrag(item.id,selection:marked) } preview: { Label("移动项目",systemImage:"folder").padding(8) }
    }
    var body:some View {
        GeometryReader { geometry in
            let count = cards ? CardLayout.columns(width:Double(geometry.size.width)) : 1
            if rows.isEmpty {
                ContentUnavailableView("没有匹配的项目",systemImage:"magnifyingglass",description:Text(timeline == nil ? "试试其他分类，或按 ⌘F 调整搜索词。" : "仅显示有日期的最新 50 项。"))
            } else {
                browser(columns:count)
            }
        }
    }
    private func browser(columns:Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                if cards {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:columns),spacing:12) {
                        ForEach(rows) { item in card(item).id(item.id) }
                    }.padding(12)
                } else {
                    LazyVStack(spacing:3) {
                        ForEach(rows) { item in row(item).id(item.id) }
                    }.padding(7)
                }
            }.background(cards ? Ink.page : Ink.paper)
            .focusable().focused($active).focusEffectDisabled()
            .onKeyPress(.upArrow) { move(-1,columns:columns); return .handled }
            .onKeyPress(.downArrow) { move(1,columns:columns); return .handled }
            .onKeyPress(.leftArrow) { guard cards else { return .ignored }; move(-1); return .handled }
            .onKeyPress(.rightArrow) { guard cards else { return .ignored }; move(1); return .handled }
            .onKeyPress(.escape) { marked.removeAll(); selection = nil; anchor = nil; cursor = nil; return .handled }
            .onKeyPress(characters:CharacterSet(charactersIn:"a")) { key in
                guard key.modifiers == .command else { return .ignored }
                marked = rows.count > 1 ? Set(rows.map(\.id)) : []
                selection = rows.count == 1 ? rows.first?.id : nil
                anchor = rows.first?.id
                cursor = rows.last?.id
                return .handled
            }
            .onChange(of:selection,initial:true) { _,id in if let id { proxy.scrollTo(id) } }
            .onChange(of:cursor) { _,id in if marked.count > 1, let id { proxy.scrollTo(id) } }
            .onChange(of:cards) {
                if let id = selection ?? cursor { proxy.scrollTo(id,anchor:.center) }
            }
        }
    }
    private func move(_ direction:Int,columns:Int = 1) {
        let from = marked.count > 1 ? cursor : selection
        let id = columns > 1 ? results.vertical(from,down:direction > 0,columns:columns) : results.step(from,direction:direction)
        if let id { choose(id,flags:NSEvent.modifierFlags.intersection(.shift)) }
    }
}
