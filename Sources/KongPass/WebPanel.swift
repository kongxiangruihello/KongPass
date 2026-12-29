import SwiftUI
import VaultCore

struct WebPanel: View {
    @ObservedObject var s: Store
    let request: WebAction
    let choose: (Item) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: UUID?
    @State private var confirm = false
    @State private var switchMode = false
    private var otp: Bool { request.kind == .otp }
    private var preparing: Bool { request.kind == .prepare || request.kind == .change }
    private var registering: Bool { (request.kind == .register || request.kind == .prepare) != switchMode }
    private var canSwitch:Bool { !otp && !browsing }
    private var browsing: Bool { request.kind == .matches }
    private var title: String {
        if canSwitch {
            if preparing { return registering ? "注册 · 生成密码" : "改密 · 生成密码" }
            return registering ? "保存新账户" : "更新登录密码"
        }
        switch request.kind {
        case .otp: return "复制动态验证码"
        case .prepare: return "注册 · 生成密码"
        case .change: return "改密 · 生成密码"
        case .register: return "保存新账户"
        case .matches: return "查看匹配账户"
        case .update: return "更新登录密码"
        }
    }
    private var matches: [Item] {
        let rows = request.site.fillChoices(s.items).filter { !otp || s.audit.configured.contains($0.id) }
        if search.isEmpty { return rows }
        return Site.choiceIndices(rows,query:search).map { rows[$0] }
    }
    private func proceed() {
        s.tick()
        guard s.box != nil, s.browserTask?.id == request.id, request.valid() else { dismiss(); return }
        if registering {
            var draft = Item(kind:.login)
            draft.site = request.site.origin
            draft.name = String(draft.site.dropFirst(8))
            if preparing { draft.password = PasswordRecipe().generate() }
            choose(draft)
            return
        }
        guard let item = matches.first(where:{ $0.id == selection }) else { return }
        if browsing {
            s.requested = item.id
            dismiss()
        } else if otp {
            guard let code = OTP(item.info.seed ?? "") else { return }
            let now = Date()
            s.copy(code.code(now),validFor:code.remaining(now))
            s.recordCopy(item.id)
            dismiss()
        } else {
            var draft = item
            draft.password = preparing ? PasswordRecipe().generate() : ""
            choose(draft)
        }
    }
    private func row(_ item:Item) -> some View {
        let primary = Site(item.site,saved:true) == request.site
        return HStack(spacing:10) {
            SiteBadge(item:item,side:34)
            VStack(alignment:.leading) {
                Text(verbatim:item.name).bold()
                Text(verbatim:item.login + " · " + item.category).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            if item.isPinned { Image(systemName:"pin.fill").foregroundStyle(Ink.jade) }
            if item.star { Image(systemName:"star.fill").foregroundStyle(.orange) }
            Text(primary ? "主网站" : "关联网站").font(.caption)
                .padding(5).background(Color.secondary.opacity(0.12),in:Capsule())
        }.padding(.vertical,3).tag(item.id)
    }
    var body: some View {
        let rows = matches
        let selected = rows.first { $0.id == selection }
        VStack(alignment:.leading,spacing:14) {
            DeskTitle(title:title,symbol:"globe")
            Text(verbatim:request.site.origin).font(.headline).textSelection(.enabled)
            HStack {
                Text(verbatim:s.slot.name + " · " + String(rows.count) + " 项匹配").lineLimit(1)
                Spacer()
                TimelineView(.periodic(from:.now,by:1)) { context in
                    Text("请求剩余 \(max(0,Int(request.expires.timeIntervalSince(context.date)))) 秒").monospacedDigit()
                }
            }.foregroundStyle(.secondary)
            if canSwitch {
                Picker("保存方式",selection:Binding(get:{ registering },set:{ value in
                    if value != registering { switchMode.toggle(); selection = nil; search = "" }
                })) {
                    Text("新建账户").tag(true)
                    Text("更新已有账户").tag(false)
                }.labelsHidden().pickerStyle(.segmented)
            }
            if registering {
                Text(preparing ? "下一步生成新账户草稿。填好用户名后复制新密码，网站接受后再保存。" : "确认登录或注册成功后，核对网站并在 KongPass 内录入账户。网页输入的密码不会自动保存。")
                if !rows.isEmpty {
                    Text("此站点已有匹配记录，选中原账户可直接切换到更新。").foregroundStyle(.orange)
                    ScrollView {
                        LazyVStack(alignment:.leading) {
                            ForEach(rows) { item in
                                Button {
                                    switchMode.toggle()
                                    selection = item.id
                                } label: { row(item).contentShape(Rectangle()) }.buttonStyle(.plain)
                            }
                        }
                    }.frame(height:120)
                }
            } else {
                TextField("搜索名称、拼音、用户名或分类",text:$search).textFieldStyle(.roundedBorder)
                List(rows,selection:$selection) { item in row(item) }
                    .frame(height:180).overlay {
                        if rows.isEmpty { Text(otp ? "没有匹配的验证码账户" : "没有匹配的登录账户").foregroundStyle(.secondary) }
                    }
                if browsing {
                    Text("打开详情后可在本机复制所需字段。账户列表不会发给浏览器。")
                } else if otp {
                    if let item = selected, let code = OTP(item.info.seed ?? "") {
                        TimelineView(.periodic(from:.now,by:1)) { context in
                            let remaining = code.remaining(context.date)
                            Text("本期验证码还剩 \(remaining) 秒" + (remaining <= 5 ? " · 即将刷新，建议稍候" : ""))
                                .foregroundStyle(remaining <= 5 ? Color.orange : Color.teal).monospacedDigit()
                        }
                    }
                    Text("在本机复制，回到网页粘贴。到期或达到剪贴板时限后清除。")
                } else {
                    Text(preparing ? "下一步生成新密码草稿。复制到网站，确认修改成功后再保存。取消不会覆盖原账户。" : "请确认网站已接受新密码。下一步在 KongPass 中编辑，保存后才会生效。")
                }
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(browsing ? "打开详情" : otp ? "复制验证码" : preparing ? "生成密码草稿…" : registering ? "新建账户…" : "编辑所选账户…") {
                    if browsing || otp || preparing { proceed() } else { confirm = true }
                }.buttonStyle(.borderedProminent).disabled(!registering && selected == nil)
            }
        }.padding(22).frame(width:540).background(Ink.page).tint(Ink.jade)
        .onAppear { if rows.count == 1 { selection = rows.first?.id } }
        .onChange(of:search) { selection = nil }
        .alert(registering ? "已在网站成功登录或注册？" : "已在网站修改密码？",isPresented:$confirm) {
            Button("继续编辑") { proceed() }
            Button("取消",role:.cancel) {}
        } message: {
            Text(verbatim:request.site.origin + "\n" + (selected.map { $0.name + " · " + $0.login } ?? "请核对网站，KongPass 不会读取网页中输入的密码。"))
        }
    }
}
