#if DEBUG
import AppKit
import SwiftUI
import VaultCore

@MainActor enum LayoutCheck {
    static func run() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let store = Store()
        let entries = ["模拟账户 · 统一身份认证中心与教务系统","示例邮件","学习平台","个人资料","资料库"].map { name in
            var item = Item(kind:.login)
            item.name = name
            item.login = "demo@example.org"
            item.site = "https://example.org"
            item.password = "fixture"
            item.star = true
            return item
        }
        var sample = Item.person()
        sample.name = "模拟成员"
        sample.info.fields[0].value = "example"
        sample.note = "模拟备注"
        for first in [entries[0], sample] {
            for dark in [false,true] {
                for cards in [false,true] {
                    let width:CGFloat = cards ? 760 : 650
                    let view = HStack(spacing:0) {
                        ItemBrowser(s:store,results:BrowserResults(first.isPerson ? [sample] : entries),query:"",selection:.constant(first.id),
                                    marked:.constant([]),cards:cards,timeline:nil,edit:{ _ in },favorite:{ _ in },remove:{ _ in })
                            .frame(width:cards ? 410 : 260)
                        if cards {
                            Detail(s:store,item:first,edit:{},favorite:{},delete:{})
                        } else {
                            Overview(security:{},name:"模拟保险箱",catalog:Catalog(entries),recent:[],openItem:{ _ in },
                                     generate:{},filter:{ _ in },create:{},migrate:{},organize:{},wallet:{},cabinet:{})
                        }
                    }.environment(\.colorScheme,dark ? .dark : .light)
                    let host = NSHostingView(rootView:view)
                    host.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
                    let rect = NSRect(x:0,y:0,width:width,height:560)
                    let window = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
                    window.isReleasedWhenClosed = false
                    window.contentView = host
                    window.setContentSize(rect.size)
                    window.orderFrontRegardless()
                    RunLoop.current.run(until:Date().addingTimeInterval(0.3))
                    host.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    precondition(abs(host.bounds.width-width)<1 && abs(host.bounds.height-560)<1)
                    guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { fatalError("Missing layout") }
                    host.cacheDisplay(in:host.bounds,to:bitmap)
                    precondition(bitmap.pixelsWide >= Int(width) && bitmap.pixelsHigh >= 560)
                    window.orderOut(nil)
                    print("Layout check passed person=\(first.isPerson) dark=\(dark) cards=\(cards) width=\(width)")
                }
            }
        }
    }
}
#endif
