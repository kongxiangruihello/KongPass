import SwiftUI
import VaultCore

struct WebPanel: View {
    @ObservedObject var s: Store
    let request: WebAction
    let choose: (Item) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: UUID?
    private var otp: Bool { request.kind == .otp }
    private var registering: Bool { request.kind == .register }
    private var matches: [Item] {
        s.catalog.results(search,favorites:true).filter {
            request.site.accepts($0) && (!otp || OTP($0.info.seed ?? "") != nil)
        }
    }
    var body: some View {
        let rows = matches
        VStack(alignment:.leading,spacing:14) {
            Label(otp ? "复制动态验证码" : registering ? "保存新账户" : "更新登录密码", systemImage:"globe")
                .font(.title2.bold())
            Text(verbatim:request.site.origin).font(.headline).textSelection(.enabled)
            Text("当前保险箱 · " + s.slot.name).foregroundStyle(.secondary)
            if registering {
                Text("请确认网站已接受注册。下一步在孔钥里输入用户名和密码，保存后生效。")
                if !rows.isEmpty { Text("已有 \(rows.count) 条匹配记录，请避免重复创建。").foregroundStyle(.orange) }
            } else {
                TextField("搜索匹配账户",text:$search).textFieldStyle(.roundedBorder)
                List(rows,selection:$selection) { i in
                    HStack {
                        SiteBadge(item:i,side:32)
                        VStack(alignment:.leading) {
                            Text(verbatim:i.name).bold()
                            Text(verbatim:i.login).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        if i.star { Image(systemName:"star.fill").foregroundStyle(.orange) }
                    }.tag(i.id)
                }.frame(height:160).overlay {
                    if rows.isEmpty { Text(otp ? "没有匹配的验证码账户" : "没有匹配的登录账户").foregroundStyle(.secondary) }
                }
                Text(otp ? "验证码只复制到本机剪贴板，不发送给浏览器。" : "请确认网站已接受修改。下一步在编辑框中输入新密码，核对后保存。")
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(registering ? "新建账户…" : otp ? "复制验证码" : "编辑所选账户…") {
                    s.tick()
                    guard s.box != nil, request.expires > Date() else { dismiss(); return }
                    if registering {
                        var i = Item(kind:.login)
                        i.site = request.site.origin
                        i.name = String(i.site.dropFirst(8))
                        choose(i)
                    } else if let i = rows.first(where:{ $0.id == selection }) {
                        if otp, let code = OTP(i.info.seed ?? "") {
                            s.visit(i.id); s.copy(code.code()); dismiss()
                        } else if !otp { choose(i) }
                    }
                }.buttonStyle(.borderedProminent)
                .disabled(!registering && !rows.contains(where:{ $0.id == selection }))
            }
        }.padding(24).frame(width:470)
        .onAppear { if rows.count == 1 { selection = rows.first?.id } }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { now in
            if now >= request.expires { dismiss() }
        }
    }
}
