import SwiftUI
import VaultCore

struct OrganizerDesk:View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var scope = OrganizeScope.all
    @State private var query = ""
    @State private var report:OrganizeReport?
    @State private var selected = Set<UUID>()
    @State private var edit = OrganizeEdit.suggest
    @State private var value = ""
    @State private var plan:OrganizePreview?
    @State private var undoRevision:UUID?
    @State private var status = ""
    private var blocked:Bool { s.busy || s.syncing || s.updating || s.box == nil }

    private func preview(_ source:OrganizeReport) {
        s.tick()
        guard !blocked else { return }
        do {
            let draft = try OrganizePreview(s.catalog,report:source,ids:selected,edit:edit,value:value)
            guard !draft.changes.isEmpty else { status = "所选账户没有可应用的更改。"; return }
            status = ""
            plan = draft
        } catch { status = "请检查输入内容，或重新选择账户。" }
    }
    private func save(_ draft:OrganizePreview) async {
        s.tick()
        guard !blocked, let items = try? draft.applying(to:s.catalog) else {
            plan = nil
            status = "保险箱状态已变化，请重新预览。"
            return
        }
        if await s.organize(items,label:draft.operation.rawValue) {
            status = "已更改 \(draft.changes.count) 项。"
            selected.removeAll()
        } else { status = s.error.isEmpty ? "未能保存，请核对当前保险箱。" : s.error }
        plan = nil
    }
    private func row(_ row:OrganizeRow) -> some View {
        HStack(spacing:12) {
            Toggle("选择",isOn:Binding(get:{ selected.contains(row.id) },set:{ yes in
                if yes { selected.insert(row.id) } else { selected.remove(row.id) }
            })).labelsHidden().toggleStyle(.checkbox)
            Button {
                s.tick()
                guard s.box != nil, s.catalog.item(row.id) != nil else { return }
                s.requested = row.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Text(verbatim:row.name).font(.headline)
                        Text(verbatim:[row.login,row.host,row.category].filter { !$0.isEmpty }.joined(separator:" · "))
                            .foregroundStyle(.secondary)
                        if let title = row.titleHint { Text(verbatim:"建议名称　" + title).foregroundStyle(Ink.jade) }
                        if let group = row.categoryHint { Text(verbatim:"建议分类　" + group).foregroundStyle(Ink.jade) }
                    }.lineLimit(1).truncationMode(.middle)
                    Spacer()
                    VStack(alignment:.trailing,spacing:3) {
                        if row.duplicate { Label("核对后合并",systemImage:"square.on.square") }
                        if !row.gaps.isEmpty { Text(row.gaps.joined(separator:" · ")) }
                        if row.idle, let last = row.lastUsed { Text("上次使用 " + last.formatted(date:.numeric,time:.omitted)) }
                        if row.lastUsed == nil && scope == .unknown { Text("暂无本机记录") }
                    }.font(.caption).foregroundStyle(Ink.brass)
                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(11).paperPanel(10)
    }
    private func contents(_ source:OrganizeReport) -> some View {
        let rows = source.rows.filter { $0.included(scope) && $0.matches(query) }
        let ready = source.rows.filter { !$0.pending }.count
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("无需整理 \(ready) / \(source.rows.count)").bold().monospacedDigit()
                ProgressView(value:Double(ready),total:Double(max(1,source.rows.count))).frame(width:150)
                Spacer()
                Text("导入、重复、缺信息或有建议的账户均待整理").font(.caption).foregroundStyle(.secondary)
            }
            Picker("范围",selection:$scope) {
                ForEach(OrganizeScope.allCases,id:\.self) { key in Text(key.rawValue).tag(key) }
            }.pickerStyle(.segmented).labelsHidden()
            if scope == .idle || scope == .unknown {
                Text(s.review.track ? "仅按 KongPass 本机访问记录判断，满 \(s.review.idleDays) 天列为久未使用。无记录单列。" : "本机访问记录未开启，使用情况未知。可在「账户检查」设置中开启。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if scope == .duplicates {
                Text("网站来源与用户名相同。点行打开详情，核对登录路径、密码和验证码后再合并。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                TextField("搜索名称、用户名、域名或分类",text:$query)
                Text("已选 \(selected.count) / \(rows.count)").monospacedDigit()
                Button("全选结果") { selected = Set(rows.map(\.id)) }
                Button("清空") { selected.removeAll() }
            }
            ScrollView {
                LazyVStack(spacing:7) {
                    if rows.isEmpty { Text("当前没有匹配账户").foregroundStyle(.secondary).padding(24) }
                    ForEach(rows) { entry in row(entry) }
                }
            }
            HStack {
                Picker("批量操作",selection:$edit) {
                    ForEach(OrganizeEdit.allCases,id:\.self) { action in Text(action.rawValue).tag(action) }
                }.frame(width:215)
                if edit.hasInput { TextField(edit == .category ? "分类名称" : "标签，逗号分隔",text:$value) }
                Spacer()
                Button("预览更改…") { preview(source) }.buttonStyle(.borderedProminent).disabled(selected.isEmpty || blocked)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            DeskTitle(title:"账户整理",symbol:"tray.full.fill")
            if let report, report.revision == s.catalog.revision { contents(report) }
            else { Spacer(); ProgressView("正在检查本机记录…"); Spacer() }
            Divider()
            HStack {
                if let label = s.organizationUndoTitle {
                    Button("撤销「" + label + "」…") { undoRevision = s.catalog.revision }.disabled(blocked)
                }
                Text(status.isEmpty ? "建议在本机生成。切换筛选会清空选择。" : status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:765,height:565).background(Ink.page).savingVault(s.saving).tint(Ink.jade)
        .task(id:s.catalog.revision) {
            let catalog = s.catalog, review = s.review
            selected.removeAll()
            let next = await Task.detached { OrganizeReport(catalog,plan:review) }.value
            if !Task.isCancelled && s.catalog.revision == next.revision { report = next }
        }
        .onChange(of:scope) { selected.removeAll(); status = "" }
        .onChange(of:query) { selected.removeAll(); status = "" }
        .onChange(of:edit) { value = ""; status = "" }
        .sheet(item:$plan) { draft in
            VStack(alignment:.leading,spacing:12) {
                DeskTitle(title:"核对更改",symbol:"checklist")
                Text(draft.operation.rawValue + " · " + String(draft.changes.count) + " 项有变化，其余保持原样。")
                List(draft.changes) { change in
                    VStack(alignment:.leading,spacing:4) {
                        Text(verbatim:change.title).bold()
                        Text(verbatim:change.summary).foregroundStyle(.secondary)
                    }.padding(.vertical,4)
                }
                Text("仅更改上列信息。锁定、同步或再次保存后，单步撤销失效。").font(.caption)
                HStack {
                    Button("取消") { plan = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("确认应用") { s.performEdit { await save(draft) } }.disabled(blocked).buttonStyle(.borderedProminent)
                }
            }.padding(20).frame(width:570,height:420).background(Ink.page).savingVault(s.saving)
        }
        .alert("撤销最近一次整理？",isPresented:Binding(get:{ undoRevision != nil },set:{ if !$0 { undoRevision = nil } }),presenting:undoRevision) { revision in
            Button("取消",role:.cancel) {}
            Button("确认撤销") { s.performEdit { status = (await s.undoOrganization(revision)) ? "已恢复整理前的记录。" : "无法撤销，请核对历史版本。" } }
        } message: { _ in Text("恢复操作前的保险箱记录，保留回收站和历史副本。下次同步可能传递这些变化。") }
    }
}
