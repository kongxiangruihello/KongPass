#if DEBUG
import AppKit
import CryptoKit
import SwiftUI
import VaultCore

@MainActor enum LayoutCheck {
    private static func checkQuickUnlock() {
        let s = Store()
        precondition(s.quickDestination() == "vault" && s.quickPrompt == nil)
        s.vaultWindowMounted = true
        precondition(s.quickDestination() == "quick" && s.unlockRequest == nil)
        precondition(!s.takeQuickPrompt(key:false))
        precondition(s.takeQuickPrompt(key:true))
        precondition(!s.takeQuickPrompt(key:true))
        _ = s.quickDestination()
        s.clearQuickPrompt()
        precondition(!s.takeQuickPrompt(key:true))
        _ = s.quickDestination()
        s.busy = true
        precondition(!s.takeQuickPrompt(key:true))
        s.busy = false
        precondition(!s.takeQuickPrompt(key:true))
        s.restore = URL(fileURLWithPath:"/tmp/fixture-backup")
        _ = s.quickDestination()
        precondition(s.quickPrompt == nil)
        s.restore = nil
        s.updating = true
        _ = s.quickDestination()
        precondition(s.quickPrompt == nil)
        s.updating = false
        s.syncing = true
        _ = s.quickDestination()
        precondition(s.quickPrompt == nil)
        s.syncing = false
        _ = s.quickDestination()
        s.lock()
        precondition(!s.takeQuickPrompt(key:true))
        print("Quick access prompt routing, focus, cancellation and one-shot checks passed")
    }
    private static func checkCopies() {
        let s = Store()
        let board = NSPasteboard(name:NSPasteboard.Name("KongPass.tests." + UUID().uuidString))
        defer { board.releaseGlobally() }
        s.testBoard = board
        s.box = Box(salt:Data(repeating:7,count:16),key:SymmetricKey(size:.bits256))
        var timings = [Double]()
        for index in 1...40 {
            let fixture = "fixture-\(index)"
            let start = ProcessInfo.processInfo.systemUptime
            s.copy(fixture)
            timings.append((ProcessInfo.processInfo.systemUptime-start)*1000)
            precondition(board.string(forType:.string) == fixture)
            precondition(s.clip?.change == board.changeCount)
            precondition(board.data(forType:.init("org.nspasteboard.ConcealedType")) != nil)
        }
        board.clearContents()
        board.setString("unrelated",forType:.string)
        s.tick()
        precondition(s.clip == nil && board.string(forType:.string) == "unrelated")
        s.copy("expire",validFor:1)
        RunLoop.current.run(until:Date().addingTimeInterval(1.2))
        s.tick()
        precondition(s.clip == nil && board.string(forType:.string) == nil)
        s.copy("locked")
        s.lock()
        s.copy("blocked")
        precondition(s.clip == nil && board.string(forType:.string) == nil)
        timings.sort()
        print("Clipboard 40 writes passed, ms p50=\(timings[19]) p95=\(timings[37]) max=\(timings[39])")
    }
    static func run() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        checkQuickUnlock()
        checkCopies()
        var finished = false
        Task { @MainActor in
            do { try await Store.checkBackgroundWrites() }
            catch { fatalError("Background save fixture failed: " + String(describing:error)) }
            finished = true
        }
        let limit = Date().addingTimeInterval(120)
        while !finished && Date() < limit { RunLoop.current.run(until:Date().addingTimeInterval(0.02)) }
        precondition(finished)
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
        for mode in [ColorScheme.light, .dark] {
            let quick = NSHostingView(rootView:AccessPanel(s:store).environment(\.colorScheme,mode))
            precondition(quick.fittingSize == NSSize(width:740,height:520))
            print("Locked quick access layout passed for \(mode)")
            let fixture = Store()
            fixture.box = Box(salt:Data(repeating:7,count:16),key:SymmetricKey(size:.bits256))
            let panel = NSHostingView(rootView:Preferences(s:fixture,updates:Updates()).environment(\.colorScheme,mode))
            precondition(panel.fittingSize == NSSize(width:790,height:654))
            precondition(AppBadge.menu.size == NSSize(width:20,height:20))
            precondition(!AppBadge.menu.isTemplate)
            print("Security panel and menu icon sizing passed for \(mode)")
            let sync = NSHostingView(rootView:SyncView(s:store).environment(\.colorScheme,mode))
            let recovery = NSHostingView(rootView:RecoveryView(s:store,done:{ _ in }).environment(\.colorScheme,mode))
            precondition(sync.fittingSize.width > 0 && recovery.fittingSize.height > 0)
            print("Recovery and sync panel sizing passed for \(mode)")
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
