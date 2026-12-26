import SwiftUI
import VaultCore

struct Overview: View {
    let name: String
    let catalog: Catalog
    let recent: [UUID]
    let openItem: (UUID) -> Void
    @AppStorage("homeOrder") private var order = ""
    @AppStorage("homeHidden") private var hidden = ""
    @State private var customizing = false
    let generate: () -> Void
    @Environment(\.colorScheme) private var scheme
    let filter: (String) -> Void
    let create: () -> Void
    let migrate: () -> Void
    private var audit: Audit { catalog.audit }
    private func metric(_ title:String,_ icon:String,_ count:Int,_ key:String,_ tint:Color) -> some View {
        Button { filter(key) } label: {
            VStack(alignment:.leading,spacing:8) {
                Image(systemName:icon).font(.title3).foregroundStyle(tint)
                Text(String(count)).font(.system(size:28,weight:.semibold,design:.rounded)).monospacedDigit()
                Text(title).font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
             .background(tint.opacity(scheme == .dark ? 0.18 : 0.085),in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
    @ViewBuilder private func module(_ block:HomeBlock) -> some View {
        switch block {
        case .frequent:
            FrequentGrid(items:catalog.shortcuts(recent:recent),open:openItem)
        case .reminders:
                if !catalog.expiring.isEmpty {
                    Button { filter("expiry") } label: {
                        HStack {
                            Label("证件、银行卡与授权",systemImage:"calendar.badge.clock")
                            Spacer()
                            Text("\(catalog.expiring.count) 项临近或已到期")
                        }.padding(12).background(.orange.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain)
                }
                if !catalog.reviewIDs.isEmpty {
                    Button { filter("due") } label: {
                        HStack {
                            Label("密码复核提醒",systemImage:"bell.fill")
                            Spacer()
                            Text("\(catalog.reviewIDs.count) 项已到期")
                            Image(systemName:"chevron.right")
                        }.padding(12).background(.orange.opacity(0.10),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain)
                }
                if !catalog.duplicates.isEmpty {
                    Button { filter("duplicates") } label: {
                        HStack {
                            Label("核对重复账户",systemImage:"square.on.square")
                            Spacer()
                            Text("\(catalog.duplicates.count) 项")
                            Image(systemName:"chevron.right")
                        }.padding(12).background(.indigo.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain)
                }
        case .summary:
                LazyVGrid(columns:[GridItem(.adaptive(minimum:94),spacing:10)],spacing:10) {
                    metric("全部项目","square.grid.2x2.fill",catalog.items.count,"*",.teal)
                    metric("收藏","star.fill",catalog.counts["+",default:0],"+",.orange)
                    metric("含附件","paperclip",catalog.counts["files",default:0],"files",.indigo)
                }
        case .security:
                AuditDashboard(audit:audit,filter:filter)
        case .storage:
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text("加密附件").font(.headline)
                        Spacer()
                        Text(String(format:"%.1f / 32 MiB", Double(catalog.fileBytes)/1048576)).foregroundStyle(.secondary)
                    }
                    ProgressView(value:Double(catalog.fileBytes),total:Double(Attachment.combinedLimit))
                }
        }
    }
    private var actions: some View {
        HStack(spacing:8) {
            Button("新建账户",systemImage:"plus",action:create).buttonStyle(.borderedProminent)
            Button("生成密码",systemImage:"key",action:generate)
            Button("导入 CSV…",systemImage:"square.and.arrow.down",action:migrate)
            Spacer(minLength:0)
            Button("首页布局",systemImage:"slider.horizontal.3") { customizing = true }
                .labelStyle(.iconOnly).help("自定义首页布局")
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:19) {
                VaultCover(name:name)
                HStack {
                    Label("保险箱概览",systemImage:"square.grid.2x2")
                        .font(.system(.title3,design:.serif).weight(.semibold))
                    Spacer()
                    Text("\(catalog.items.count) 项 · \(catalog.categories.count) 个分类").font(.caption).foregroundStyle(.secondary)
                }
                ViewThatFits(in:.horizontal) {
                    actions.fixedSize(horizontal:true,vertical:false)
                    actions.labelStyle(.iconOnly)
                }.popover(isPresented:$customizing) { HomePanel(order:$order,hidden:$hidden) }
                ForEach(HomeBlock.ordered(order),id:\.rawValue) { block in
                    if !hidden.split(separator:",").contains(Substring(block.rawValue)) { module(block) }
                }
            }.frame(maxWidth:910).padding(18).frame(maxWidth:.infinity)
        }.background(Color(nsColor:.windowBackgroundColor))
    }
}

struct SearchHeader: View {
    @Binding var order: AccountOrder
    @State private var hints = false
    @Binding var text: String
    @Binding var favorites: Bool
    @Binding var cards: Bool
    let count: Int
    let timeline: Bool
    let navigate: (Int) -> Void
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing:10) {
            HStack(spacing:6) {
                Button("搜索",systemImage:"magnifyingglass") { focused = true }
                    .buttonStyle(.plain).labelStyle(.iconOnly).keyboardShortcut("f")
                TextField("名称、账号、标签",text:$text).textFieldStyle(.plain).focused($focused)
                    .onSubmit { navigate(0); focused = false }
                    .onKeyPress(.downArrow) { navigate(1); return .handled }
                    .onKeyPress(.upArrow) { navigate(-1); return .handled }
                    .onExitCommand { if text.isEmpty { focused = false } else { text = "" } }
                    .help("↑ ↓ 浏览结果，回车查看，Esc 清空")
                Button("搜索语法",systemImage:"line.3.horizontal.decrease.circle") { hints = true }
                    .buttonStyle(.plain).labelStyle(.iconOnly)
                    .popover(isPresented:$hints) {
                        VStack(alignment:.leading,spacing:9) {
                            Text("高级搜索 · 可用空格组合").bold()
                            Text("name:名称   user:用户名   site:网站")
                            Text("tag:标签   category:分类")
                            Text("is:pin 置顶   is:star 收藏   has:file 附件   has:otp 验证码")
                            Text("has:expiry 已设到期日期")
                            Button("试用组合筛选") { text = "is:star has:file"; hints = false }
                        }.padding(16)
                    }
                if !text.isEmpty {
                    Button("清空",systemImage:"xmark.circle.fill") { text = ""; focused = true }
                        .buttonStyle(.plain).labelStyle(.iconOnly)
                }
            }.padding(9).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:10))
            HStack {
                Button("列表",systemImage:"list.bullet") { cards = false }
                    .keyboardShortcut("1").help("列表 ⌘1").foregroundStyle(cards ? Color.secondary : Color.teal)
                Button("卡片",systemImage:"square.grid.2x2") { cards = true }
                    .keyboardShortcut("2").help("卡片 ⌘2").foregroundStyle(cards ? Color.teal : Color.secondary)
                Text("\(count) 项").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if timeline {
                    Text("最新 50 项").foregroundStyle(.secondary).help("按时间倒序，仅含有日期的项目")
                } else {
                Menu(favorites ? "收藏优先" : order.rawValue) {
                    Picker("排序",selection:$order) {
                        ForEach(AccountOrder.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    Toggle("收藏优先",isOn:$favorites)
                }.labelStyle(.titleOnly).menuStyle(.borderlessButton).fixedSize()
                }
            }.font(.callout).labelStyle(.iconOnly).buttonStyle(.plain)
        }.padding(12)
    }
}
