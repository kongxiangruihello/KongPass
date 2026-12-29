import SwiftUI
import VaultCore

struct LibraryTile:View {
    let symbol:String
    let side:CGFloat
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:side * 0.265,style:.continuous)
        Image(systemName:symbol).font(.system(size:side * 0.46,weight:.semibold))
            .foregroundStyle(.white).frame(width:side,height:side)
            .background(Ink.blueTile,in:shape)
            .overlay(shape.strokeBorder(.white.opacity(0.2)).allowsHitTesting(false))
            .accessibilityHidden(true)
    }
}

struct HomeActions:View {
    let create,generate,migrate,organize,wallet,cabinet:()->Void
    private func action(_ title:String,_ icon:String,_ run:@escaping ()->Void) -> some View {
        Button(action:run) {
            HStack(spacing:8) {
                LibraryTile(symbol:icon,side:27)
                Text(title).font(.callout.weight(.medium)).foregroundStyle(Ink.type).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:0)
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading).paperPanel(11).contentShape(Rectangle())
        }.buttonStyle(DeskButton())
    }
    var body:some View {
        ViewThatFits(in:.horizontal) {
            grid(6).frame(minWidth:800)
            grid(3).frame(minWidth:392)
            grid(2)
        }
    }
    private func grid(_ count:Int) -> some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:100),spacing:9),count:count),spacing:9) {
            action("新建账户","plus",create)
            action("生成密码","key.fill",generate)
            action("导入 CSV","square.and.arrow.down",migrate)
            action("账户整理","tray.full.fill",organize)
            action("证件卡包","wallet.bifold.fill",wallet)
            action("文件柜","archivebox.fill",cabinet)
        }
    }
}

struct RecordHeading:View {
    @ObservedObject var s:Store
    let item:Item
    let edit,favorite:()->Void
    private var controls:some View {
        HStack(spacing:8) {
            Button(item.isPinned ? "取消置顶" : "置顶",systemImage:item.isPinned ? "pin.fill" : "pin") { s.performEdit { await s.togglePin(item.id) } }
                .foregroundStyle(Ink.jade).labelStyle(.iconOnly).help(item.isPinned ? "取消置顶" : "置顶")
            Button(item.star ? "取消收藏" : "收藏",systemImage:item.star ? "star.fill" : "star",action:favorite)
                .labelStyle(.iconOnly).foregroundStyle(Ink.brass).help(item.star ? "取消收藏" : "收藏")
            Button("编辑",systemImage:"pencil",action:edit).keyboardShortcut("e").buttonStyle(.borderedProminent).tint(Ink.jade)
        }.fixedSize()
    }
    private var identity:some View {
        HStack(spacing:11) {
            SiteBadge(item:item,side:45)
            VStack(alignment:.leading,spacing:5) {
                Text(verbatim:item.name).font(.system(size:20,weight:.semibold,design:.serif))
                    .lineLimit(3).truncationMode(.middle).foregroundStyle(Ink.type)
                Text(verbatim:(item.inWallet ? item.walletTitle : item.assetTitle) + " · " + item.category)
                    .foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
    var body:some View {
        ViewThatFits(in:.horizontal) {
            HStack { identity.frame(minWidth:220,alignment:.leading); Spacer(minLength:10); controls }
            VStack(alignment:.leading,spacing:12) { identity; HStack { Spacer(); controls } }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).paperPanel(15)
    }
}
