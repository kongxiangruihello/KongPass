import SwiftUI
import AppKit
import ImageIO
import PDFKit
import VaultCore

struct CabinetDesk:View {
    @ObservedObject var s:Store
    let edit:(Item)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var index = Cabinet([])
    @State private var query = ""
    @State private var scope = "全部"
    @State private var target:UUID?
    @State private var preview:CabinetEntry?
    @State private var issue = ""
    @State private var hovering = false

    private func add(_ urls:[URL]) -> Bool {
        s.tick()
        guard s.box != nil, !s.busy, !s.syncing else { issue = "请等待保险箱操作结束。"; return false }
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        do {
            let item = try Cabinet.draft(urls:urls,target:target,items:s.items)
            edit(item)
            return true
        } catch {
            issue = "本批未添加。请检查目标、文件权限和容量，每次最多 64 个普通文件。"
            return false
        }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let token = s.generation
        if panel.runModal() == .OK, token == s.generation { _ = add(panel.urls) }
    }
    private var imports:some View {
        VStack(spacing:8) {
            HStack {
                Picker("保存到",selection:$target) {
                    Text("新建私人文件记录").tag(nil as UUID?)
                    ForEach(s.items.filter { $0.inWallet }) { item in
                        Text(verbatim:item.name + " · " + item.walletTitle + " · " + item.category + " · " + String(item.id.uuidString.prefix(6))).tag(Optional(item.id))
                    }
                }
                Button("选择文件…",systemImage:"plus",action:choose)
            }
            Label("拖入文件到这里，确认分类并保存后生效。原件保留。",systemImage:"square.and.arrow.down")
                .frame(maxWidth:.infinity).padding(10)
                .background(Ink.jade.opacity(hovering ? 0.18 : 0.05),in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
                .dropDestination(for:URL.self) { urls,_ in add(urls) } isTargeted: { hovering = $0 }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red).font(.caption) }
        }
    }
    private var rows:[CabinetEntry] {
        index.entries.filter { row in
            row.matches(query) && (scope == "全部" || scope == row.kind.rawValue ||
                (scope == "证件与卡包" && row.wallet) || (scope == "重复" && row.copies > 1))
        }
    }
    private func line(_ row:CabinetEntry) -> some View {
        HStack(spacing:12) {
            Image(systemName:row.kind == .image ? "photo" : "doc.fill").font(.title2).foregroundStyle(Ink.jade)
            VStack(alignment:.leading,spacing:3) {
                Text(verbatim:row.file.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(verbatim:row.title + " · " + row.category).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if row.copies > 1 { Text("共 \(row.copies) 份").foregroundStyle(Ink.brass) }
            Text(size(row.file.bytes.count)).font(.caption)
            if row.kind != .other { Button("预览") { preview = row } }
            Button("查看所属项目") { s.requested = row.owner; dismiss() }
        }.padding(10).paperPanel(10)
    }
    private func size(_ bytes:Int) -> String { ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.binary) }
    var body:some View {
        VStack(spacing:12) {
            DeskTitle(title:"私人加密文件柜",symbol:"archivebox.fill")
            HStack {
                Text("\(index.entries.count) 个文件 · 全库含图标 \(size(s.catalog.fileBytes)) / 32 MiB")
                Spacer()
                Text("重复 \(index.groups) 组 · 多占 \(size(index.redundantBytes))").foregroundStyle(Ink.brass)
            }
            ProgressView(value:Double(s.catalog.fileBytes),total:Double(Attachment.combinedLimit)).tint(Ink.jade)
            imports
            TextField("搜索文件名、所属项目或分类",text:$query)
            Picker("范围",selection:$scope) {
                ForEach(["全部","PDF","图片","其他","证件与卡包","重复"],id:\.self) { key in Text(key).tag(key) }
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                LazyVStack(spacing:7) {
                    let visible = rows
                    if visible.isEmpty { Text("暂无匹配文件").foregroundStyle(.secondary).padding(32) }
                    ForEach(visible) { row in line(row) }
                }
            }
            Divider()
            HStack {
                Text("单份上限 8 MiB。重复按内容统计，移除或导出请打开所属项目。").font(.caption)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:720,height:590).background(Ink.page)
        .onChange(of:s.catalog.revision,initial:true) {
            preview = nil
            index = Cabinet(s.items)
        }
        .sheet(item:$preview) { row in CabinetPreview(s:s,file:row.file) }
    }
}

private struct CabinetPreview:View {
    @ObservedObject var s:Store
    let file:Attachment
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var document:PDFDocument?
    @State private var image:NSImage?
    private func load() {
        guard s.box != nil else { return }
        if CabinetKind(file.name) == .pdf {
            guard let pdf = PDFDocument(data:file.bytes), !pdf.isLocked else { return }
            document = pdf
            render(0)
        } else if let source = CGImageSourceCreateWithData(file.bytes as CFData,nil),
                  let bitmap = CGImageSourceCreateThumbnailAtIndex(source,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:2000
                  ] as CFDictionary) {
            image = NSImage(cgImage:bitmap,size:.zero)
        }
    }
    private func render(_ number:Int) {
        page = number
        image = document?.page(at:number)?.thumbnail(of:NSSize(width:1400,height:1650),for:.cropBox)
    }
    var body:some View {
        VStack {
            Text(verbatim:file.name).font(.headline).lineLimit(1)
            if let image, s.box != nil {
                Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ContentUnavailableView("无法预览此文件",systemImage:"doc.badge.ellipsis",description:Text("文件可能受密码保护、已损坏或格式不支持。"))
            }
            HStack {
                if let document {
                    Button("上一页") { render(page-1) }.disabled(page == 0)
                    Text("\(page+1) / \(document.pageCount)").monospacedDigit()
                    Button("下一页") { render(page+1) }.disabled(page+1 >= document.pageCount)
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(16).frame(width:650,height:540).background(Ink.page)
        .onAppear { load() }
        .onChange(of:s.generation) { image = nil; document = nil; dismiss() }
    }
}
