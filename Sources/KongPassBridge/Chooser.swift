import SwiftUI
import VaultCore

// The authenticated list stays in a native window, outside the page's DOM.
private struct Chooser:View {
    let origin:String
    let vault:String
    let rows:[Item]
    let mode:FillMode
    let login:Bool
    let canContinue:Bool
    let finish:(Item?,Bool)->Void
    @State private var search = ""
    @State private var index = 0
    @State private var primaryOnly = false
    @State private var follow = false
    @FocusState private var focused:Bool
    var body:some View {
        let indices = Site.choiceIndices(rows,query:search).filter { !primaryOnly || Site(rows[$0].site,saved:true)?.origin == origin }
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Image(systemName:"key.fill").foregroundStyle(.white).frame(width:30,height:30).background(.blue,in:RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading) {
                    Text(verbatim:origin).font(.headline).fixedSize(horizontal:false,vertical:true)
                    Text(verbatim:vault + " · \(indices.count) 个匹配账户").foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            if rows.count > 1 {
                Toggle("仅显示主网站匹配",isOn:$primaryOnly).onChange(of:primaryOnly) { index = 0; focused = true }
            }
            TextField("名称、用户名、拼音或分类",text:$search).textFieldStyle(.roundedBorder).focused($focused)
                .onChange(of:search) { index = 0 }
                .onKeyPress(.upArrow) { index = max(0,index-1);return .handled }
                .onKeyPress(.downArrow) { index = max(0,min(indices.count-1,index+1));return .handled }
                .onSubmit { if indices.indices.contains(index) { finish(rows[indices[index]],follow) } }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:4) {
                        if indices.isEmpty { Text("无匹配账户，请调整搜索或筛选条件").foregroundStyle(.secondary).padding() }
                        ForEach(indices.indices,id:\.self) { n in
                            let item = rows[indices[n]]
                            Button { index = n; focused = true } label: {
                                HStack {
                                    Image(systemName:item.isPinned ? "pin.fill" : item.star ? "star.fill" : "person.crop.circle")
                                        .foregroundStyle(item.star ? Color.orange : Color.blue)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(verbatim:item.name).bold()
                                        Text(verbatim:item.login + " · " + item.category).foregroundStyle(.secondary)
                                    }.lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(Site(item.site,saved:true)?.origin == origin ? "主站" : "关联").font(.caption).foregroundStyle(.secondary)
                                    if n < 3 { Text("⌘\(n+1)").font(.caption).foregroundStyle(.secondary) }
                                    if n == index { Image(systemName:"checkmark").foregroundStyle(.blue) }
                                }.padding(9).background(index == n ? Color.blue.opacity(0.14) : Color.clear,in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
                            }.buttonStyle(.plain).id(n)
                        }
                    }
                }.frame(height:CGFloat(min(4,max(1,rows.count)))*59)
                .onChange(of:index) { _,v in proxy.scrollTo(v) }
            }
            if canContinue {
                Toggle("同一标签页和网站，60 秒内允许下一步只确认一次",isOn:$follow)
                    .help("仅限此账户的下一步密码或动态验证码，仍须手动确认。")
            }
            Text(login ? "核对网址及账户，回车填写并登录。遇到验证码或分步登录时停下。" : "核对网址及账户。↑ ↓ 选择，回车填写，不自动提交。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("取消") { finish(nil,false) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(login ? "填写并登录" : mode.title) { if indices.indices.contains(index) { finish(rows[indices[index]],follow) } }
                    .disabled(!indices.indices.contains(index)).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width:454).onAppear { focused = true }
        .background {
            ForEach(0..<3,id:\.self) { n in
                Button("") { if indices.indices.contains(n) { index = n; focused = true } }
                    .keyboardShortcut(KeyEquivalent(Character(String(n+1))),modifiers:.command).opacity(0)
            }
        }
    }
}

