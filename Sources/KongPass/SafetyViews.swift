import SwiftUI
import VaultCore
import UniformTypeIdentifiers

struct SecuritySection: View {
    let audit: Audit
    var body: some View {
        Section("安全中心 · 本机检查") {
            Label("待检查账户",systemImage:"checkmark.shield").badge(audit.flagged.count).tag("risk")
            Label("弱密码",systemImage:"exclamationmark.triangle").badge(audit.weak.count).tag("weak")
            Label("重复密码",systemImage:"square.on.square").badge(audit.reused.count).tag("reuse")
            Label("核对网址",systemImage:"globe").badge(audit.review.count).tag("site")
            Label("含附件",systemImage:"paperclip").tag("files")
        }
    }
}
struct Issues: View {
    let item: Item
    let audit: Audit
    var body: some View {
        if audit.flagged.contains(item.id) {
            VStack(alignment:.leading,spacing:7) {
                Label("安全提示",systemImage:"exclamationmark.shield").font(.headline)
                if audit.weak.contains(item.id) { Text(Audit.reason(item) ?? "请核对密码") }
                if audit.reused.contains(item.id) { Text("其他登录账户也在使用这个密码。") }
                if audit.weak.contains(item.id) || audit.reused.contains(item.id) {
                    Text("请先在网站修改密码，再更新这里的记录。").font(.callout)
                }
                if audit.review.contains(item.id) { Text("网址不符合 HTTPS 填充规则，请核对实际登录地址。") }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                .background(.orange.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
        }
    }
}

struct FileEditor: View {
    @EnvironmentObject var s: Store
    @Binding var item: Item
    @State private var issue = ""
    func attach() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        let token = s.generation
        guard p.runModal() == .OK, token == s.generation, s.box != nil else { return }
        do {
            var files = item.info.files ?? []
            var size = Attachment.size(s.items.filter { $0.id != item.id }) + Attachment.size([item])
            for url in p.urls {
                let f = try Attachment.load(url)
                size += f.bytes.count
                guard size <= Attachment.combinedLimit else { throw Failure.tooLarge }
                files.append(f)
            }
            item.info.files = files
            issue = ""
        } catch { issue = "未添加。请检查文件权限、类型及大小限制。" }
    }
    var body: some View {
        Section {
            ForEach(item.info.files ?? []) { f in
                HStack {
                    Text(verbatim:f.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Int64(f.bytes.count).formatted(.byteCount(style:.file))).foregroundStyle(.secondary)
                    Button("移除",role:.destructive) { item.info.files?.removeAll { $0.id == f.id } }
                }
            }
            Button("添加附件…",systemImage:"paperclip") { attach() }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
        } header: { Text("加密附件") }
        footer: { Text("每份不超过 8 MiB，全库附件合计 32 MiB。保存后生效，原文件保留。") }
    }
}

struct FileList: View {
    @ObservedObject var s: Store
    let files: [Attachment]
    func export(_ f: Attachment) {
        let p = NSSavePanel()
        p.title = "导出未加密副本"
        p.message = "保存的文件不再受保险箱保护。请选择可信位置。"
        p.nameFieldStringValue = (f.name as NSString).lastPathComponent
        let token = s.generation
        guard p.runModal() == .OK, let url = p.url, token == s.generation, s.box != nil else { return }
        do {
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            let folder = s.file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
            guard !path.hasPrefix(folder + "/"), url.pathExtension.lowercased() != "kongpass" else { throw Failure.invalid }
            try f.bytes.write(to:url,options:.withoutOverwriting)
            s.message("已导出未加密副本")
        } catch { s.error = "请在保险箱目录之外选择未占用的文件名。" }
    }
    var body: some View {
        if !files.isEmpty {
            VStack(alignment:.leading,spacing:10) {
                Label("加密附件",systemImage:"paperclip").font(.headline)
                ForEach(files) { f in
                    HStack {
                        Text(verbatim:f.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Int64(f.bytes.count).formatted(.byteCount(style:.file))).foregroundStyle(.secondary)
                        Button("导出…") { export(f) }
                    }
                }
            }
        }
    }
}

struct ImportSheet: View {
    @ObservedObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State private var preview: Migration?
    @State private var issue = ""
    let done: () -> Void
    func pick() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.commaSeparatedText]
        let token = s.generation
        guard p.runModal() == .OK, let url = p.url, token == s.generation else { return }
        preview = nil
        issue = ""
        do {
            let data = try Attachment.boundedRead(url,limit:Migration.limit)
            preview = try Migration(csv:data,existing:s.items)
        } catch { issue = "无法读取。请选择 8 MiB 以内、包含标题或网址及密码列的 UTF-8 CSV。" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label("导入登录账户",systemImage:"square.and.arrow.down").font(.title2.bold())
            Text("支持 Chrome、Edge 和 1Password 常用 CSV 列。只新增账户，不会改写已有项目。")
            Button("选择 CSV 文件…") { pick() }
            if let plan = preview {
                GroupBox {
                    VStack(alignment:.leading,spacing:7) {
                        LabeledContent("将新增",value:String(plan.added.count))
                        LabeledContent("相同账户与密码 · 跳过",value:String(plan.skipped))
                        LabeledContent("同一账户不同密码 · 跳过",value:String(plan.conflicts))
                        LabeledContent("缺失或格式错误 · 跳过",value:String(plan.invalid))
                        LabeledContent("不导入的其他列",value:String(plan.ignoredColumns))
                    }.padding(6)
                }
                List(plan.added) { i in
                    HStack { Text(verbatim:i.name); Spacer(); Text(verbatim:i.login).foregroundStyle(.secondary) }
                }.frame(height:130)
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            Text("导入前自动保存当前加密副本。CSV 是明文文件，核对迁移结果后请妥善处理。").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("确认导入") {
                    guard let plan = preview, !plan.added.isEmpty else { return }
                    if s.importAccounts(plan.added) { done(); dismiss() }
                    else { issue = "未修改原库。请检查备份权限、磁盘空间和库容量。" }
                }.buttonStyle(.borderedProminent).disabled(preview?.added.isEmpty != false)
            }
        }.padding(22).frame(width:520)
    }
}
