import SwiftUI
import VaultCore
import UniformTypeIdentifiers

struct SecuritySection: View {
    let audit: Audit
    @AppStorage("showFindings44") private var expanded = false
    var body: some View {
        Section("安全筛选",isExpanded:$expanded) {
            Label("待检查账户",systemImage:"checkmark.shield").badge(audit.flagged.count).tag("risk")
            ForEach(Finding.allCases,id:\.rawValue) { finding in
                Label(finding.title,systemImage:finding.symbol).badge(audit.ids(finding).count).tag(finding.rawValue)
            }
            Label("已忽略",systemImage:"bell.slash").badge(audit.ignored.count).tag("ignored")
            Label("含附件",systemImage:"paperclip").tag("files")
        }
    }
}
struct Issues: View {
    @ObservedObject var s: Store
    let item: Item
    let edit: () -> Void
    private var findings: [Finding] {
        Finding.allCases.filter { s.audit.ids($0,includingIgnored:true).contains(item.id) }
    }
    private func reason(_ finding: Finding) -> String {
        switch finding {
        case .weak: return Audit.reason(item) ?? "请核对密码"
        case .reuse: return "本库还有其他账户使用相同密码"
        case .site: return "网址不符合 HTTPS 填充规则"
        case .age: return "上次记录已满 365 天，建议复核"
        case .invalidOTP: return "无法解析验证码配置"
        case .missingOTP: return "KongPass 未记录验证码，网站可能已启用其他验证方式"
        }
    }
    private func toggle(_ finding: Finding) async {
        s.tick()
        guard !s.busy, !s.syncing, let current = s.catalog.item(item.id), current == item else { return }
        var changed = current
        changed.toggleFinding(finding)
        if await s.save(s.items.map { $0.id == changed.id ? changed : $0 }) {
            s.message(changed.info.mutedChecks?.contains(finding.rawValue) == true ? "已忽略提醒，评分不变" : "已恢复提醒")
        }
    }
    private var sites: [URL] {
        var seen = Set<URL>()
        return ([item.site] + (item.info.otherSites ?? [])).compactMap { WebsiteReview.root($0) }.filter { seen.insert($0).inserted }
    }
    var body: some View {
        if item.info.type == .login {
            DisclosureGroup {
                VStack(alignment:.leading,spacing:10) {
                    if let date = item.lastPasswordRecord, date <= Date() {
                        Text("密码记录日期 · " + date.formatted(date:.abbreviated,time:.omitted))
                    } else { Text("密码记录日期未知") }
                    if s.audit.configured.contains(item.id) { Text("KongPass 已记录动态验证码配置") }
                    ForEach(findings,id:\.rawValue) { finding in
                        let muted = item.info.mutedChecks?.contains(finding.rawValue) == true
                        HStack {
                            Text(reason(finding)).foregroundStyle(muted ? Color.secondary : Color.primary)
                            Spacer()
                            Button(muted ? "恢复提醒" : "忽略") { s.performEdit { await toggle(finding) } }
                        }
                    }
                    if !findings.isEmpty {
                        Button("编辑账户…",action:edit)
                        Text("改密请先在网站完成，再更新本地记录。忽略状态随账户加密保存。").foregroundStyle(.secondary)
                    }
                    ForEach(sites,id:\.self) { site in WebsiteCheck(url:site) }
                }.font(.callout).padding(.top,8)
            } label: {
                Label(s.audit.flagged.contains(item.id) ? "安全中心 · 有待检查项" : "安全中心与网址检查",systemImage:"checkmark.shield").font(.headline)
            }.padding(12).background((s.audit.flagged.contains(item.id) ? Color.orange : Color.teal).opacity(0.1),in:RoundedRectangle(cornerRadius:12))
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
    @State private var selected = Set<UUID>()
    @State private var preview: Migration?
    @State private var issue = ""
    let done: () -> Void
    private func line(_ item: Item, conflict: Bool) -> some View {
        HStack {
            Toggle(isOn:Binding(get:{ selected.contains(item.id) },set:{ yes in
                if yes { selected.insert(item.id) } else { selected.remove(item.id) }
            })) { Text(verbatim:item.name) }
            Spacer()
            Text(verbatim:item.login).foregroundStyle(.secondary)
            if conflict { Text("冲突副本").foregroundStyle(.orange) }
        }.lineLimit(1)
    }
    func pick() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.commaSeparatedText]
        let token = s.generation
        guard p.runModal() == .OK, let url = p.url, token == s.generation else { return }
        preview = nil
        selected = []
        issue = ""
        do {
            let data = try Attachment.boundedRead(url,limit:Migration.limit)
            let plan = try Migration(csv:data,existing:s.items)
            selected = Set(plan.added.map(\.id))
            preview = plan
        } catch { issue = "无法读取。请选择 8 MiB 以内、包含标题或网址及密码列的 UTF-8 CSV。" }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label("导入登录账户",systemImage:"square.and.arrow.down").font(.title2.bold())
            Text("支持 Chrome、Edge、1Password 和 Bitwarden 登录 CSV。冲突项默认不选，可勾选为副本。")
            Button("选择 CSV 文件…") { pick() }
            if let plan = preview {
                GroupBox {
                    VStack(alignment:.leading,spacing:7) {
                        LabeledContent("已勾选",value:String(selected.count))
                        LabeledContent("相同账户与密码 · 跳过",value:String(plan.skipped))
                        LabeledContent("同一账户不同密码 · 可另存",value:String(plan.conflicts))
                        LabeledContent("缺失或格式错误 · 跳过",value:String(plan.invalid))
                        LabeledContent("不导入的其他列",value:String(plan.ignoredColumns))
                    }.padding(6)
                }
                HStack {
                    Button("只选新增") { selected = Set(plan.added.map(\.id)) }
                    Button("清空选择") { selected.removeAll() }
                }
                List {
                    ForEach(plan.alternatives) { account in line(account,conflict:true) }
                    ForEach(plan.added) { account in line(account,conflict:false) }
                }.frame(height:180)
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            Text("导入前自动保存当前加密副本。CSV 是明文文件，核对迁移结果后请妥善处理。").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("确认导入") {
                    guard let plan = preview, !selected.isEmpty else { return }
                    let incoming = (plan.added + plan.alternatives).filter { selected.contains($0.id) }
                    s.performEdit {
                        if await s.importAccounts(incoming) { done(); dismiss() }
                        else { issue = "未能确认导入，请核对保险箱、备份权限和磁盘空间。" }
                    }
                }.buttonStyle(.borderedProminent).disabled(preview == nil || selected.isEmpty)
            }
        }.padding(22).frame(width:600).savingVault(s.saving)
    }
}