@MainActor func chooseAccount(_ rows:[Item],site:Site,slot:VaultSlot,mode:FillMode,anchor:NSPoint,allow:Bool,showList:Bool,login:Bool) -> (Item,Bool)? {
    if !showList, mode != .otpFill, let first = rows.first {
        switch presentLoginCard(first,site:site,slot:slot,mode:mode,anchor:anchor,allow:allow,count:rows.count,login:login) {
        case .use(let follow): return (first,follow)
        case .close: return nil
        case .others: break
        }
    }
    let window = NSPanel(contentRect:.zero,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.level = .floating
    window.isReleasedWhenClosed = false
    var answer:(Item,Bool)?
    let view = NSHostingView(rootView:Chooser(origin:site.origin,vault:slot.name,rows:rows,mode:mode,login:login,canContinue:allow) { item,follow in
        if let item { answer = (item,follow) }
        NSApp.stopModal()
    })
    window.contentView = view
    window.setContentSize(view.fittingSize)
    if let screen = NSScreen.screens.first(where:{ $0.frame.contains(anchor) }) ?? NSScreen.main {
        let bounds = screen.visibleFrame.insetBy(dx:10,dy:10)
        let w = window.frame.width, h = window.frame.height
        let x = max(bounds.minX,min(anchor.x-48,bounds.maxX-w))
        let y = anchor.y-16-h >= bounds.minY ? anchor.y-16-h : min(bounds.maxY-h,anchor.y+16)
        window.setFrameOrigin(NSPoint(x:x,y:max(bounds.minY,y)))
    } else { window.center() }
    NSApp.runModal(for:window)
    window.orderOut(nil)
    window.contentView = nil
    return answer
}

private enum CardAction {
    case use(Bool), others, close
}

// Keep the selected account and every alternative in the native process.
private struct LoginCard:View {
    let site:Site
    let vault:String
    let item:Item
    let mode:FillMode
    let login:Bool
    let count:Int
    let allow:Bool
    let finish:(CardAction)->Void
    @State private var follow = false
    private var action:String {
        switch mode {
        case .fill: return login ? "登录" : "填写"
        case .username: return "填账号"
        case .password: return "填密码"
        case .otpFill: return "填验证码"
        }
    }
    var body:some View {
        VStack(spacing:9) {
            HStack(spacing:6) {
                Image(systemName:"lock.fill").foregroundStyle(.blue)
                Text(verbatim:site.origin).font(.callout.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:4)
                Text(verbatim:vault).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth:106)
            }.padding(.horizontal,8)
            HStack(spacing:12) {
                Image(systemName:"key.fill").font(.system(size:19,weight:.medium))
                    .foregroundStyle(Color(red:1,green:0.83,blue:0.47))
                    .frame(width:40,height:40).background(Color(red:0.07,green:0.18,blue:0.34),in:Circle())
                VStack(alignment:.leading,spacing:3) {
                    Text(verbatim:item.name.isEmpty ? site.origin : item.name).font(.system(size:16,weight:.semibold))
                    Text(verbatim:item.login.isEmpty ? "未设置用户名" : item.login).foregroundStyle(.secondary)
                }.lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth:.infinity,alignment:.leading)
                Button(action) { finish(.use(follow)) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.plain)
                    .font(.system(size:16,weight:.bold)).foregroundStyle(.blue)
                Button { finish(.close) } label: {
                    Image(systemName:"xmark").font(.system(size:15,weight:.medium)).frame(width:24,height:30)
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭登录卡片")
            }.padding(.horizontal,17).frame(height:70)
                .background(Color(nsColor:.controlBackgroundColor),in:Capsule())
                .overlay(Capsule().strokeBorder(Color.blue.opacity(0.83),lineWidth:2))
            Button { finish(.others) } label: {
                HStack(spacing:6) {
                    Text("其他登录信息")
                    if count > 1 { Text("共 \(count) 项").font(.caption).foregroundStyle(.secondary) }
                    Image(systemName:"chevron.down").font(.caption.bold())
                }.padding(.horizontal,16).padding(.vertical,6).background(.regularMaterial,in:Capsule())
            }.buttonStyle(.plain)
            if allow {
                Toggle("允许同一网站在 60 秒内确认下一步",isOn:$follow).font(.callout)
            }
            Text(login ? "确认后将填写并登录。遇到验证码或分步登录时停下。" : "仅填写，不自动提交。请核对网址和账号。").font(.caption).foregroundStyle(.secondary)
        }.padding(16).frame(width:470).background(.regularMaterial)
    }
}

@MainActor private func presentLoginCard(_ item:Item,site:Site,slot:VaultSlot,mode:FillMode,
                                         anchor:NSPoint,allow:Bool,count:Int,login:Bool) -> CardAction {
    let panel = NSPanel(contentRect:.zero,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.sharingType = .none
    var result = CardAction.close
    let view = NSHostingView(rootView:LoginCard(site:site,vault:slot.name,item:item,mode:mode,login:login,count:count,allow:allow) { selected in
        result = selected
        NSApp.stopModal()
    })
    panel.contentView = view
    panel.setContentSize(view.fittingSize)
    if let screen = NSScreen.screens.first(where:{ $0.frame.contains(anchor) }) ?? NSScreen.main {
        let bounds = screen.visibleFrame.insetBy(dx:10,dy:12)
        panel.setFrameTopLeftPoint(NSPoint(x:bounds.midX - panel.frame.width/2,y:bounds.maxY))
    } else { panel.center() }
    NSApp.runModal(for:panel)
    panel.orderOut(nil)
    panel.contentView = nil
    return result
}
