import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers
import VaultCore

func accent(_ name: String) -> Color {
    let colors: [Color] = [.teal,.blue,.purple,.indigo,.orange,.pink,.green]
    let hash = name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 65535 }
    return colors[hash % colors.count]
}

private let iconName = "KongPass-Site.png"
private func thumbnail(_ bytes: Data) -> CGImage? {
    guard bytes.count <= 524288, bytes.starts(with:[137,80,78,71,13,10,26,10]),
          let source = CGImageSourceCreateWithData(bytes as CFData,nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int, width <= 1024,
          let height = props[kCGImagePropertyPixelHeight] as? Int, height <= 1024 else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source,0,[
        kCGImageSourceCreateThumbnailFromImageAlways:true,
        kCGImageSourceThumbnailMaxPixelSize:96
    ] as CFDictionary)
}

struct SiteBadge: View {
    let item: Item
    let side: CGFloat
    var body: some View {
        if item.info.type == .login, let site = Site(item.site,saved:true) {
            let host = String(site.origin.dropFirst(8))
            let stem = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let shape = RoundedRectangle(cornerRadius:side * 0.28)
            Group {
                if let file = item.info.files?.first(where:{ $0.name == iconName }), let image = thumbnail(file.bytes) {
                    Image(decorative:image,scale:2).resizable().scaledToFit()
                } else {
                    Text(stem.prefix(2).uppercased()).font(.system(size:side * 0.37,weight:.bold,design:.rounded))
                        .foregroundStyle(.white).frame(width:side,height:side)
                        .background(Ink.blueTile)
                        .background(Color.black).overlay(shape.strokeBorder(.white.opacity(0.2)))
                }
            }.frame(width:side,height:side).clipShape(shape).help(host)
        } else if item.info.type == .login && item.info.profile == nil {
            KeyTile(side:side)
        } else if item.isPerson {
            LibraryTile(symbol:"person.crop.rectangle.stack",side:side)
        } else if let profile = item.info.profile {
            LibraryTile(symbol:item.walletTemplate?.symbol ?? profile.family.symbol,side:side)
        } else { item.info.type.badge(side) }
    }
}

struct IconPicker: View {
    @Binding var item: Item
    @State private var failed = false
    var body: some View {
        HStack {
            SiteBadge(item:item,side:28)
            Button("选取网站图标…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.png]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                do {
                    let data = try Attachment.boundedRead(url,limit:524288)
                    guard thumbnail(data) != nil else { throw Failure.invalid }
                    let file = try Attachment(name:iconName,bytes:data)
                    item.info.files = [file] + (item.info.files ?? [])
                    failed = false
                } catch { failed = true }
            }.disabled(item.info.files?.contains(where:{ $0.name == iconName }) == true)
            Text("PNG · 最大 1024 像素、512 KiB · 在附件中移除").font(.caption).foregroundStyle(failed ? Color.red : Color.secondary)
        }
    }
}

struct MergePanel: View {
    @ObservedObject var s: Store
    let item: Item
    @State private var other: Item?
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Label("疑似重复账户",systemImage:"square.on.square").font(.headline)
            Text("网站来源和用户名相同。请先确认属于同一账户，尤其是登录路径不同的情况。")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(s.catalog.peers(item)) { peer in
                let differentSites = Set(item.info.otherSites ?? []) != Set(peer.info.otherSites ?? [])
                let conflict = !(item.info.seed ?? "").isEmpty && !(peer.info.seed ?? "").isEmpty && item.info.seed != peer.info.seed
                HStack {
                    VStack(alignment:.leading) {
                        Text(verbatim:peer.name).bold()
                        Text(verbatim:peer.category + " · " + String(peer.info.files?.count ?? 0) + " 个附件").foregroundStyle(.secondary)
                        Text(verbatim:peer.site).lineLimit(1).truncationMode(.middle)
                        Text(differentSites ? "关联网站不同，请先核对" : conflict ? "验证码密钥不同，请先核对" : (peer.password.utf8.elementsEqual(item.password.utf8) ? "密码相同" : "密码不同")).foregroundStyle(.orange)
                    }.font(.callout)
                    Spacer()
                    Button("查看") { s.requested = peer.id }
                    Button("合并到当前项…") { other = peer }.disabled(conflict || differentSites)
                }
            }
        }.padding(14).background(.orange.opacity(0.08),in:RoundedRectangle(cornerRadius:14))
        .alert("保留当前账户并合并？",isPresented:Binding(get:{ other != nil },set:{ if !$0 { other = nil } }),presenting:other) { peer in
            Button("确认合并",role:.destructive) { s.performEdit { if await s.combine(item,peer) { s.requested = item.id } } }
            Button("取消",role:.cancel) {}
        } message: { peer in
            Text("保留「\(item.name)」的名称、网址、分类和密码。合并标签、备注、字段和附件，保留置顶和较早的复核日期。另一项「\(peer.name)」移入回收站，不同密码加入历史，最多保留 10 条。下次同步会显示这些改动。")
        }
    }
}

struct CategoryRename: View {
    @ObservedObject var s: Store
    let source: String
    let finish: (String) -> Void
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let value = name.trimmingCharacters(in:.whitespacesAndNewlines)
        VStack(alignment:.leading,spacing:14) {
            Text("整理分类").font(.title2.bold())
            Text("将「\(source)」中的 \(s.catalog.counts["c:" + source,default:0]) 项移至新分类。默认分类仍会显示。")
            TextField("输入分类名称",text:$name)
            if s.catalog.categories.contains(value) { Text("将并入已有分类。").foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("确认移动") {
                    var items = s.items
                    for n in items.indices where items[n].category == source { items[n].category = value }
                    let name = value
                    s.performEdit { if await s.save(items) { finish(name); dismiss() } }
                }.disabled(value.isEmpty || value == source)
            }
        }.padding(22).frame(width:390).savingVault(s.saving)
    }
}
