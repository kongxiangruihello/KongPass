import SwiftUI
import VaultCore

// The authenticated list stays in a native window, outside the page's DOM.
private struct Chooser:View {
    let origin:String
    let vault:String
    let rows:[Item]
    let mode:FillMode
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
            Text("核对网址及账户。↑ ↓ 选择，回车填写，不自动提交。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("取消") { finish(nil,false) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(mode.title) { if indices.indices.contains(index) { finish(rows[indices[index]],follow) } }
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

@MainActor func chooseAccount(_ rows:[Item],site:Site,slot:VaultSlot,mode:FillMode,anchor:NSPoint,allow:Bool) -> (Item,Bool)? {
    let window = NSPanel(contentRect:.zero,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.level = .floating
    window.isReleasedWhenClosed = false
    var answer:(Item,Bool)?
    let view = NSHostingView(rootView:Chooser(origin:site.origin,vault:slot.name,rows:rows,mode:mode,canContinue:allow) { item,follow in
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
